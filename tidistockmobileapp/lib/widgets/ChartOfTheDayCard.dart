import 'package:flutter/material.dart';
import 'package:tidistockmobileapp/components/home/market/FundamentalScansScreen.dart';
import 'package:tidistockmobileapp/service/AppConfigService.dart';
import 'package:tidistockmobileapp/service/StockChartService.dart';
import 'package:tidistockmobileapp/widgets/StockChartSheet.dart';

/// "Today's charts" on Home: three stocks from the scan of the day, rotating
/// daily. Tapping one opens the real stock chart, with the other two as tabs.
/// Hidden when the scans have no stocks, so the card never shows filler.
class ChartOfTheDayCard extends StatefulWidget {
  const ChartOfTheDayCard({super.key});

  static const int count = 3;

  /// Picks [count] stocks from [scan], moving along the list each day.
  static List<FundamentalScanStock> pickStocks(
    FundamentalScanItem scan, [
    DateTime? now,
  ]) {
    final stocks = scan.stocks
        .where((s) => s.symbol.trim().isNotEmpty && !isIndexSymbol(s.symbol))
        .toList();
    if (stocks.length <= count) return stocks;
    final day = (now ?? DateTime.now()).difference(DateTime(2026, 1, 1)).inDays;
    final start = (day * count) % stocks.length;
    return [for (var i = 0; i < count; i++) stocks[(start + i) % stocks.length]];
  }

  @override
  State<ChartOfTheDayCard> createState() => _ChartOfTheDayCardState();
}

class _ChartOfTheDayCardState extends State<ChartOfTheDayCard> {
  FundamentalScanItem? _scan;
  List<FundamentalScanStock> _stocks = const [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final scans = await AppConfigService.instance.fetchFundamentalScans();
      final scan = FundamentalScanItem.ofTheDay(scans);
      if (!mounted || scan == null) return;
      setState(() {
        _scan = scan;
        _stocks = ChartOfTheDayCard.pickStocks(scan);
      });
    } catch (_) {}
  }

  void _open(FundamentalScanStock stock) {
    StockChartSheet.open(
      context,
      stocks: [
        for (final s in _stocks)
          StockChartTarget(symbol: s.symbol, exchange: 'NSE', lastPrice: s.ltp),
      ],
      initialSymbol: stock.symbol,
      title: "Today's charts",
    );
  }

  @override
  Widget build(BuildContext context) {
    final scan = _scan;
    if (scan == null || _stocks.isEmpty) return const SizedBox.shrink();
    return ValueListenableBuilder<String>(
      valueListenable: AppConfigService.instance.languageNotifier,
      builder: (context, lang, _) {
        final isKn = lang == 'kn';
        final scanTitle =
            isKn && (scan.titleKn?.isNotEmpty ?? false) ? scan.titleKn! : scan.titleEn;
        return Container(
          margin: const EdgeInsets.fromLTRB(12, 4, 12, 12),
          padding: const EdgeInsets.all(15),
          decoration: BoxDecoration(
            gradient: const LinearGradient(
              colors: [Color(0xFF1E1B4B), Color(0xFF312E81)],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
            borderRadius: BorderRadius.circular(18),
            boxShadow: [
              BoxShadow(
                color: const Color(0xFF1E1B4B).withValues(alpha: 0.22),
                blurRadius: 12,
                offset: const Offset(0, 5),
              ),
            ],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Icon(Icons.candlestick_chart_rounded,
                      size: 18, color: Color(0xFFFDE68A)),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      isKn ? 'ಇಂದಿನ ಚಾರ್ಟ್‌ಗಳು' : "Today's charts",
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(
                      color: const Color(0xFFF59E0B).withValues(alpha: 0.22),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(
                      isKn ? 'ಶೈಕ್ಷಣಿಕ' : 'EDUCATIONAL',
                      style: const TextStyle(
                        color: Color(0xFFFDE68A),
                        fontSize: 10,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Text(
                isKn
                    ? '"$scanTitle" ಸ್ಕ್ಯಾನ್‌ನ ಸ್ಟಾಕ್‌ಗಳು. ಚಾರ್ಟ್ ನೋಡಲು ಟ್ಯಾಪ್ ಮಾಡಿ.'
                    : 'Stocks from the "$scanTitle" scan. Tap one to study its chart.',
                style: const TextStyle(color: Colors.white70, fontSize: 12, height: 1.35),
              ),
              const SizedBox(height: 10),
              for (final s in _stocks) _row(s, isKn),
              const SizedBox(height: 2),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      isKn
                          ? 'ಸ್ಕ್ಯಾನ್ ಮಾನದಂಡಗಳಿಂದ ಆಯ್ಕೆ, ಶಿಫಾರಸು ಅಲ್ಲ.'
                          : 'Picked by scan criteria, not a recommendation.',
                      style: const TextStyle(color: Colors.white54, fontSize: 10.5),
                    ),
                  ),
                  InkWell(
                    onTap: () => Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => FundamentalScansScreen(initialScanId: scan.id),
                      ),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 4),
                      child: Text(
                        isKn ? 'ಸ್ಕ್ಯಾನ್ ನೋಡಿ →' : 'View scan →',
                        style: const TextStyle(
                          color: Color(0xFFC7D2FE),
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _row(FundamentalScanStock s, bool isKn) {
    final dd = s.drawdownFromHighPct;
    final detail = dd == null
        ? s.sector
        : dd <= 0.5
            ? (isKn ? '52 ವಾರದ ಗರಿಷ್ಠದ ಬಳಿ' : 'Near 52-week high')
            : (isKn
                ? '52 ವಾರದ ಗರಿಷ್ಠಕ್ಕಿಂತ ${dd.toStringAsFixed(1)}% ಕೆಳಗೆ'
                : '${dd.toStringAsFixed(1)}% below 52-week high');
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: Colors.white.withValues(alpha: 0.09),
        borderRadius: BorderRadius.circular(12),
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: () => _open(s),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        s.symbol.replaceAll(RegExp(r'\.(NS|BO)$'), ''),
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 14,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        detail,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(color: Colors.white60, fontSize: 11),
                      ),
                    ],
                  ),
                ),
                if (s.ltp != null)
                  Text(
                    '₹${s.ltp!.toStringAsFixed(2)}',
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                const SizedBox(width: 8),
                const Icon(Icons.show_chart_rounded, size: 18, color: Color(0xFFC7D2FE)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
