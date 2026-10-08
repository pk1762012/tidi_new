/// Tidi QA sheet #16–#19 (Prince, Dhan `test` portfolio, 2026-10-07).
///
/// Broker truth: attempt 1 placed PCJEWELLER SELL 13, ESSARSHPNG BUY 10 and
/// FOODSIN BUY 2; ESSEX BUY 2 failed (DH-905). IDEA-EQ BUY 7 was deliberately
/// held back (`needsFundsBuys`, insufficient funds after settlement). Check &
/// Retry placed only ESSEX + IDEA (IDEA filled). Nothing was re-ordered — the
/// screens just did not say so.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:tidistockmobileapp/models/held_back_legs.dart';
import 'package:tidistockmobileapp/models/order_result.dart';

String _read(String path) => File(path).readAsStringSync();

void main() {
  group('#18 held-back legs are named, not silently omitted', () {
    test('parses needsFundsBuys and deferredT1Buys, skips cash rows', () {
      final legs = parseHeldBackLegs({
        'needsFundsBuys': [
          {'symbol': 'ESSEX', 'quantity': 1},
          {'symbol': 'IDEA-EQ', 'quantity': 7},
          {'symbol': 'CASH-EQ', 'quantity': 229},
        ],
        'deferredT1Buys': [
          {'symbol': 'FOODSIN-EQ', 'quantity': '2'},
        ],
      });
      expect(legs.map((l) => l.symbol), ['FOODSIN-EQ', 'ESSEX', 'IDEA-EQ']);
      expect(legs.first.reason, 'settlement');
      expect(legs.last.reason, 'funds');
      expect(
        describeHeldBackLegs(legs),
        'FOODSIN-EQ (2 shares), ESSEX (1 share), IDEA-EQ (7 shares)',
      );
    });

    test('missing or malformed lists yield no legs', () {
      expect(parseHeldBackLegs({}), isEmpty);
      expect(parseHeldBackLegs({'needsFundsBuys': 'x'}), isEmpty);
    });

    test('round-trips through the execution screen argument', () {
      const leg = HeldBackLeg(symbol: 'IDEA-EQ', quantity: 7, reason: 'funds');
      final back = HeldBackLeg.fromJson(leg.toJson());
      expect(back.symbol, 'IDEA-EQ');
      expect(back.quantity, 7);
    });

    test('review passes held-back legs to Trade Details, which shows them', () {
      final review = _read(
        'lib/components/home/portfolio/RebalanceReviewPage.dart',
      );
      final exec = _read(
        'lib/components/home/portfolio/ExecutionStatusPage.dart',
      );
      expect(review, contains('_heldBackLegs = parseHeldBackLegs(data);'));
      expect(review, contains('heldBackLegs: [for (final leg in _heldBackLegs)'));
      expect(exec, contains('if (_heldBackLegs.isNotEmpty) _heldBackCard(),'));
    });
  });

  group('#19 earlier fills beside a retry are labelled, not re-ordered', () {
    OrderResult row(String symbol, String side, String status) =>
        OrderResult.fromJson({
          'symbol': symbol,
          'transactionType': side,
          'quantity': 2,
          'orderStatus': status,
        });

    test('carried rows are marked; current retry rows are not', () {
      final merged = mergeRecoveryDisplayResults(
        [
          row('PCJEWELLER-EQ', 'SELL', 'COMPLETE'),
          row('ESSARSHPNG-EQ', 'BUY', 'COMPLETE'),
          row('ESSEX', 'BUY', 'FAILURE'),
        ],
        [row('ESSEX', 'BUY', 'FAILURE'), row('IDEA-EQ', 'BUY', 'COMPLETE')],
      );
      final bySymbol = {for (final r in merged) r.symbol: r};
      expect(bySymbol['PCJEWELLER-EQ']!.carriedForward, isTrue);
      expect(bySymbol['ESSARSHPNG-EQ']!.carriedForward, isTrue);
      expect(bySymbol['ESSEX']!.carriedForward, isFalse);
      expect(bySymbol['IDEA-EQ']!.carriedForward, isFalse);
    });

    test('the mark survives a second retry via toApiJson', () {
      final carried = row('FOODSIN-EQ', 'BUY', 'COMPLETE').asCarriedForward();
      final again = OrderResult.fromJson(carried.toApiJson());
      expect(again.carriedForward, isTrue);
      expect(row('X', 'BUY', 'COMPLETE').toApiJson(),
          isNot(contains('carriedForward')));
    });

    test('Trade Details renders the label', () {
      final exec = _read(
        'lib/components/home/portfolio/ExecutionStatusPage.dart',
      );
      expect(exec, contains('if (result.carriedForward)'));
      expect(exec, contains('not ordered again'));
    });
  });

  group('#16/#17 Back to Home lands on the Home tab with a fresh card', () {
    test('every Back to Home goes through _backToHome', () {
      final exec = _read(
        'lib/components/home/portfolio/ExecutionStatusPage.dart',
      );
      expect(
        RegExp(r'popUntil\(\(route\) => route\.isFirst\)').allMatches(exec).length,
        1,
        reason: 'only inside _backToHome',
      );
      expect(exec, contains('requestRebalanceStatusRefresh();'));
    });

    test('the shell switches to Home and the card re-reads status', () {
      final shell = _read('lib/screens/homeScreen.dart');
      final card = _read('lib/widgets/PortfolioSummaryCard.dart');
      expect(shell, contains('rebalanceStatusRefreshSignal.addListener(_showHomeTab);'));
      expect(shell, contains('currentIndex = 0;'));
      expect(
        card,
        contains(
          'rebalanceStatusRefreshSignal.addListener(_refreshLiveRebalanceStatus);',
        ),
      );
    });
  });
}
