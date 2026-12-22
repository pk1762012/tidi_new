import 'dart:ui' show FontFeature;

import 'package:flutter/material.dart';
import 'package:tidistockmobileapp/service/AppConfigService.dart';
import 'package:tidistockmobileapp/service/StockChartService.dart';
import 'package:tidistockmobileapp/widgets/StockChartSheet.dart';

/// Shared pieces for the scan screens (fundamental scans and the technical
/// screener), so both read the same way: a compact row per stock with a few
/// numbers, details on tap, and a compare basket of up to four stocks.

const _ink = Color(0xFF0F172A);
const _muted = Color(0xFF64748B);
const _line = Color(0xFFE2E8F0);
const _up = Color(0xFF15803D);
const _down = Color(0xFFDC2626);
const _accent = Color(0xFF4338CA);

String fmtPrice(double? v) => v == null ? '—' : '₹${v.toStringAsFixed(2)}';

String fmtMcap(double? v) {
  if (v == null) return '—';
  if (v >= 100000) return '₹${(v / 100000).toStringAsFixed(2)}L Cr';
  if (v >= 1000) return '₹${(v / 1000).toStringAsFixed(1)}K Cr';
  return '₹${v.toStringAsFixed(0)} Cr';
}

String _num(double? v, {String prefix = '', String suffix = '', int dec = 1}) =>
    v == null ? '—' : '$prefix${v.toStringAsFixed(dec)}$suffix';

String cleanSymbol(String s) => s.trim().replaceAll(RegExp(r'\.(NS|BO)$'), '');

// ─────────────────────────────────────────────────────────────────────────
// Compare basket
// ─────────────────────────────────────────────────────────────────────────
class CompareBasket {
  CompareBasket._();
  static final CompareBasket instance = CompareBasket._();

  static const int max = 4;
  final ValueNotifier<List<FundamentalScanStock>> items =
      ValueNotifier<List<FundamentalScanStock>>(const []);

  bool contains(String symbol) {
    final k = cleanSymbol(symbol).toUpperCase();
    return items.value.any((s) => cleanSymbol(s.symbol).toUpperCase() == k);
  }

  /// Adds or removes [stock]. Shows a note when the basket is full.
  void toggle(BuildContext context, FundamentalScanStock stock, {bool isKn = false}) {
    final k = cleanSymbol(stock.symbol).toUpperCase();
    final list = List<FundamentalScanStock>.from(items.value);
    final i = list.indexWhere((s) => cleanSymbol(s.symbol).toUpperCase() == k);
    if (i >= 0) {
      list.removeAt(i);
    } else {
      if (list.length >= max) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          behavior: SnackBarBehavior.floating,
          content: Text(isKn
              ? 'ಒಂದೇ ಬಾರಿಗೆ ಗರಿಷ್ಠ $max ಷೇರುಗಳನ್ನು ಹೋಲಿಸಬಹುದು.'
              : 'You can compare up to $max stocks. Remove one to add another.'),
        ));
        return;
      }
      list.add(stock);
    }
    items.value = List.unmodifiable(list);
  }

  void remove(FundamentalScanStock stock) {
    final k = cleanSymbol(stock.symbol).toUpperCase();
    items.value = List.unmodifiable(
        items.value.where((s) => cleanSymbol(s.symbol).toUpperCase() != k));
  }

  void clear() => items.value = const [];
}

// ─────────────────────────────────────────────────────────────────────────
// Compact stock row
// ─────────────────────────────────────────────────────────────────────────
class ScanStockRow extends StatelessWidget {
  const ScanStockRow({
    super.key,
    required this.symbol,
    this.subtitle,
    this.price,
    this.changePct,
    this.facts = const [],
    required this.onTap,
    this.inCompare,
    this.onCompare,
  });

  final String symbol;
  final String? subtitle;
  final double? price;
  final double? changePct;

  /// Two or three short facts, e.g. "P/E 18.2", "₹12.4K Cr".
  final List<String> facts;
  final VoidCallback onTap;

  /// When [onCompare] is null the row has no compare button.
  final bool? inCompare;
  final VoidCallback? onCompare;

