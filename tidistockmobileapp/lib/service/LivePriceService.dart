import 'package:flutter/foundation.dart';
import 'package:tidistockmobileapp/service/AqApiService.dart';
import 'package:tidistockmobileapp/utils/market_symbol.dart';

/// Fetches live market prices for a list of stock symbols.
/// Uses the websocket REST endpoint (market-data/ltp) which supports
/// individual stocks with -EQ suffix.
class LivePriceService {
  LivePriceService._();
  static final LivePriceService instance = LivePriceService._();

  /// Fetch LTP for multiple symbols in a single batch call.
  /// Returns map: symbol → ltp (double).
  Future<Map<String, double>> fetchLtps(List<String> symbols) async {
    if (symbols.isEmpty) return {};
    try {
      final orders = symbols
          .where((s) => s.isNotEmpty && !s.contains('CASH'))
          .map((s) => {'symbol': s, 'exchange': 'NSE'})
          .toList();
      final result = await AqApiService.instance.fetchMarketDataLtp(orders);
      debugPrint(
        '[LivePriceService] fetchLtps: ${result.length} prices for ${symbols.length} symbols',
      );
      return alignPricesToRequestedSymbols(symbols, result);
    } catch (e) {
      debugPrint('[LivePriceService] fetchLtps error: $e');
      return {};
    }
  }

  /// Update a list of holdings maps in-place with live prices.
  /// Each map should have 'symbol', 'qty', 'avgPrice' keys.
  /// Adds/updates 'ltp' and 'pnl' keys.
  /// Returns updated totals as (invested, current).
  Future<(double, double)> updateHoldingsWithLivePrices(
    List<Map<String, dynamic>> holdings,
  ) async {
    final symbols = holdings
        .map((h) => (h['symbol'] as String? ?? ''))
        .where((s) => s.isNotEmpty)
        .toList();

    final ltps = await fetchLtps(symbols);

    double totalInvested = 0;
    double totalCurrent = 0;

    for (final h in holdings) {
      final symbol = (h['symbol'] as String? ?? '');
      final qty = (h['qty'] as num?)?.toDouble() ?? 0;
      final avgPrice = (h['avgPrice'] as num?)?.toDouble() ?? 0;
      final ltp = ltps[symbol] ?? (h['ltp'] as num?)?.toDouble() ?? avgPrice;

      h['ltp'] = ltp;
      h['pnl'] = (ltp - avgPrice) * qty;

      totalInvested += avgPrice * qty;
      totalCurrent += ltp * qty;
    }

    return (totalInvested, totalCurrent);
  }
}
