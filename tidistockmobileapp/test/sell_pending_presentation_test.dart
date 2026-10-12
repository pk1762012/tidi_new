import 'package:flutter_test/flutter_test.dart';
import 'package:tidistockmobileapp/models/order_result.dart';
import 'package:tidistockmobileapp/models/sell_pending_message.dart';

// 2026-10-12 Tidi/Zerodha: ESSARSHPNG LIMIT sell rested OPEN for 17 minutes;
// the held buys read "FAILED" and the banner never named the open sell.

OrderResult _row(String symbol, String side, String status,
        {String? classification, String? tag, int qty = 1, String? orderId}) =>
    OrderResult.fromJson({
      'symbol': symbol,
      'transactionType': side,
      'quantity': qty,
      'orderStatus': status,
      if (classification != null) 'classification': classification,
      if (tag != null) 'publisherTag': tag,
      if (orderId != null) 'orderId': orderId,
    });

List<OrderResult> _incident({String essarStatus = 'OPEN'}) => [
      _row('ESSARSHPNG-EQ', 'SELL', essarStatus, tag: 't1', qty: 6),
      _row('IDEA-EQ', 'SELL', 'COMPLETE', tag: 't2'),
      _row('FOODSIN-EQ', 'BUY', 'NOT_SUBMITTED',
          classification: awaitingSellClassification, tag: 't3'),
      _row('RPOWER-EQ', 'BUY', 'NOT_SUBMITTED',
          classification: awaitingSellClassification, tag: 't4'),
    ];

const _openSells = [
  {'symbol': 'ESSARSHPNG-EQ', 'publisherTag': 't1', 'quantity': 6, 'limitPrice': 16.33},
];

void main() {
  test('held buy is waiting, not a failure', () {
    final buy = _incident()[2];
    expect(buy.isAwaitingSell, isTrue);
    expect(buy.isNotAttempted, isTrue);
  });

  test('banner names the open sell, quantity and the limit sent to Kite', () {
    final text = sellPendingBannerText(
        results: _incident(), openSells: _openSells, brokerName: 'Zerodha');
    expect(text, startsWith(
        'Your sell of ESSARSHPNG (6 shares at ₹16.33) is open at Zerodha, waiting for a buyer.'));
    expect(text, contains('Your 2 buys will be placed only after the sell completes.'));
    expect(text, isNot(contains('IDEA')));
  });

  test('banner flips to "sells complete" once the fill is seen', () {
    final text = sellPendingBannerText(
        results: _incident(essarStatus: 'COMPLETE'), openSells: _openSells);
    expect(text,
        'Your sell orders are complete. Tap Check & Retry Orders below to place the remaining 2 buys.');
  });

  test('banner still names the sell when the limit price is unknown', () {
    final text = sellPendingBannerText(results: _incident(), openSells: const []);
    expect(text, startsWith('Your sell of ESSARSHPNG (6 shares) is open at Zerodha'));
  });

  test('a repeated not-submitted snapshot does not repaint a held buy red', () {
    final current = _incident();
    final polled = [_row('FOODSIN-EQ', 'BUY', 'NOT_SUBMITTED', tag: 't3')];
    final merged = mergePublisherOrderResults(current, polled);
    expect(merged[2].isAwaitingSell, isTrue);
  });

  test('broker evidence for a held buy replaces the waiting row', () {
    final current = _incident();
    final polled = [_row('FOODSIN-EQ', 'BUY', 'COMPLETE', tag: 't3', orderId: 'o1')];
    final merged = mergePublisherOrderResults(current, polled);
    expect(merged[2].isSuccess, isTrue);
    expect(merged[2].isAwaitingSell, isFalse);
  });
}