  @override
  Widget build(BuildContext context) {
    final chg = changePct;
    final selected = inCompare == true;
    return Material(
      color: selected ? const Color(0xFFEEF2FF) : Colors.white,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.fromLTRB(12, 10, 8, 10),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: selected ? const Color(0xFFA5B4FC) : _line),
          ),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            cleanSymbol(symbol),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                                fontSize: 14, fontWeight: FontWeight.w800, color: _ink),
                          ),
                        ),
                      ],
                    ),
                    if (subtitle != null && subtitle!.isNotEmpty)
                      Text(
                        subtitle!,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 11, color: _muted),
                      ),
                    if (facts.isNotEmpty) ...[
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 6,
                        runSpacing: 4,
                        children: [for (final f in facts) _fact(f)],
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    fmtPrice(price),
                    style: const TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w800,
                      color: _ink,
                      fontFeatures: [FontFeature.tabularFigures()],
                    ),
                  ),
                  if (chg != null)
                    Text(
                      '${chg >= 0 ? '+' : ''}${chg.toStringAsFixed(2)}%',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        color: chg >= 0 ? _up : _down,
                      ),
                    ),
                ],
              ),
              if (onCompare != null) ...[
                const SizedBox(width: 4),
                IconButton(
                  onPressed: onCompare,
                  visualDensity: VisualDensity.compact,
                  tooltip: selected ? 'Remove from compare' : 'Add to compare',
                  icon: Icon(
                    selected ? Icons.check_circle_rounded : Icons.add_circle_outline_rounded,
                    color: selected ? _accent : const Color(0xFF94A3B8),
                  ),
                ),
              ] else
                const Padding(
                  padding: EdgeInsets.only(left: 4),
                  child: Icon(Icons.chevron_right_rounded, color: Color(0xFF94A3B8)),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _fact(String t) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2.5),
        decoration: BoxDecoration(
          color: const Color(0xFFF1F5F9),
          borderRadius: BorderRadius.circular(8),
        ),
        child: Text(t,
            style: const TextStyle(
                fontSize: 10.5, fontWeight: FontWeight.w600, color: Color(0xFF334155))),
      );
}

/// The three facts shown on a fundamental stock's row.
List<String> fundamentalRowFacts(FundamentalScanStock s) => [
      if (s.peRatio != null) 'P/E ${s.peRatio!.toStringAsFixed(1)}',
      if (s.marketCapCr != null) fmtMcap(s.marketCapCr),
      if (s.drawdownFromHighPct != null)
        s.drawdownFromHighPct! <= 0.5
            ? 'Near 52W high'
            : '${s.drawdownFromHighPct!.toStringAsFixed(0)}% below 52W high',
    ];

// ─────────────────────────────────────────────────────────────────────────
// Compare tray (sits at the bottom of a scan screen)
// ─────────────────────────────────────────────────────────────────────────
class CompareTray extends StatelessWidget {
  const CompareTray({super.key});

