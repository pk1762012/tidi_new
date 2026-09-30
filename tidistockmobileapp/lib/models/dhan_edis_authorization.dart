String normalizeDhanEdisSymbol(Object? value) {
  return (value ?? '')
      .toString()
      .replaceAll(RegExp(r'[-.]EQ$', caseSensitive: false), '')
      .replaceAll(RegExp(r'\.NS$', caseSensitive: false), '')
      .replaceAll(RegExp(r'\.BSE$', caseSensitive: false), '')
      .trim()
      .toUpperCase();
}

int dhanEdisQuantity(Object? value) {
  if (value is num) return value.toInt();
  return double.tryParse((value ?? '').toString())?.toInt() ?? 0;
}

/// Dhan eDIS is quantity- and holding-specific. A non-empty inquiry response
/// is not approval: every requested delivery SELL must have a matching row
/// with eDIS enabled and enough approved quantity.
bool dhanEdisCoversSellOrders(
  Object? response,
  List<Map<String, dynamic>> orders,
) {
  Object? rawRows = response;
  if (response is Map) {
    rawRows = response['data'] ?? response['holdings'];
  }
  if (rawRows is! List || rawRows.isEmpty) return false;

  final requirements = <String, int>{};
  for (final order in orders) {
    final side = (order['transactionType'] ?? order['type'] ?? 'SELL')
        .toString()
        .toUpperCase();
    if (side != 'SELL') continue;
    final symbol = normalizeDhanEdisSymbol(
      order['symbol'] ?? order['tradingSymbol'],
    );
    final quantity = dhanEdisQuantity(order['quantity'] ?? order['qty']);
    if (symbol.isEmpty || quantity <= 0) return false;
    final exchange = (order['exchange'] ?? '').toString().trim().toUpperCase();
    final key = '$symbol|$exchange';
    requirements[key] = (requirements[key] ?? 0) + quantity;
  }
  if (requirements.isEmpty) return true;

  final rows = rawRows.whereType<Map>().toList();
  for (final entry in requirements.entries) {
    final split = entry.key.split('|');
    final symbol = split.first;
    final exchange = split.length > 1 ? split[1] : '';
    final matches = rows.where((row) {
      final rowSymbol = normalizeDhanEdisSymbol(
        row['symbol'] ?? row['tradingSymbol'],
      );
      if (rowSymbol != symbol) return false;
      final rowExchange = (row['exchange'] ?? '')
          .toString()
          .trim()
          .toUpperCase();
      return exchange.isEmpty || rowExchange.isEmpty || rowExchange == exchange;
    });

    final covered = matches.any((row) {
      final edis =
          row['edis'] == true ||
          row['edis']?.toString().toUpperCase() == 'TRUE';
      final approved = dhanEdisQuantity(
        row['aprvdQty'] ??
            row['approvedQty'] ??
            row['authorizedQuantity'] ??
            row['authQty'],
      );
      return edis && approved >= entry.value;
    });
    if (!covered) return false;
  }
  return true;
}
