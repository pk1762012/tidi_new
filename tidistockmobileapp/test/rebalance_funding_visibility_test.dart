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

  group('A blocking contract is not a dead end when it is the funding decision',
      () {
    test('both calculate paths exempt fundingConsent from the early return',
        () {
      final guards =
          RegExp(r'if \(_contractBlocking && !_fundingConsentRequired\) return null;')
              .allMatches(page)
              .length;
      expect(guards, 2,
          reason: 'calculate and the retry path must both keep the legs');
      expect(page, isNot(contains('if (_contractBlocking) return null;')));
    });

    test('fundingConsent is parsed off the contract', () {
      expect(page, contains("contract['fundingConsent']"));
      for (final field in [
        '_fundingDesiredAmount',
        '_fundingFundedAmount',
        '_fundingShortfall',
        '_fundingReduceTo',
      ]) {
        expect(page, contains(field));
      }
    });

    test('the funding panel renders above the legs, not instead of them', () {
      final cardIdx = page.indexOf('if (_fundingConsentRequired) _fundingConsentCard(),');
      final legsIdx = page.indexOf('_actionsSection(),');
      expect(cardIdx, greaterThan(-1));
      expect(legsIdx, greaterThan(cardIdx));
      // The legs section must not be gated on the contract being non-blocking.
      expect(
        page,
        isNot(contains('if (!_contractBlocking &&\n                          !_calculationFailed &&\n                          !(_partiallyExecuted')),
      );
    });

    test('the generic blocking card stands down for the funding case', () {
      expect(page, contains('!_fundingConsentRequired &&\n                          _serverErrorMessage != null'));
    });
  });

  group('Both funding choices are reachable', () {
    test('reduce-to-funded is server-authoritative and outcome-checked', () {
      expect(api, contains("Uri.parse('\${ccxtUrl}rebalance/reduce-to-funded')"));
      expect(page, contains("outcome != 'reduced'"));
      expect(page, contains('AqApiService.instance.reduceToFunded('));
    });

    test('the write is anchored to the reviewed plan', () {
      // Without plan_id the server re-reads live cash at tap time, so the
      // amount written can differ from the amount the button quoted.
      expect(api, contains("'plan_id': planId"));
      expect(page, contains('planId: _calculatedPlanId,'));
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
      final contractGateIdx =
          page.indexOf("if (_contractActionCode != null && _contractActionCode != 'EXECUTE')");
      expect(gateIdx, greaterThan(-1));
      expect(gateIdx, lessThan(contractGateIdx),
          reason: 'the funding decision precedes the generic contract gate');
    });

    test('the primary button is not greyed out in the funding case', () {
      expect(
        page,
        contains('!_canModifyInvestmentForContract &&\n          !_fundingConsentRequired'),
      );
      expect(page, contains('? _showFundingDecision'));
    });
  });

  group('A low-allowed-balance NOTE is not a failed calculation', () {
    test('blocking keys off status, not the message text', () {
      expect(page, contains('_lowAllowedBalanceBlocking = serverStatus == 1;'));
      expect(
        page,
        contains('if (_lowAllowedBalanceBlocking && !_responseHasTrades(data)) {'),
      );
    });

    test('execution gating uses the blocking flag, never the bare flag', () {
      final idx = page.indexOf('bool get _primaryActionDisabled =>');
      final block = page.substring(idx, idx + 700);
      expect(block, contains('_lowAllowedBalanceBlocking'));
      expect(block, isNot(contains('      _lowAllowedBalance ||')));
    });

    test('portfolio shortfall never blocks and never returns early', () {
      final idx = page.indexOf("msgLower.contains('less than required minimum')");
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
      expect(block, contains('if (rows.isNotEmpty)'),
          reason: 'an empty info box must not render at all');
    });

    test('copy matches the actual outcome', () {
      final idx = page.indexOf('Widget _lowAllowedBalanceCard()');
      final block = page.substring(idx, idx + 3600);
      expect(block, contains('_hasExecutableActions'));
      expect(block, contains("so the orders below were fitted to what you have"));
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
      expect(block, contains('if (addFunds <= 1 && todayGap <= 1 && !_fundingAdjusted) return null;'));
      expect(block, contains('if (_fundingConsentRequired) return null;'));
    });
  });
}