  @override
  Widget build(BuildContext context) {
    final basket = CompareBasket.instance;
    return ValueListenableBuilder<List<FundamentalScanStock>>(
      valueListenable: basket.items,
      builder: (context, list, _) {
        if (list.isEmpty) return const SizedBox.shrink();
        final isKn = AppConfigService.instance.languageNotifier.value == 'kn';
        return Container(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
          decoration: BoxDecoration(
            color: _ink,
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.16),
                blurRadius: 10,
                offset: const Offset(0, -3),
              ),
            ],
          ),
          child: SafeArea(
            top: false,
            child: Row(
              children: [
                Expanded(
                  child: SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        for (final s in list)
                          Container(
                            margin: const EdgeInsets.only(right: 6),
                            padding: const EdgeInsets.fromLTRB(9, 5, 5, 5),
                            decoration: BoxDecoration(
                              color: Colors.white.withValues(alpha: 0.14),
                              borderRadius: BorderRadius.circular(14),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(cleanSymbol(s.symbol),
                                    style: const TextStyle(
                                        color: Colors.white,
                                        fontSize: 11.5,
                                        fontWeight: FontWeight.w700)),
                                const SizedBox(width: 3),
                                GestureDetector(
                                  onTap: () => basket.remove(s),
                                  child: const Icon(Icons.close_rounded,
                                      size: 14, color: Colors.white70),
                                ),
                              ],
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                ElevatedButton(
                  onPressed: list.length < 2 ? null : () => showCompareSheet(context),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF10B981),
                    disabledBackgroundColor: Colors.white24,
                    foregroundColor: Colors.white,
                    disabledForegroundColor: Colors.white70,
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                  child: Text(
                    list.length < 2
                        ? (isKn ? 'ಇನ್ನೊಂದು ಸೇರಿಸಿ' : 'Add 1 more')
                        : (isKn
                            ? 'ಹೋಲಿಸಿ (${list.length}/${CompareBasket.max})'
                            : 'Compare (${list.length}/${CompareBasket.max})'),
                    style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────
// Side-by-side comparison (up to four stocks)
// ─────────────────────────────────────────────────────────────────────────
Future<void> showCompareSheet(BuildContext context) async {
  final stocks = CompareBasket.instance.items.value;
  if (stocks.isEmpty) return;
  final isKn = AppConfigService.instance.languageNotifier.value == 'kn';

  final rows = <(String, String?, List<String>)>[
    (isKn ? 'ಬೆಲೆ' : 'Price', null, [for (final s in stocks) fmtPrice(s.ltp)]),
    (isKn ? 'ಮಾರ್ಕೆಟ್ ಕ್ಯಾಪ್' : 'Market cap', null, [for (final s in stocks) fmtMcap(s.marketCapCr)]),
    (isKn ? 'ವಲಯ' : 'Sector', null, [for (final s in stocks) s.sector.isEmpty ? '—' : s.sector]),
    ('P/E', isKn ? 'ಬೆಲೆ ÷ ವಾರ್ಷಿಕ ಗಳಿಕೆ' : 'Price ÷ yearly earnings',
        [for (final s in stocks) _num(s.peRatio, suffix: 'x')]),
    ('P/B', isKn ? 'ಬೆಲೆ ÷ ಪುಸ್ತಕ ಮೌಲ್ಯ' : 'Price ÷ book value',
        [for (final s in stocks) _num(s.pbRatio, suffix: 'x', dec: 2)]),
    ('EPS', isKn ? 'ಪ್ರತಿ ಷೇರಿನ ಗಳಿಕೆ' : 'Earnings per share',
        [for (final s in stocks) _num(s.eps, prefix: '₹')]),
    (isKn ? 'ಡಿವಿಡೆಂಡ್' : 'Dividend yield', null,
        [for (final s in stocks) _num(s.dividendYieldPct, suffix: '%', dec: 2)]),
    ('Beta', isKn ? 'ಮಾರುಕಟ್ಟೆಗೆ ಹೋಲಿಸಿದ ಏರಿಳಿತ' : 'Swing vs the market',
        [for (final s in stocks) _num(s.beta, dec: 2)]),
    (isKn ? '52W ಗರಿಷ್ಠದಿಂದ' : 'From 52W high', null,
        [for (final s in stocks) _num(s.drawdownFromHighPct == null ? null : -s.drawdownFromHighPct!, suffix: '%')]),
  ];

  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.white,
    shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
    builder: (ctx) => DraggableScrollableSheet(
      initialChildSize: 0.8,
      minChildSize: 0.5,
      maxChildSize: 0.95,
      expand: false,
      builder: (_, controller) => Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 14, 8, 6),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    isKn ? 'ಷೇರು ಹೋಲಿಕೆ' : 'Compare stocks',
                    style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: _ink),
                  ),
                ),
                TextButton(
                  onPressed: () {
                    CompareBasket.instance.clear();
                    Navigator.pop(ctx);
                  },
                  child: Text(isKn ? 'ತೆರವುಗೊಳಿಸಿ' : 'Clear'),
                ),
                IconButton(
                    onPressed: () => Navigator.pop(ctx),
                    icon: const Icon(Icons.close_rounded)),
              ],
            ),
          ),
          const Divider(height: 1),
          Expanded(
            child: ListView(
              controller: controller,
              padding: const EdgeInsets.fromLTRB(12, 12, 12, 24),
              children: [
                Table(
                  defaultVerticalAlignment: TableCellVerticalAlignment.middle,
                  columnWidths: {
                    0: const FlexColumnWidth(1.25),
                    for (var i = 0; i < stocks.length; i++) i + 1: const FlexColumnWidth(1),
                  },
                  border: const TableBorder(
                      horizontalInside: BorderSide(color: Color(0xFFF1F5F9))),
                  children: [
                    TableRow(
                      decoration: const BoxDecoration(color: Color(0xFFF8FAFC)),
                      children: [
                        const SizedBox(height: 44),
                        for (final s in stocks)
                          InkWell(
                            onTap: () {
                              Navigator.pop(ctx);
                              StockChartSheet.open(context,
                                  symbol: s.symbol, exchange: 'NSE', lastPrice: s.ltp);
                            },
                            child: Padding(
                              padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
                              child: Column(
                                children: [
                                  Text(cleanSymbol(s.symbol),
                                      textAlign: TextAlign.center,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                          fontSize: 11.5, fontWeight: FontWeight.w800, color: _ink)),
                                  const Text('Chart ›',
                                      style: TextStyle(fontSize: 10, color: _accent)),
                                ],
                              ),
                            ),
                          ),
                      ],
                    ),
                    for (final r in rows)
                      TableRow(children: [
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 9, horizontal: 4),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(r.$1,
                                  style: const TextStyle(
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w700,
                                      color: Color(0xFF334155))),
                              if (r.$2 != null)
                                Text(r.$2!, style: const TextStyle(fontSize: 9.5, color: _muted)),
                            ],
                          ),
                        ),
                        for (final v in r.$3)
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 9, horizontal: 4),
                            child: Text(v,
                                textAlign: TextAlign.center,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w700,
                                  color: _ink,
                                  fontFeatures: [FontFeature.tabularFigures()],
                                )),
                          ),
                      ]),
                  ],
                ),
                const SizedBox(height: 14),
                Text(
                  isKn
                      ? 'ಶೈಕ್ಷಣಿಕ ಹೋಲಿಕೆ ಮಾತ್ರ, ಖರೀದಿ/ಮಾರಾಟ ಶಿಫಾರಸು ಅಲ್ಲ.'
                      : 'Educational comparison only, not a buy or sell recommendation.',
                  style: const TextStyle(fontSize: 11, fontStyle: FontStyle.italic, color: _muted),
                ),
              ],
            ),
          ),
        ],
      ),
    ),
  );
}

