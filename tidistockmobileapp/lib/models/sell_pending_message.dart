import 'order_result.dart';

/// Banner text for a Publisher run paused because a SELL is still working at
/// the broker (SDK recovery reason `sell_pending`).
///
/// Built from the live rows so it changes the moment the poll sees the fill.
/// [openSells] is the SDK's `recovery.openSells` (symbol, quantity,
/// publisherTag, limitPrice sent to Kite); the broker order book does not
/// carry the limit price for a working order, so the SDK is the only source.
String sellPendingBannerText({
  required List<OrderResult> results,
  required List<Map<String, dynamic>> openSells,
  String brokerName = 'Zerodha',
}) {
  final sells = results
      .where((row) => row.transactionType.trim().toUpperCase() == 'SELL')
      .toList();
  final heldBuys = results.where((row) => row.isAwaitingSell).length;
  final buyNoun = heldBuys == 1 ? 'buy' : 'buys';

  if (sells.isNotEmpty && sells.every((row) => row.isSuccess)) {
    return heldBuys > 0
        ? 'Your sell orders are complete. Tap Check & Retry Orders below to '
              'place the remaining $heldBuys $buyNoun.'
        : 'Your sell orders are complete.';
  }

  Map<String, dynamic>? summaryFor(OrderResult row) {
    String base(String s) =>
        s.trim().toUpperCase().replaceAll(RegExp(r'-(EQ|BE)$'), '');
    for (final open in openSells) {
      final tag = open['publisherTag']?.toString();
      if (tag != null && tag.isNotEmpty && tag == row.publisherTag) return open;
    }
    for (final open in openSells) {
      if (base(open['symbol']?.toString() ?? '') == base(row.symbol)) {
        return open;
      }
    }
    return null;
  }

  final parts = <String>[];
  for (final row in sells.where((row) => !row.isSuccess && !row.isFailed)) {
    final summary = summaryFor(row);
    final symbol = row.symbol.replaceAll(RegExp(r'-(EQ|BE)$'), '');
    final limit = double.tryParse(summary?['limitPrice']?.toString() ?? '');
    final remaining = row.remainingQuantity > 0
        ? row.remainingQuantity
        : row.quantity;
    final shares = remaining == 1 ? '1 share' : '$remaining shares';
    parts.add(
      limit != null && limit > 0
          ? '$symbol ($shares at ₹${limit.toStringAsFixed(2)})'
          : '$symbol ($shares)',
    );
  }
  if (parts.isEmpty) {
    return '$brokerName has not confirmed your sell yet, so your buys are on '
        'hold. Do not place the basket again.';
  }
  final subject = parts.length == 1
      ? 'Your sell of ${parts.single} is open at $brokerName, waiting for a '
            'buyer.'
      : 'Your sells of ${parts.join(', ')} are open at $brokerName, waiting '
            'for buyers.';
  final buys = heldBuys > 0
      ? ' Your $heldBuys $buyNoun will be placed only after the sell '
            'completes.'
      : '';
  return '$subject$buys We keep checking while this screen is open. '
      'Do not place the basket again.';
}
