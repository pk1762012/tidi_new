/// BUY quantity the server deliberately left OUT of the submitted basket
/// because funds were not yet available (`needsFundsBuys`) or depend on sale
/// proceeds settling (`deferredT1Buys`). These legs are offered later by
/// Check & Retry / Repair as FUNDING_PENDING rows.
///
/// They were never named on screen, so a held-back leg appearing on retry
/// looked like an order that had "gone missing" from the first attempt
/// (Tidi QA #18, 2026-10-07 Dhan: IDEA-EQ 7 held back for funds, then
/// offered and filled on Check & Retry).
class HeldBackLeg {
  final String symbol;
  final int quantity;

  /// `settlement` when the quantity waits on today's sale proceeds;
  /// `funds` when more buying power is needed.
  final String reason;

  const HeldBackLeg({
    required this.symbol,
    required this.quantity,
    required this.reason,
  });

  Map<String, dynamic> toJson() => {
    'symbol': symbol,
    'quantity': quantity,
    'reason': reason,
  };

  factory HeldBackLeg.fromJson(Map<String, dynamic> json) => HeldBackLeg(
    symbol: json['symbol']?.toString() ?? '',
    quantity: _int(json['quantity']),
    reason: json['reason']?.toString() == 'settlement' ? 'settlement' : 'funds',
  );
}

int _int(dynamic value) {
  if (value is num) return value.toInt();
  return int.tryParse(value?.toString() ?? '') ?? 0;
}

/// Synthetic advisor cash-reserve rows are not stocks and must never be
/// presented as a held-back purchase (Pinky ₹229 phantom top-up class).
bool _isCashRow(String symbol) {
  final s = symbol.trim().toUpperCase();
  return s == 'CASH' || s == 'CASH-EQ';
}

/// Parse held-back legs from a /rebalance/calculate response.
List<HeldBackLeg> parseHeldBackLegs(Map<String, dynamic> response) {
  final legs = <HeldBackLeg>[];
  void read(dynamic rows, String reason) {
    if (rows is! List) return;
    for (final row in rows) {
      if (row is! Map) continue;
      final symbol =
          (row['symbol'] ?? row['tradingSymbol'] ?? '').toString().trim();
      final quantity = _int(row['quantity']);
      if (symbol.isEmpty || quantity <= 0 || _isCashRow(symbol)) continue;
      legs.add(HeldBackLeg(symbol: symbol, quantity: quantity, reason: reason));
    }
  }

  read(response['deferredT1Buys'], 'settlement');
  read(response['needsFundsBuys'], 'funds');
  return legs;
}

/// "IDEA-EQ (7 shares), ESSEX (1 share)".
String describeHeldBackLegs(List<HeldBackLeg> legs) => legs
    .map(
      (leg) =>
          '${leg.symbol} (${leg.quantity} share${leg.quantity == 1 ? '' : 's'})',
    )
    .join(', ');
