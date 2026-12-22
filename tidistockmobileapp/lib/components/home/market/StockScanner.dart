import 'package:flutter/material.dart';
import 'package:tidistockmobileapp/service/AppConfigService.dart';

import '../../../widgets/customScaffold.dart';
import 'scans/ScanUi.dart';

/// Technical screener, laid out like the fundamental screeners: a title with a
/// Filters button, quick trend chips, then one compact row per stock. Tapping
/// a row opens the details sheet (levels, indicators, patterns, chart).
class StockScanner extends StatefulWidget {
  const StockScanner({super.key, required this.preloadedStocks, this.embedded = false});

  final List<dynamic> preloadedStocks;

  /// True inside the Scans tab (HomeScreen provides the app bar).
  final bool embedded;

  @override
  State<StockScanner> createState() => _StockScannerState();
}

/// An indicator filter: a test on one stock.
class _Indicator {
  const _Indicator(this.id, this.label, this.group, this.test);
  final String id;
  final String label;
  final String group;
  final bool Function(Map s) test;
}

double _n(Map s, String k) => techNum(s[k]) ?? 0;

final List<_Indicator> _indicators = [
  _Indicator('rsiHigh', 'RSI above 70', 'rsi', (s) => _n(s, 'RSI_14') > 70),
  _Indicator('rsiLow', 'RSI below 30', 'rsi', (s) => _n(s, 'RSI_14') < 30),
  _Indicator('macdPos', 'MACD above zero', 'macd', (s) => _n(s, 'MACD') > 0),
  _Indicator('macdNeg', 'MACD below zero', 'macd', (s) => _n(s, 'MACD') < 0),
  _Indicator('smaUp', 'SMA 20 above SMA 50', 'sma', (s) => _n(s, 'SMA_20') > _n(s, 'SMA_50')),
  _Indicator('smaDown', 'SMA 20 below SMA 50', 'sma', (s) => _n(s, 'SMA_20') < _n(s, 'SMA_50')),
  _Indicator('emaUp', 'EMA 20 above EMA 50', 'ema', (s) => _n(s, 'EMA_20') > _n(s, 'EMA_50')),
  _Indicator('emaDown', 'EMA 20 below EMA 50', 'ema', (s) => _n(s, 'EMA_20') < _n(s, 'EMA_50')),
];

const _trends = ['All', 'Strong Bullish', 'Bullish', 'Neutral', 'Bearish', 'Strong Bearish'];

const _sorts = <String, String>{
  'change': 'Top gainers',
  'rsiHigh': 'Highest RSI',
  'rsiLow': 'Lowest RSI',
  'nearHigh': 'Near 52W high',
};

class _StockScannerState extends State<StockScanner> {
  String _trend = 'All';
  final Set<String> _indicatorIds = {};
  final Set<String> _patterns = {};
  String _sort = 'change';
  bool _showAll = false;
  static const int _previewRows = 20;

  List<Map> get _all => widget.preloadedStocks.whereType<Map>().toList();

  List<String> get _availablePatterns {
    final out = <String>{};
    for (final s in _all) {
      if (s['Patterns'] is Map) out.addAll((s['Patterns'] as Map).keys.map((k) => '$k'));
    }
    return out.toList()..sort();
  }

  List<Map> get _filtered {
    final ind = _indicators.where((i) => _indicatorIds.contains(i.id)).toList();
    final list = _all.where((s) {
      if (_trend != 'All' && s['Trend'] != _trend) return false;
      if (!ind.every((i) => i.test(s))) return false;
      if (_patterns.isNotEmpty) {
        final p = s['Patterns'] is Map
            ? (s['Patterns'] as Map).keys.map((k) => '$k').toList()
            : const <String>[];
        if (!_patterns.any(p.contains)) return false;
      }
      return true;
    }).toList();
    double fromHigh(Map s) {
      final hi = techNum(s['52_Week_High']), px = techNum(s['Last_Close']);
      return (hi == null || px == null || hi <= 0) ? 999 : (hi - px) / hi;
    }

    switch (_sort) {
      case 'rsiHigh':
        list.sort((a, b) => _n(b, 'RSI_14').compareTo(_n(a, 'RSI_14')));
      case 'rsiLow':
        list.sort((a, b) => _n(a, 'RSI_14').compareTo(_n(b, 'RSI_14')));
      case 'nearHigh':
        list.sort((a, b) => fromHigh(a).compareTo(fromHigh(b)));
      default:
        list.sort((a, b) => _n(b, 'percentage_change').compareTo(_n(a, 'percentage_change')));
    }
    return list;
  }

  int get _filterCount =>
      _indicatorIds.length + _patterns.length + (_trend == 'All' ? 0 : 1);

  void _reset() => setState(() {
        _trend = 'All';
        _indicatorIds.clear();
        _patterns.clear();
      });

