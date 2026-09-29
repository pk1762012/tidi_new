/// FUNDING_PENDING Repair legs (Phase 2, ccxt `fade4998`, 2026-09-20) —
/// tidi port of Alphab2bapp `604e4c8` / `eceb43c`.
///
/// Pure helpers are tested directly; the Repair-page wiring is pinned by
/// source content in the house style of
/// `rebalance_funding_visibility_test.dart`.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:tidistockmobileapp/components/home/portfolio/fund_pending_gap.dart';

String _read(String path) => File(path).readAsStringSync();

void main() {
  group('summarizeFundingPendingLegs', () {
    test('sums fundingRequired over FUNDING_PENDING BUY legs only', () {
      final s = summarizeFundingPendingLegs([
        {
          'symbol': 'WABAG',
          'quantity': 6,
          'transactionType': 'BUY',
          'isFundingPending': true,
          'fundingRequired': 12608.4,
        },
        {
          'symbol': 'MFCC',
          'quantity': 3,
          'transactionType': 'BUY',
          'isFundingPending': true,
          'fundingRequired': 0,
          'frozenPrice': 100.25,
        },
        {
          'symbol': 'X',
          'quantity': 2,
          'transactionType': 'SELL',
          'isFundingPending': true,
          'fundingRequired': 999,
        },
        {
          'symbol': 'Y',
          'quantity': 2,
          'transactionType': 'BUY',
          'isFundingPending': false,
          'fundingRequired': 999,
        },
      ]);
      expect(s.count, 2);
      expect(s.total, 12608.4 + 300.75);
    });

    test(
      'a live price beats the frozen price when fundingRequired is absent',
      () {
        final s = summarizeFundingPendingLegs([
          {
            'symbol': 'A',
            'quantity': 2,
            'transactionType': 'BUY',
            'isFundingPending': true,
            'frozenPrice': 50,
          },
        ], getPrice: (_) => 55);
        expect(s.total, 110);
      },
    );

    test('nothing pending → none', () {
      expect(summarizeFundingPendingLegs(const []).count, 0);
      expect(summarizeFundingPendingLegs(const []).total, 0);
    });
  });

  group('fundPendingEntry', () {
    test('is a fund_pending capital instruction on top of the read base', () {
      final e = fundPendingEntry(
        preview: {'status': 0, 'baseInvestmentAmount': 250000.0},
        gapAmount: 12608.4,
        dateTime: '2026-09-21T00:00:00.000Z',
      );
      expect(e['changeMode'], 'fund_pending');
      expect(e['inputMode'], 'fund_pending');
      expect(e['investmentIntentVersion'], 2);
      expect(e['changeAmount'], 12609);
      expect(e['enteredAmount'], 12609);
      expect(e['baseInvestmentAmount'], 250000.0);
      expect(e['amount'], 262609.0);
      expect(e['reason'], 'complete_allocation_gap');
      expect(e['includePnl'], false);
    });

    test('never writes a guessed base', () {
      expect(
        () => fundPendingEntry(
          preview: {'status': 1},
          gapAmount: 100,
          dateTime: 'x',
        ),
        throwsA(isA<StateError>()),
      );
      expect(
        () => fundPendingEntry(preview: null, gapAmount: 100, dateTime: 'x'),
        throwsA(isA<StateError>()),
      );
    });

    test('refuses a zero gap', () {
      expect(
        () => fundPendingEntry(
          preview: {'status': 0, 'baseInvestmentAmount': 1},
          gapAmount: 0,
          dateTime: 'x',
        ),
        throwsA(isA<StateError>()),
      );
    });
  });

  group('Repair page wiring', () {
    final page = _read(
      'lib/components/home/portfolio/RebalanceReviewPage.dart',
    );
    final api = _read('lib/service/AqApiService.dart');

    test(
      'repair rows carry the FUNDING_PENDING fields off the backend leg',
      () {
        expect(
          page,
          contains("isFundingPending: trade['isFundingPending'] == true"),
        );
        expect(
          page,
          contains("fundingRequired: _asDouble(trade['fundingRequired'])"),
        );
        expect(page, contains("frozenPrice: _asDouble(trade['frozenPrice'])"));
      },
    );

    test('the panel renders above the legs, only in Repair mode', () {
      final panelIdx = page.indexOf(
        'if (widget.repairMode) _fundingPendingCard(),',
      );
      final legsIdx = page.indexOf('_actionsSection(),');
      expect(panelIdx, greaterThan(-1));
      expect(legsIdx, greaterThan(panelIdx));
      expect(page, contains('is waiting for funds'));
      expect(page, contains('to complete this allocation'));
      expect(
        page,
        contains('Recorded ✓ — transfer the funds, then refresh Repair.'),
      );
      expect(page, contains('Funds verified — ready to execute'));
      expect(page, contains('_refreshRepairFundingAvailability()'));
      expect(page, contains("data['availablecash'] ?? data['availableCash']"));
    });

    test('rows show the amber chip', () {
      expect(page, contains("'Waiting for funds'"));
      expect(page, contains("'Funds verified'"));
    });

    test(
      'the instruction is recorded through investment-preview + insert-user-doc',
      () {
        expect(api, contains("rebalance/investment-preview"));
        expect(
          api,
          contains(
            'Future<Map<String, dynamic>> recordFundPendingInstruction(',
          ),
        );
        expect(api, contains('subscriptionAmountRaw: [entry]'));
        expect(
          page,
          contains('AqApiService.instance.recordFundPendingInstruction('),
        );
      },
    );
  });

  test('cash-reservation review CTA stays enabled without trade legs', () {
    final page = File(
      'lib/components/home/portfolio/RebalanceReviewPage.dart',
    ).readAsStringSync();

    expect(
      page,
      contains(
        '!_hasExecutableActions &&\n'
        '          !_canRetryCalculation &&\n'
        '          !_canModifyInvestmentForContract &&\n'
        '          !_canReviewOtherPortfolio',
      ),
    );
    expect(
      page,
      contains(
        '_canReviewOtherPortfolio\n'
        '                            ? _reviewOtherPortfolio',
      ),
    );
  });
}
