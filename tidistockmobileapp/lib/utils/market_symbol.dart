String canonicalMarketSymbol(String symbol) {
  var normalized = symbol.trim().toUpperCase();
  for (final suffix in const ['-EQ', '-BE']) {
    if (normalized.endsWith(suffix)) {
      normalized = normalized.substring(0, normalized.length - suffix.length);
      break;
    }
  }
  return normalized;
}

/// Re-key market-data prices to the symbols requested by the screen.
///
/// The portfolio ledger commonly stores `IDEA` while the quote service returns
/// `IDEA-EQ`. Without this alias the row can receive a price through another
/// response path while the aggregate still considers that symbol missing.
Map<String, double> alignPricesToRequestedSymbols(
  List<String> requested,
  Map<String, double> fetched,
) {
  final byCanonical = <String, double>{};
  for (final entry in fetched.entries) {
    if (entry.value > 0) {
      byCanonical[canonicalMarketSymbol(entry.key)] = entry.value;
    }
  }

  return {
    for (final symbol in requested)
      if ((fetched[symbol] ?? byCanonical[canonicalMarketSymbol(symbol)]) !=
          null)
        symbol: fetched[symbol] ?? byCanonical[canonicalMarketSymbol(symbol)]!,
  };
}