// ─────────────────────────────────────────────────────────────────────────
// Stock details sheet (fundamental scans)
// ─────────────────────────────────────────────────────────────────────────
Future<void> showFundamentalStockSheet(
  BuildContext context,
  FundamentalScanStock stock,
) {
  final lang = AppConfigService.instance.languageNotifier.value;
  final isKn = lang == 'kn';
  final metrics = <(String, String, String)>[
    ('P/E', _num(stock.peRatio, suffix: 'x'), isKn ? 'ಬೆಲೆ ÷ ವಾರ್ಷಿಕ ಗಳಿಕೆ' : 'Price ÷ yearly earnings'),
    ('P/B', _num(stock.pbRatio, suffix: 'x', dec: 2), isKn ? 'ಬೆಲೆ ÷ ಪುಸ್ತಕ ಮೌಲ್ಯ' : 'Price ÷ book value'),
    ('EPS', _num(stock.eps, prefix: '₹'), isKn ? 'ಪ್ರತಿ ಷೇರಿನ ಗಳಿಕೆ' : 'Earnings per share'),
    (isKn ? 'ಮಾರ್ಕೆಟ್ ಕ್ಯಾಪ್' : 'Market cap', fmtMcap(stock.marketCapCr), stock.resolvedMarketCapBucket),
    (isKn ? 'ಡಿವಿಡೆಂಡ್' : 'Dividend yield', _num(stock.dividendYieldPct, suffix: '%', dec: 2),
        isKn ? 'ವಾರ್ಷಿಕ ಡಿವಿಡೆಂಡ್ ÷ ಬೆಲೆ' : 'Yearly dividend ÷ price'),
    ('Beta', _num(stock.beta, dec: 2), isKn ? 'ಮಾರುಕಟ್ಟೆಗೆ ಹೋಲಿಸಿದ ಏರಿಳಿತ' : 'Swing vs the market'),
  ];
  final why = stock.whyQualifiedFor(lang);
  final risks = stock.risksFor(lang);

  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.white,
    shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
    builder: (ctx) => DraggableScrollableSheet(
      initialChildSize: 0.72,
      minChildSize: 0.45,
      maxChildSize: 0.95,
      expand: false,
      builder: (_, controller) => ListView(
        controller: controller,
        padding: const EdgeInsets.fromLTRB(18, 10, 18, 24),
        children: [
          Center(
            child: Container(
              width: 40,
              height: 4,
              margin: const EdgeInsets.only(bottom: 12),
              decoration: BoxDecoration(
                  color: const Color(0xFFCBD5E1), borderRadius: BorderRadius.circular(4)),
            ),
          ),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(cleanSymbol(stock.symbol),
                        style: const TextStyle(
                            fontSize: 19, fontWeight: FontWeight.w800, color: _ink)),
                    if (stock.companyName.isNotEmpty)
                      Text(stock.companyName,
                          style: const TextStyle(fontSize: 12, color: _muted)),
                    if (stock.sector.isNotEmpty)
                      Text(
                        '${stock.sector}${stock.isFinancial ? ' · Bank/NBFC rules' : ''}',
                        style: const TextStyle(fontSize: 11.5, color: _muted),
                      ),
                  ],
                ),
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(fmtPrice(stock.ltp),
                      style: const TextStyle(
                          fontSize: 17, fontWeight: FontWeight.w800, color: _ink)),
                  if (stock.changePct != null)
                    Text(
                      '${stock.changePct! >= 0 ? '+' : ''}${stock.changePct!.toStringAsFixed(2)}%',
                      style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: stock.changePct! >= 0 ? _up : _down),
                    ),
                ],
              ),
            ],
          ),
          if (stock.yearLow != null && stock.yearHigh != null && stock.ltp != null) ...[
            const SizedBox(height: 14),
            _RangeBar(low: stock.yearLow!, high: stock.yearHigh!, value: stock.ltp!, isKn: isKn),
          ],
          const SizedBox(height: 16),
          Text(isKn ? 'ಮುಖ್ಯ ಅಂಕಿಅಂಶಗಳು' : 'Key numbers',
              style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800, color: _ink)),
          const SizedBox(height: 8),
          GridView.count(
            crossAxisCount: 2,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            mainAxisSpacing: 8,
            crossAxisSpacing: 8,
            childAspectRatio: 2.5,
            children: [
              for (final m in metrics)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                  decoration: BoxDecoration(
                    color: const Color(0xFFF8FAFC),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: _line),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(m.$1,
                                style: const TextStyle(
                                    fontSize: 10.5, fontWeight: FontWeight.w700, color: _muted)),
                          ),
                          Text(m.$2,
                              style: const TextStyle(
                                  fontSize: 13, fontWeight: FontWeight.w800, color: _ink)),
                        ],
                      ),
                      Text(m.$3,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 9.5, color: Color(0xFF94A3B8))),
                    ],
                  ),
                ),
            ],
          ),
          if (why.isNotEmpty) ...[
            const SizedBox(height: 14),
            _note(Icons.check_circle_outline_rounded, _up,
                isKn ? 'ಏಕೆ ಈ ಸ್ಕ್ಯಾನ್‌ನಲ್ಲಿ' : 'Why it is in this scan', why),
          ],
          if (risks.isNotEmpty) ...[
            const SizedBox(height: 10),
            _note(Icons.warning_amber_rounded, const Color(0xFFD97706),
                isKn ? 'ಗಮನಿಸಬೇಕಾದ ಅಪಾಯಗಳು' : 'Risks to keep in mind', risks),
          ],
          const SizedBox(height: 16),
          Row(
            children: [
              if (!isIndexSymbol(stock.symbol))
                Expanded(
                  child: ElevatedButton.icon(
                    onPressed: () {
                      Navigator.pop(ctx);
                      StockChartSheet.open(context,
                          symbol: stock.symbol, exchange: 'NSE', lastPrice: stock.ltp);
                    },
                    icon: const Icon(Icons.candlestick_chart_rounded, size: 16),
                    label: Text(isKn ? 'ಚಾರ್ಟ್' : 'Chart'),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: _ink,
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    ),
                  ),
                ),
              const SizedBox(width: 8),
              Expanded(
                child: ValueListenableBuilder<List<WatchlistItem>>(
                  valueListenable: AppConfigService.instance.watchlistNotifier,
                  builder: (_, __, ___) {
                    final saved = AppConfigService.instance.isWatchlisted(stock.symbol);
                    return OutlinedButton.icon(
                      onPressed: () => AppConfigService.instance.toggleWatchlistSymbol(
                        stock.symbol,
                        exchange: 'NSE',
                        companyName: stock.companyName,
                        sector: stock.sector,
                        ltp: stock.ltp,
                      ),
                      icon: Icon(saved ? Icons.bookmark_rounded : Icons.bookmark_border_rounded,
                          size: 16),
                      label: Text(saved
                          ? (isKn ? 'ಸೇವ್ ಆಗಿದೆ' : 'Saved')
                          : (isKn ? 'ವಾಚ್‌ಲಿಸ್ಟ್' : 'Watchlist')),
                      style: _outlined(),
                    );
                  },
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: ValueListenableBuilder<List<FundamentalScanStock>>(
                  valueListenable: CompareBasket.instance.items,
                  builder: (_, __, ___) {
                    final inCompare = CompareBasket.instance.contains(stock.symbol);
                    return OutlinedButton.icon(
                      onPressed: () => CompareBasket.instance.toggle(ctx, stock, isKn: isKn),
                      icon: Icon(inCompare ? Icons.check_rounded : Icons.add_rounded, size: 16),
                      label: Text(inCompare
                          ? (isKn ? 'ಸೇರಿಸಲಾಗಿದೆ' : 'Added')
                          : (isKn ? 'ಹೋಲಿಸಿ' : 'Compare')),
                      style: _outlined(),
                    );
                  },
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          const Text(
            'Educational information from a fundamental scan, not a recommendation.',
            style: TextStyle(fontSize: 10.5, fontStyle: FontStyle.italic, color: _muted),
          ),
        ],
      ),
    ),
  );
}