  Future<void> _openFilters() async {
    final patterns = _availablePatterns;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheet) {
          void toggle(Set<String> set, String v, [String? group]) {
            setSheet(() {
              if (set.contains(v)) {
                set.remove(v);
              } else {
                // Opposite readings of one indicator can't both hold.
                if (group != null) {
                  set.removeWhere(
                      (id) => _indicators.any((i) => i.id == id && i.group == group));
                }
                set.add(v);
              }
            });
            setState(() {});
          }

          Widget chip(String label, bool on, VoidCallback onTap) => FilterChip(
                label: Text(label,
                    style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: on ? Colors.white : const Color(0xFF334155))),
                selected: on,
                showCheckmark: false,
                selectedColor: const Color(0xFF0F172A),
                backgroundColor: const Color(0xFFF1F5F9),
                side: BorderSide.none,
                onSelected: (_) => onTap(),
              );

          Widget heading(String t) => Padding(
                padding: const EdgeInsets.only(top: 14, bottom: 8),
                child: Text(t,
                    style: const TextStyle(
                        fontSize: 13.5, fontWeight: FontWeight.w800, color: Color(0xFF0F172A))),
              );

          return DraggableScrollableSheet(
            initialChildSize: 0.7,
            minChildSize: 0.4,
            maxChildSize: 0.92,
            expand: false,
            builder: (_, controller) => Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 14, 8, 4),
                  child: Row(
                    children: [
                      const Expanded(
                        child: Text('Filters',
                            style: TextStyle(
                                fontSize: 17,
                                fontWeight: FontWeight.w800,
                                color: Color(0xFF0F172A))),
                      ),
                      TextButton(
                        onPressed: () {
                          setSheet(() {
                            _trend = 'All';
                            _indicatorIds.clear();
                            _patterns.clear();
                          });
                          setState(() {});
                        },
                        child: const Text('Reset'),
                      ),
                    ],
                  ),
                ),
                const Divider(height: 1),
                Expanded(
                  child: ListView(
                    controller: controller,
                    padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
                    children: [
                      // Same three filters as before: trend, indicators, patterns.
                      heading('Trend'),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          for (final t in _trends)
                            chip(t, _trend == t, () {
                              setSheet(() => _trend = t);
                              setState(() => _showAll = false);
                            }),
                        ],
                      ),
                      heading('Indicators'),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          for (final i in _indicators)
                            chip(i.label, _indicatorIds.contains(i.id),
                                () => toggle(_indicatorIds, i.id, i.group)),
                        ],
                      ),
                      if (patterns.isNotEmpty) ...[
                        heading('Candlestick patterns'),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            for (final p in patterns)
                              chip(p, _patterns.contains(p), () => toggle(_patterns, p)),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
                SafeArea(
                  top: false,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
                    child: SizedBox(
                      width: double.infinity,
                      child: ElevatedButton(
                        onPressed: () => Navigator.pop(ctx),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFF0F172A),
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(vertical: 14),
                          shape:
                              RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                        ),
                        child: Text('Show ${_filtered.length} stocks',
                            style: const TextStyle(fontWeight: FontWeight.w800)),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _pill(String label, VoidCallback onRemove) => Container(
        margin: const EdgeInsets.only(right: 6),
        padding: const EdgeInsets.fromLTRB(10, 5, 6, 5),
        decoration: BoxDecoration(
          color: const Color(0xFFEEF2FF),
          borderRadius: BorderRadius.circular(14),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(label,
                style: const TextStyle(
                    fontSize: 11.5, fontWeight: FontWeight.w700, color: Color(0xFF4338CA))),
            const SizedBox(width: 3),
            GestureDetector(
              onTap: onRemove,
              child: const Icon(Icons.close_rounded, size: 14, color: Color(0xFF4338CA)),
            ),
          ],
        ),
      );

  Widget _chipRow(Map<String, String> options, String selected, Color bg,
          ValueChanged<String> onSelect) =>
      SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: [
            for (final e in options.entries)
              Padding(
                padding: const EdgeInsets.only(right: 6),
                child: ChoiceChip(
                  visualDensity: VisualDensity.compact,
                  showCheckmark: false,
                  label: Text(
                    e.value,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: selected == e.key ? Colors.white : const Color(0xFF334155),
                    ),
                  ),
                  selected: selected == e.key,
                  selectedColor: const Color(0xFF0F172A),
                  backgroundColor: bg,
                  side: const BorderSide(color: Color(0xFFE2E8F0)),
                  onSelected: (_) => onSelect(e.key),
                ),
              ),
          ],
        ),
      );

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<String>(
      valueListenable: AppConfigService.instance.languageNotifier,
      builder: (context, lang, _) {
        final isKn = lang == 'kn';
        final stocks = _filtered;
        final shown = _showAll ? stocks : stocks.take(_previewRows).toList();
        final dates =
            _all.map((s) => '${s['date'] ?? ''}').where((d) => d.isNotEmpty).toList()..sort();
        final asOf = dates.isEmpty ? '' : dates.last;

        final content = ListView(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    isKn ? 'ಟೆಕ್ನಿಕಲ್ ಸ್ಕ್ರೀನರ್' : 'Technical Screener',
                    style: const TextStyle(
                        fontSize: 18, fontWeight: FontWeight.w800, color: Color(0xFF0F172A)),
                  ),
                ),
                InkWell(
                  onTap: _openFilters,
                  borderRadius: BorderRadius.circular(14),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 10),
                    decoration: BoxDecoration(
                      color: _filterCount > 0 ? const Color(0xFF0F172A) : Colors.white,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                          color: _filterCount > 0
                              ? const Color(0xFF0F172A)
                              : const Color(0xFFCBD5E1)),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.tune_rounded,
                            size: 18,
                            color: _filterCount > 0 ? Colors.white : const Color(0xFF0F172A)),
                        const SizedBox(width: 5),
                        Text(isKn ? 'ಫಿಲ್ಟರ್' : 'Filters',
                            style: TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w700,
                                color:
                                    _filterCount > 0 ? Colors.white : const Color(0xFF0F172A))),
                        if (_filterCount > 0) ...[
                          const SizedBox(width: 5),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1.5),
                            decoration: BoxDecoration(
                              color: const Color(0xFF10B981),
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Text('$_filterCount',
                                style: const TextStyle(
                                    fontSize: 10.5,
                                    fontWeight: FontWeight.w800,
                                    color: Colors.white)),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),

            // Trend: the main split, kept as quick chips.
            _chipRow(
              {for (final t in _trends) t: t == 'All' ? 'All (${_all.length})' : t},
              _trend,
              Colors.white,
              (t) => setState(() {
                _trend = t;
                _showAll = false;
              }),
            ),

            if (_filterCount > 0) ...[
              const SizedBox(height: 8),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    for (final i in _indicators.where((i) => _indicatorIds.contains(i.id)))
                      _pill(i.label, () => setState(() => _indicatorIds.remove(i.id))),
                    for (final p in _patterns.toList())
                      _pill(p, () => setState(() => _patterns.remove(p))),
                    TextButton(onPressed: _reset, child: const Text('Clear all')),
                  ],
                ),
              ),
            ],

            const SizedBox(height: 10),
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: const Color(0xFFEEF2FF),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    isKn ? '${stocks.length} ಷೇರುಗಳು' : '${stocks.length} stocks',
                    style: const TextStyle(
                        fontSize: 11.5, fontWeight: FontWeight.w800, color: Color(0xFF4338CA)),
                  ),
                ),
                if (asOf.isNotEmpty) ...[
                  const SizedBox(width: 8),
                  Text(isKn ? 'ಡೇಟಾ: $asOf' : 'Data as of $asOf',
                      style: const TextStyle(fontSize: 11, color: Color(0xFF94A3B8))),
                ],
              ],
            ),
            const SizedBox(height: 6),
            _chipRow(_sorts, _sort, const Color(0xFFF1F5F9), (k) => setState(() => _sort = k)),
            const SizedBox(height: 4),

            if (stocks.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 24),
                child: Text(
                  _all.isEmpty
                      ? 'Screener results will appear after the next end-of-day update.'
                      : 'No stocks match these filters.',
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontSize: 12.5, color: Color(0xFF64748B)),
                ),
              )
            else ...[
              for (final s in shown)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: ScanStockRow(
                    symbol: '${s['Symbol'] ?? '—'}',
                    subtitle: '${s['name'] ?? ''}',
                    price: techNum(s['Last_Close']),
                    changePct: techNum(s['percentage_change']),
                    facts: technicalRowFacts(s),
                    onTap: () => showTechnicalStockSheet(context, s),
                  ),
                ),
              if (stocks.length > _previewRows && !_showAll)
                Center(
                  child: TextButton(
                    onPressed: () => setState(() => _showAll = true),
                    child: Text('Show all ${stocks.length} stocks'),
                  ),
                ),
            ],
            const SizedBox(height: 12),
            const Text(
              'Technical readings from end-of-day prices. Educational information, not a recommendation.',
              style: TextStyle(fontSize: 10.5, fontStyle: FontStyle.italic, color: Color(0xFF64748B)),
            ),
          ],
        );

        if (widget.embedded) return content;
        return CustomScaffold(
          allowBackNavigation: true,
          displayActions: false,
          imageUrl: null,
          menu: null,
          child: content,
        );
      },
    );
  }
}
