/// Pins the 2026-09-18 rebalance funding-visibility contract.
///
/// The rule: a funding shortfall explains the basket, it does not erase it.
/// Every path that knows about money must keep the fitted legs on screen and
/// say how much is missing. The screen previously answered a low Zerodha
/// balance with an orange card carrying no numbers, "0 BUY / 0 SELL" and
/// "No rebalance actions available" — the customer could not see what would
/// trade or what to add.
///
/// Source-content pins, matching the house style of
/// `broker_connection_verification_test.dart`. Mirrors Alphab2bapp
/// `RebalanceReviewScreen` (`blocking && !fundingConsent.required`) and
/// `LowFundsRebalanceWarning`.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

String _read(String path) => File(path).readAsStringSync();

void main() {
  final page = _read('lib/components/home/portfolio/RebalanceReviewPage.dart');
  final api = _read('lib/service/AqApiService.dart');
  final fundingReview = _read('lib/models/rebalance_funding_review.dart');

  group('A blocking contract is not a dead end when it is the funding decision', () {
    test(
      'both calculate paths exempt fundingConsent from the early return',
      () {
        final guards = RegExp(
          r'if \(_contractBlocking && !_fundingConsentRequired\) return null;',
        ).allMatches(page).length;
        expect(
          guards,
          2,
          reason: 'calculate and the retry path must both keep the legs',
        );
        expect(page, isNot(contains('if (_contractBlocking) return null;')));
      },
    );

    test('fundingConsent is parsed by the shared review projection', () {
      expect(fundingReview, contains("contract['fundingConsent']"));
      for (final field in [
        '_fundingDesiredAmount',
        '_fundingFundedAmount',
        '_fundingShortfall',
      ]) {
        expect(page, contains(field));
      }
    });

    test('the funding panel renders above the legs, not instead of them', () {
      final cardIdx = page.indexOf(
        'if (_fundingReviewVisible) _fundingConsentCard(),',
      );
      final legsIdx = page.indexOf('_actionsSection(),');
      expect(cardIdx, greaterThan(-1));
      expect(legsIdx, greaterThan(cardIdx));
      // The legs section must not be gated on the contract being non-blocking.
      expect(
        page,
        isNot(
          contains(
            'if (!_contractBlocking &&\n                          !_calculationFailed &&\n                          !(_partiallyExecuted',
          ),
        ),
      );
    });

    test('the generic blocking card stands down for the funding case', () {
      expect(
        page,
        contains(
          '!_fundingConsentRequired &&\n                          _serverErrorMessage != null',
        ),
      );
    });
  });

  group('Both funding choices are reachable', () {
    test('both choices are calculation-only and never reduce the target', () {
      expect(api, contains("'continueWithAvailableFunds': true"));
      expect(api, contains("'attemptWithInsufficientFunds': true"));
      expect(page, contains('continueWithAvailableFunds: !attemptBroker'));
      expect(page, contains('attemptWithInsufficientFunds: attemptBroker'));
      expect(page, isNot(contains('AqApiService.instance.reduceToFunded(')));
      expect(page, isNot(contains('Update total investment to')));
      expect(api, isNot(contains('Future<http.Response> reduceToFunded(')));
      expect(api, isNot(contains('rebalance/reduce-to-funded')));
    });

    test('add-funds keeps the investment amount unchanged', () {
      final idx = page.indexOf('Future<void> _showAddFundsInstructions()');
      expect(idx, greaterThan(-1));
      final block = page.substring(idx, idx + 1800);
      expect(block, contains('Your investment amount will remain unchanged.'));
      expect(block, isNot(contains('reduceToFunded')));
    });

    test('Execute routes to the decision instead of placing orders', () {
      final gateIdx = page.indexOf('if (_fundingConsentRequired) {');
      final contractGateIdx = page.indexOf(
        "if (_contractActionCode != null && _contractActionCode != 'EXECUTE')",
      );
      expect(gateIdx, greaterThan(-1));
      expect(
        gateIdx,
        lessThan(contractGateIdx),
        reason: 'the funding decision precedes the generic contract gate',
      );
    });

    test('the primary button is not greyed out in the funding case', () {
      final idx = page.indexOf('bool get _primaryActionDisabled =>');
      final block = page.substring(idx, idx + 900);
      expect(block, contains('!_fundingConsentRequired'));
      expect(page, contains('? _showFundingDecision'));
    });
  });

  group('A low-allowed-balance NOTE is not a failed calculation', () {
    test('blocking keys off status, not the message text', () {
      expect(page, contains('_lowAllowedBalanceBlocking = serverStatus == 1;'));
      expect(
        page,
        contains(
          'if (_lowAllowedBalanceBlocking && !_responseHasTrades(data)) {',
        ),
      );
    });

    test('execution gating uses the blocking flag, never the bare flag', () {
      final idx = page.indexOf('bool get _primaryActionDisabled =>');
      final block = page.substring(idx, idx + 700);
      expect(block, contains('_lowAllowedBalanceBlocking'));
      expect(block, isNot(contains('      _lowAllowedBalance ||')));
    });

    test('portfolio shortfall never blocks and never returns early', () {
      final idx = page.indexOf(
        "msgLower.contains('less than required minimum')",
      );
      final block = page.substring(idx, idx + 1500);
      expect(block, contains('INFORMATIONAL ONLY'));
      expect(block, isNot(contains('return null;')));
    });
  });

  group('The warning card always carries numbers', () {
    test('falls back to buying power / minimum when the message has none', () {
      final idx = page.indexOf('Widget _lowAllowedBalanceCard()');
      final block = page.substring(idx, idx + 4200);
      expect(block, contains('Buying Power Available'));
      expect(block, contains('Minimum Investment'));
      expect(block, contains('Amount Still Needed'));
      expect(
        block,
        contains('if (rows.isNotEmpty)'),
        reason: 'an empty info box must not render at all',
      );
    });

    test('copy matches the actual outcome', () {
      final idx = page.indexOf('Widget _lowAllowedBalanceCard()');
      final block = page.substring(idx, idx + 3600);
      expect(block, contains('_hasExecutableActions'));
      expect(
        block,
        contains("so the orders below were fitted to what you have"),
      );
    });
  });

  group('Non-blocking low-funds disclosure', () {
    test('quotes model-admitted buying power, never account cash', () {
      expect(page, contains("_asDouble(marginMap['estBuyingPowerToday'])"));
      expect(page, contains("_asDouble(data['verifiedModelCash'])"));
      expect(page, isNot(contains('liveAvailableCash')));
    });

    test('says the orders are placeable and self-hides without a shortfall', () {
      final idx = page.indexOf('Widget? _lowFundsNoteCard()');
      final block = page.substring(idx, idx + 1600);
      expect(block, contains('You can continue with the orders shown.'));
      expect(block, contains('it does not block these orders'));
      expect(
        block,
        contains(
          'if (addFunds <= 1 &&\n        todayGap <= 1 &&\n        !_fundingAdjusted &&\n        _heldBackLegs.isEmpty) {\n      return null;',
        ),
      );
      expect(block, contains('if (_fundingReviewVisible) return null;'));
    });
  });

  // ── 2026-09-18, tidi prikc1333 / Bluechip Fund / Dhan ──────────────
  // A Rs 2,80,000 intent against Rs 630.49 of funded cash and a
  // Rs 81,877.75 model minimum. The block itself was correct; what the
  // screen said about it was not.
  group(
    'Buying power is the model-admitted budget, not verified model cash',
    () {
      test('the admitted budget is consulted before verifiedModelCash', () {
        final idx = page.indexOf('_modelBuyingPower =');
        final block = page.substring(idx, idx + 400);
        // Order matters: verifiedModelCash is 0 on every first deployment,
        // so reaching it first rendered "Buying Power Available Rs 0" on a
        // calculation that had admitted Rs 630.49 to the model.
        final admitted = block.indexOf("data['cashAllocatedToModel']");
        final budget = block.indexOf("data['activeBudget']");
        final verified = block.indexOf("data['verifiedModelCash']");
        expect(admitted, greaterThan(-1));
        expect(budget, greaterThan(-1));
        expect(verified, greaterThan(-1));
        expect(admitted, lessThan(verified));
        expect(budget, lessThan(verified));
      });

      test('whole-account broker cash is still never quoted', () {
        expect(page, isNot(contains('liveBrokerCashTotal')));
        expect(page, isNot(contains('unallocatedBrokerCash')));
      });
    },
  );

  group('Investment intent is preserved at every funding level', () {
    test('the card offers continuation or broker attempt, never reduction', () {
      final idx = page.indexOf('Widget _fundingConsentCard()');
      final block = page.substring(idx, idx + 6000);
      expect(block, contains('Review stocks and attempt buy'));
      expect(block, contains('Continue with available funds'));
      expect(block, contains('Add funds instead'));
      expect(block, isNot(contains('Update total investment')));
    });

    test('the modal preserves the target and exposes the same choices', () {
      final idx = page.indexOf('Future<void> _showFundingDecision()');
      final block = page.substring(idx, idx + 3200);
      expect(block, contains('Your investment target stays unchanged.'));
      expect(block, contains("canAttempt ? 'attempt' : 'continue'"));
      expect(block, isNot(contains("Navigator.pop(ctx, 'reduce')")));
    });

    test(
      'a zero-funds decision and its successful retry clear failure state',
      () {
        final computeIdx = page.indexOf(
          'if (executableServerActions.isEmpty) {',
        );
        final computeBlock = page.substring(computeIdx,
            page.indexOf('[RebalanceReview] Using server-side calculation:', computeIdx));
        expect(computeBlock, contains('if (_fundingConsentRequired) {'));
        expect(computeBlock, contains('_calculationFailed = false;'));
        expect(
          computeBlock.indexOf('if (_fundingConsentRequired) {'),
          lessThan(computeBlock.indexOf('_calculationFailed = true;')),
          reason:
              'the intentional zero-leg funding decision must not be failed',
        );

        final retryIdx = page.indexOf(
          'Future<void> _recalculateForFundingChoice',
        );
        final retryBlock = page.substring(retryIdx, retryIdx + 2100);
        expect(retryBlock, contains('actions = executable;'));
        expect(retryBlock, contains('_calculationFailed = false;'));
        expect(retryBlock, contains('_serverErrorMessage = null;'));
        expect(retryBlock, contains('termsAccepted = false;'));
      },
    );
  });

  group('One funding message, not three', () {
    test('the orange card stands down while a decision is pending', () {
      expect(
        page,
        contains('if (_lowAllowedBalance && !_fundingReviewVisible)'),
        reason: 'the consent card already carries the message AND the actions',
      );
    });

    test('the consent card carries the numbers the orange card had', () {
      final idx = page.indexOf('Widget _fundingConsentCard()');
      final block = page.substring(idx, idx + 7000);
      // Held shares and spendable cash are separate rows; a single
      // "Available today" budget read as buying power (2026-10-08 Fyers).
      expect(block, isNot(contains("'Available today'")));
      expect(block, contains("'Already invested in this portfolio'"));
      expect(block, contains("'Cash available at broker'"));
      expect(block, contains("'Amount still needed'"));
      expect(block, contains('Investment target:'));
    });
  });
}