ButtonStyle _outlined() => OutlinedButton.styleFrom(
      foregroundColor: _ink,
      side: const BorderSide(color: Color(0xFFCBD5E1)),
      padding: const EdgeInsets.symmetric(vertical: 12),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
    );

Widget _note(IconData icon, Color color, String title, String body) => Container(
      padding: const EdgeInsets.all(11),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.06),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 16, color: color),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title,
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: color)),
                const SizedBox(height: 2),
                Text(body,
                    style: const TextStyle(fontSize: 12, height: 1.4, color: Color(0xFF1E293B))),
              ],
            ),
          ),
        ],
      ),
    );

class _RangeBar extends StatelessWidget {
  const _RangeBar({required this.low, required this.high, required this.value, required this.isKn});
  final double low, high, value;
  final bool isKn;

  @override
  Widget build(BuildContext context) {
    final span = high - low;
    final t = span <= 0 ? 0.5 : ((value - low) / span).clamp(0.0, 1.0);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(isKn ? '52 ವಾರಗಳ ವ್ಯಾಪ್ತಿ' : '52-week range',
            style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: _muted)),
        const SizedBox(height: 6),
        LayoutBuilder(
          builder: (_, c) => Stack(
            clipBehavior: Clip.none,
            children: [
              Container(
                height: 6,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(3),
                  gradient: const LinearGradient(
                      colors: [Color(0xFFFCA5A5), Color(0xFFFDE68A), Color(0xFF86EFAC)]),
                ),
              ),
              Positioned(
                left: (c.maxWidth * t - 6).clamp(0.0, c.maxWidth - 12),
                top: -3,
                child: Container(
                  width: 12,
                  height: 12,
                  decoration: BoxDecoration(
                    color: _ink,
                    shape: BoxShape.circle,
                    border: Border.all(color: Colors.white, width: 2),
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 4),
        Row(
          children: [
            Text(fmtPrice(low), style: const TextStyle(fontSize: 10.5, color: _muted)),
            const Spacer(),
            Text(fmtPrice(high), style: const TextStyle(fontSize: 10.5, color: _muted)),
          ],
        ),
      ],
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────
// Technical scanner: same row facts and details sheet style
// ─────────────────────────────────────────────────────────────────────────
double? techNum(dynamic v) => v is num ? v.toDouble() : double.tryParse('${v ?? ''}');

Color trendColor(String trend) {
  final t = trend.toLowerCase();
  if (t.contains('bull')) return _up;
  if (t.contains('bear')) return _down;
  return _muted;
}

/// Short facts for a technical-scanner row.
List<String> technicalRowFacts(Map stock) {
  final rsi = techNum(stock['RSI_14']);
  final hi = techNum(stock['52_Week_High']);
  final px = techNum(stock['Last_Close']);
  final patterns = stock['Patterns'] is Map ? (stock['Patterns'] as Map).length : 0;
  return [
    if ((stock['Trend'] ?? '').toString().isNotEmpty) stock['Trend'].toString(),
    if (rsi != null) 'RSI ${rsi.toStringAsFixed(0)}',
    if (hi != null && px != null && hi > 0)
      (hi - px) / hi * 100 <= 0.5
          ? 'Near 52W high'
          : '${((hi - px) / hi * 100).toStringAsFixed(0)}% below 52W high',
    if (patterns > 0) '$patterns pattern${patterns == 1 ? '' : 's'}',
  ];
}

Future<void> showTechnicalStockSheet(BuildContext context, Map stock) {
  final isKn = AppConfigService.instance.languageNotifier.value == 'kn';
  final symbol = (stock['Symbol'] ?? '').toString();
  final name = (stock['name'] ?? '').toString();
  final trend = (stock['Trend'] ?? '').toString();
  final px = techNum(stock['Last_Close']);
  final chg = techNum(stock['percentage_change']);
  final lo = techNum(stock['52_Week_Low']);
  final hi = techNum(stock['52_Week_High']);
  final rsi = techNum(stock['RSI_14']);
  final macd = techNum(stock['MACD']);
  final vol = techNum(stock['Volume']);
  String n(dynamic v, [int dec = 2]) => techNum(v) == null ? '—' : techNum(v)!.toStringAsFixed(dec);
  String vols(double? v) => v == null
      ? '—'
      : v >= 1e7
          ? '${(v / 1e7).toStringAsFixed(2)} Cr'
          : v >= 1e5
              ? '${(v / 1e5).toStringAsFixed(2)} L'
              : v.toStringAsFixed(0);

  final metrics = <(String, String, String)>[
    ('RSI 14', n(rsi, 1),
        rsi == null ? '' : rsi > 70 ? 'Above 70: overbought zone' : rsi < 30 ? 'Below 30: oversold zone' : 'Between 30 and 70'),
    ('MACD', n(macd), macd == null ? '' : macd >= 0 ? 'Above zero: upward momentum' : 'Below zero: downward momentum'),
    ('EMA 20', n(stock['EMA_20']), '20-day exponential average'),
    ('SMA 20', n(stock['SMA_20']), '20-day simple average'),
    ('SMA 50', n(stock['SMA_50']), '50-day simple average'),
    ('Pivot', n(stock['Pivot']), 'Reference level for today'),
    ('R1', n(stock['R1']), 'First resistance level'),
    ('S1', n(stock['S1']), 'First support level'),
    ('BB upper', n(stock['BB_upper']), 'Upper Bollinger band'),
    ('Volume', vols(vol), 'Shares traded last session'),
  ];
  final patterns = stock['Patterns'] is Map
      ? Map<String, dynamic>.from(stock['Patterns'] as Map)
      : <String, dynamic>{};

  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.white,
    shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
    builder: (ctx) => DraggableScrollableSheet(
      initialChildSize: 0.72,
      minChildSize: 0.45,
      maxChildSize: 0.95,
      expand: false,
      builder: (_, controller) => ListView(
        controller: controller,
        padding: const EdgeInsets.fromLTRB(18, 10, 18, 24),
        children: [
          Center(
            child: Container(
              width: 40,
              height: 4,
              margin: const EdgeInsets.only(bottom: 12),
              decoration: BoxDecoration(
                  color: const Color(0xFFCBD5E1), borderRadius: BorderRadius.circular(4)),
            ),
          ),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(cleanSymbol(symbol),
                        style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w800, color: _ink)),
                    if (name.isNotEmpty)
                      Text(name, style: const TextStyle(fontSize: 12, color: _muted)),
                    if (trend.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: 4),
                        child: Text('Trend: $trend',
                            style: TextStyle(
                                fontSize: 11.5, fontWeight: FontWeight.w700, color: trendColor(trend))),
                      ),
                  ],
                ),
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(fmtPrice(px),
                      style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: _ink)),
                  if (chg != null)
                    Text('${chg >= 0 ? '+' : ''}${chg.toStringAsFixed(2)}%',
                        style: TextStyle(
                            fontSize: 12, fontWeight: FontWeight.w700, color: chg >= 0 ? _up : _down)),
                ],
              ),
            ],
          ),
          if (lo != null && hi != null && px != null) ...[
            const SizedBox(height: 14),
            _RangeBar(low: lo, high: hi, value: px, isKn: isKn),
          ],
          if (patterns.isNotEmpty) ...[
            const SizedBox(height: 16),
            Text(isKn ? 'ಕ್ಯಾಂಡಲ್‌ಸ್ಟಿಕ್ ಪ್ಯಾಟರ್ನ್‌ಗಳು' : 'Candlestick patterns',
                style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800, color: _ink)),
            const SizedBox(height: 8),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final e in patterns.entries)
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                    decoration: BoxDecoration(
                      color: trendColor('${e.value}').withValues(alpha: 0.08),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text('${e.key} · ${e.value}',
                        style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w700,
                            color: trendColor('${e.value}'))),
                  ),
              ],
            ),
          ],
          const SizedBox(height: 16),
          Text(isKn ? 'ಮುಖ್ಯ ಅಂಕಿಅಂಶಗಳು' : 'Key numbers',
              style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800, color: _ink)),
          const SizedBox(height: 8),
          GridView.count(
            crossAxisCount: 2,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            mainAxisSpacing: 8,
            crossAxisSpacing: 8,
            childAspectRatio: 2.5,
            children: [
              for (final m in metrics)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                  decoration: BoxDecoration(
                    color: const Color(0xFFF8FAFC),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: _line),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(m.$1,
                                style: const TextStyle(
                                    fontSize: 10.5, fontWeight: FontWeight.w700, color: _muted)),
                          ),
                          Text(m.$2,
                              style: const TextStyle(
                                  fontSize: 13, fontWeight: FontWeight.w800, color: _ink)),
                        ],
                      ),
                      Text(m.$3,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 9.5, color: Color(0xFF94A3B8))),
                    ],
                  ),
                ),
            ],
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                child: ElevatedButton.icon(
                  onPressed: symbol.isEmpty
                      ? null
                      : () {
                          Navigator.pop(ctx);
                          StockChartSheet.open(context,
                              symbol: symbol, exchange: 'NSE', lastPrice: px);
                        },
                  icon: const Icon(Icons.candlestick_chart_rounded, size: 16),
                  label: Text(isKn ? 'ಚಾರ್ಟ್' : 'Chart'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: _ink,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: ValueListenableBuilder<List<WatchlistItem>>(
                  valueListenable: AppConfigService.instance.watchlistNotifier,
                  builder: (_, __, ___) {
                    final saved = AppConfigService.instance.isWatchlisted(symbol);
                    return OutlinedButton.icon(
                      onPressed: () => AppConfigService.instance.toggleWatchlistSymbol(
                        symbol,
                        exchange: 'NSE',
                        companyName: name,
                        sector: '',
                        ltp: px,
                      ),
                      icon: Icon(saved ? Icons.bookmark_rounded : Icons.bookmark_border_rounded,
                          size: 16),
                      label: Text(saved
                          ? (isKn ? 'ಸೇವ್ ಆಗಿದೆ' : 'Saved')
                          : (isKn ? 'ವಾಚ್‌ಲಿಸ್ಟ್' : 'Watchlist')),
                      style: _outlined(),
                    );
                  },
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Text(
            'Technical readings as of ${stock['date'] ?? 'the last session'}. Educational information, not a recommendation.',
            style: const TextStyle(fontSize: 10.5, fontStyle: FontStyle.italic, color: _muted),
          ),
        ],
      ),
    ),
  );
}
