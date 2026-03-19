class PortfolioHolding {
  final String symbol;
  final int quantity;
  final double avgPrice;
  final double? ltp;
  final double? pnl;
  final double? pnlPercent;
  final double? allocationPercent;
  final String? exchange;

  PortfolioHolding({
    required this.symbol,
    required this.quantity,
    required this.avgPrice,
    this.ltp,
    this.pnl,
    this.pnlPercent,
    this.allocationPercent,
    this.exchange,
  });

  static int _toInt(dynamic v) {
    if (v == null) return 0;
    if (v is int) return v;
    if (v is double) return v.toInt();
    if (v is String) return int.tryParse(v) ?? 0;
    return 0;
  }

  static double _toDouble(dynamic v) {
    if (v == null) return 0;
    if (v is double) return v;
    if (v is int) return v.toDouble();
    if (v is String) return double.tryParse(v) ?? 0;
    return 0;
  }

  factory PortfolioHolding.fromJson(Map<String, dynamic> json) {
    final qty = _toInt(json['quantity'] ?? json['qty'] ?? json['filledShares']);
    final avg = _toDouble(json['avgPrice'] ?? json['avg_price'] ?? json['averagePrice'] ?? json['averageEntryPrice'] ?? json['price']);
    final ltp = json['ltp'] != null ? _toDouble(json['ltp'])
        : json['lastPrice'] != null ? _toDouble(json['lastPrice'])
        : null;

    double? pnl;
    double? pnlPercent;
    if (ltp != null && avg > 0) {
      pnl = (ltp - avg) * qty;
      pnlPercent = ((ltp - avg) / avg) * 100;
    }

    return PortfolioHolding(
      symbol: (json['symbol'] ?? json['tradingSymbol'] ?? '').toString(),
      quantity: qty,
      avgPrice: avg,
      ltp: ltp,
      pnl: json['pnl'] != null ? _toDouble(json['pnl']) : pnl,
      pnlPercent: json['pnlPercent'] != null ? _toDouble(json['pnlPercent']) : pnlPercent,
      allocationPercent: json['allocationPercent'] != null ? _toDouble(json['allocationPercent']) : null,
      exchange: (json['exchange'] ?? 'NSE').toString(),
    );
  }

  double get investedValue => avgPrice * quantity;
  double get currentValue => (ltp ?? avgPrice) * quantity;
}
