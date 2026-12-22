import 'dart:convert';
import 'dart:math' as math;

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../service/StockChartService.dart';

/// Full-height modal bottom sheet rendering an interactive Candlestick +
/// SMA(50/200) + Volume + RSI(14) + `R` Filing Markers chart alongside native
/// XBRL Key Fundamental tiles, Quarterly Revenue/PAT `fl_chart`, and Last 8
/// Quarters table.
class StockChartSheet extends StatefulWidget {
  final List<StockChartTarget> stocks;
  final int initialIndex;
  final String? title;

  const StockChartSheet({
    super.key,
    required this.stocks,
    this.initialIndex = 0,
    this.title,
  });

  /// Opens the interactive Stock Chart & Fundamentals modal sheet.
  ///
  /// Pass either a single [symbol] (with optional [exchange] and [lastPrice])
  /// or a multi-stock [stocks] list (e.g. from a Model Portfolio) to show
  /// horizontal pill tabs across all chartable holdings.
  static Future<void> open(
    BuildContext context, {
    String? symbol,
    String exchange = 'NSE',
    double? lastPrice,
    List<StockChartTarget>? stocks,
    String? initialSymbol,
    String? title,
  }) async {
    final rawCandidates = <StockChartTarget>[
      if (stocks != null) ...stocks,
      if (symbol != null && symbol.trim().isNotEmpty)
        StockChartTarget(
          symbol: symbol,
          exchange: exchange,
          lastPrice: lastPrice,
        ),
    ];

    final targets = chartableStocks(rawCandidates);
    if (targets.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Stock chart is available for NSE/BSE equity stocks.'),
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }

    int startIdx = 0;
    final desired = normalizeChartSymbol(initialSymbol ?? symbol ?? '');
    if (desired.isNotEmpty) {
      final found = targets.indexWhere((t) => t.symbol == desired);
      if (found >= 0) startIdx = found;
    }

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (_) => StockChartSheet(
        stocks: targets,
        initialIndex: startIdx,
        title: title,
      ),
    );
  }

  @override
  State<StockChartSheet> createState() => _StockChartSheetState();
}

class _StockChartSheetState extends State<StockChartSheet> {
  static const List<Map<String, String>> _intervals = [
    {'id': '15minute', 'label': '15 min'},
    {'id': 'day', 'label': 'Daily'},
    {'id': 'week', 'label': 'Weekly'},
  ];

  late int _activeIndex;
  String _interval = 'day';

  bool _loadingCandles = true;
  bool _loadingFundamentals = true;
  StockCandlesResult? _candlesResult;
  StockFundamentalsResult? _fundamentalsResult;

  WebViewController? _webViewController;
  bool _webViewReady = false;
  bool _useNativeFallback = false;

  int _requestToken = 0;

  StockChartTarget get _activeTarget => widget.stocks[_activeIndex];

  @override
  void initState() {
    super.initState();
    _activeIndex = widget.initialIndex.clamp(0, widget.stocks.length - 1);
    _initWebView();
    _loadStockData(loadFundamentals: true);
  }

  void _initWebView() {
    try {
      final controller = WebViewController()
        ..setJavaScriptMode(JavaScriptMode.unrestricted)
        ..setBackgroundColor(Colors.white);
      _webViewController = controller;
      _webViewReady = true;
    } catch (e) {
      debugPrint('[StockChartSheet] WebView unavailable, using fl_chart fallback: $e');
      _webViewController = null;
      _webViewReady = false;
      _useNativeFallback = true;
    }
  }

  Future<void> _loadStockData({
    required bool loadFundamentals,
    bool forceRefresh = false,
  }) async {
    final token = ++_requestToken;
    final target = _activeTarget;
    final interval = _interval;

    setState(() {
      _loadingCandles = true;
      if (loadFundamentals) _loadingFundamentals = true;
    });

    final candlesFuture = StockChartService.instance.fetchCandles(
      target.symbol,
      exchange: target.exchange,
      interval: interval,
      forceRefresh: forceRefresh,
    );

    final fundamentalsFuture = loadFundamentals
        ? StockChartService.instance.fetchFundamentals(
            target.symbol,
            forceRefresh: forceRefresh,
          )
        : Future.value(_fundamentalsResult);

    final results = await Future.wait<dynamic>([
      candlesFuture,
      fundamentalsFuture,
    ]);

    if (!mounted || token != _requestToken) return;

    final candlesRes = results[0] as StockCandlesResult;
    final fundRes = results[1] as StockFundamentalsResult?;

    setState(() {
      _candlesResult = candlesRes;
      if (loadFundamentals) _fundamentalsResult = fundRes;
      _loadingCandles = false;
      _loadingFundamentals = false;
    });

    _renderChartHtml();
  }

  void _selectStock(int idx) {
    if (idx == _activeIndex) return;
    setState(() {
      _activeIndex = idx;
      _candlesResult = null;
      _fundamentalsResult = null;
    });
    _loadStockData(loadFundamentals: true);
  }

  void _selectInterval(String interval) {
    if (interval == _interval) return;
    setState(() {
      _interval = interval;
    });
    _loadStockData(loadFundamentals: false);
  }

  void _renderChartHtml() {
    if (_useNativeFallback || !_webViewReady || _webViewController == null) {
      return;
    }
    final candles = _candlesResult?.candles ?? const <StockCandle>[];
    if (candles.isEmpty) return;

    final quarters = _fundamentalsResult?.quarters ?? const <XbrlQuarter>[];
    final sma50 = computeSma(candles, 50);
    final sma200 = computeSma(candles, 200);
    final rsi14 = computeRsi(candles, 14);
    final markers = _interval == '15minute'
        ? const <FilingMarker>[]
        : filingMarkers(candles, quarters);

    final payload = jsonEncode({
      'symbol': _activeTarget.symbol,
      'interval': _interval,
      'candles': candles.map((c) => c.toJson()).toList(),
      'sma50': sma50.map((p) => [p.index, _round2(p.value)]).toList(),
      'sma200': sma200.map((p) => [p.index, _round2(p.value)]).toList(),
      'rsi14': rsi14.map((p) => [p.index, _round2(p.value)]).toList(),
      'markers': markers.map((m) => m.toJson()).toList(),
    });

    try {
      _webViewController!.loadHtmlString(_buildSelfContainedChartHtml(payload));
    } catch (e) {
      debugPrint('[StockChartSheet] loadHtmlString failed, switching to fallback: $e');
      if (mounted) setState(() => _useNativeFallback = true);
    }
  }

  double? get _effectiveLastPrice {
    final candles = _candlesResult?.candles;
    if (candles != null && candles.isNotEmpty) {
      return candles.last.close;
    }
    return _activeTarget.lastPrice;
  }

  double? get _sessionChangePct {
    final candles = _candlesResult?.candles;
    if (candles == null || candles.length < 2) return null;
    final prev = candles[candles.length - 2].close;
    if (prev == 0) return null;
    return ((candles.last.close - prev) / prev) * 100.0;
  }

  @override
  Widget build(BuildContext context) {
    final sheetHeight = MediaQuery.of(context).size.height * 0.92;
    final quarters = _fundamentalsResult?.quarters ?? const <XbrlQuarter>[];
    final quarterRows = buildQuarterRows(quarters);
    final keyStats = buildKeyStats(
      quarters: quarters,
      lastPrice: _effectiveLastPrice,
      ttmEpsOverride: _fundamentalsResult?.ttmEps,
    );

    return Container(
      height: sheetHeight,
      decoration: const BoxDecoration(
        color: Color(0xFFF8FAFC),
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      child: Column(
        children: [
          _buildHeader(context),
          if (widget.stocks.length > 1) _buildMultiStockTabs(),
          const Divider(height: 1, color: Color(0xFFE2E8F0)),
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(14, 12, 14, 24),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _buildPriceChartCard(),
                  const SizedBox(height: 14),
                  _buildKeyFundamentalsSection(keyStats),
                  const SizedBox(height: 14),
                  _buildQuarterlyChartCard(quarterRows),
                  const SizedBox(height: 14),
                  _buildQuarterlyTableCard(quarterRows),
                  const SizedBox(height: 18),
                  const Center(
                    child: Padding(
                      padding: EdgeInsets.symmetric(horizontal: 12),
                      child: Text(
                        'For information only, not a recommendation.',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 11.5,
                          color: Color(0xFF64748B),
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Header & Multi-Stock Tabs
  // ---------------------------------------------------------------------------

  Widget _buildHeader(BuildContext context) {
    final target = _activeTarget;
    final price = _effectiveLastPrice;
    final changePct = _sessionChangePct;
    final isUp = (changePct ?? 0) >= 0;

    return Container(
      decoration: const BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      padding: const EdgeInsets.fromLTRB(16, 10, 10, 12),
      child: Column(
        children: [
          Container(
            width: 38,
            height: 4,
            margin: const EdgeInsets.only(bottom: 10),
            decoration: BoxDecoration(
              color: const Color(0xFFCBD5E1),
              borderRadius: BorderRadius.circular(2),
            ),
          ),
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            target.symbol,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 20,
                              fontWeight: FontWeight.w800,
                              color: Color(0xFF0F172A),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 7,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: const Color(0xFFEFF6FF),
                            borderRadius: BorderRadius.circular(6),
                            border: Border.all(color: const Color(0xFFBFDBFE)),
                          ),
                          child: Text(
                            target.exchange,
                            style: const TextStyle(
                              fontSize: 10.5,
                              fontWeight: FontWeight.w700,
                              color: Color(0xFF1D4ED8),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 3),
                    Row(
                      children: [
                        if (price != null) ...[
                          Text(
                            '₹${_fmtNumber(price, decimals: 2)}',
                            style: const TextStyle(
                              fontSize: 15.5,
                              fontWeight: FontWeight.w700,
                              color: Color(0xFF0F172A),
                            ),
                          ),
                          const SizedBox(width: 8),
                        ],
                        if (changePct != null)
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: isUp
                                  ? const Color(0xFFDCFCE7)
                                  : const Color(0xFFFEE2E2),
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Text(
                              '${isUp ? '+' : ''}${changePct.toStringAsFixed(2)}%',
                              style: TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w700,
                                color: isUp
                                    ? const Color(0xFF15803D)
                                    : const Color(0xFFDC2626),
                              ),
                            ),
                          ),
                        if (widget.title != null &&
                            widget.title!.trim().isNotEmpty) ...[
                          if (price != null || changePct != null)
                            const SizedBox(width: 8),
                          Flexible(
                            child: Text(
                              widget.title!,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 11.5,
                                color: Color(0xFF64748B),
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ],
                ),
              ),
              IconButton(
                tooltip: 'Refresh',
                onPressed: () =>
                    _loadStockData(loadFundamentals: true, forceRefresh: true),
                icon: const Icon(
                  Icons.refresh_rounded,
                  color: Color(0xFF475569),
                  size: 21,
                ),
              ),
              IconButton(
                tooltip: 'Close',
                onPressed: () => Navigator.of(context).pop(),
                icon: const Icon(
                  Icons.close_rounded,
                  color: Color(0xFF0F172A),
                  size: 23,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildMultiStockTabs() {
    return Container(
      color: Colors.white,
      height: 46,
      padding: const EdgeInsets.only(bottom: 8),
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 14),
        itemCount: widget.stocks.length,
        separatorBuilder: (_, __) => const SizedBox(width: 8),
        itemBuilder: (context, index) {
          final item = widget.stocks[index];
          final active = index == _activeIndex;
          return GestureDetector(
            onTap: () => _selectStock(index),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 160),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              decoration: BoxDecoration(
                color: active ? const Color(0xFF0F172A) : const Color(0xFFF1F5F9),
                borderRadius: BorderRadius.circular(18),
                border: Border.all(
                  color: active
                      ? const Color(0xFF0F172A)
                      : const Color(0xFFCBD5E1),
                ),
              ),
              child: Center(
                child: Text(
                  item.symbol,
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                    color: active ? Colors.white : const Color(0xFF334155),
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Interactive Price Chart Card (WebView Canvas + fl_chart Fallback)
  // ---------------------------------------------------------------------------

  Widget _buildPriceChartCard() {
    final candles = _candlesResult?.candles ?? const <StockCandle>[];

    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFFE2E8F0)),
      ),
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Interval chips + fallback toggle
          Row(
            children: [
              const Text(
                'Price Chart',
                style: TextStyle(
                  fontSize: 14.5,
                  fontWeight: FontWeight.w800,
                  color: Color(0xFF0F172A),
                ),
              ),
              const Spacer(),
              ..._intervals.map((iv) {
                final selected = _interval == iv['id'];
                return Padding(
                  padding: const EdgeInsets.only(left: 6),
                  child: GestureDetector(
                    onTap: () => _selectInterval(iv['id']!),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 5,
                      ),
                      decoration: BoxDecoration(
                        color: selected
                            ? const Color(0xFF2563EB)
                            : const Color(0xFFF1F5F9),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(
                        iv['label']!,
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
                          color: selected
                              ? Colors.white
                              : const Color(0xFF475569),
                        ),
                      ),
                    ),
                  ),
                );
              }),
            ],
          ),
          const SizedBox(height: 8),
          // Legend row
          Wrap(
            spacing: 10,
            runSpacing: 4,
            children: [
              _legendDot(const Color(0xFFF59E0B), 'SMA 50'),
              _legendDot(const Color(0xFF7C3AED), 'SMA 200'),
              _legendBadge(const Color(0xFF2563EB), 'R', 'Result filed'),
              _legendDot(const Color(0xFF2563EB), 'RSI(14)'),
            ],
          ),
          const SizedBox(height: 8),
          SizedBox(
            height: 365,
            child: _loadingCandles
                ? const Center(child: CircularProgressIndicator(strokeWidth: 2.2))
                : candles.isEmpty
                    ? _buildEmptyChartState(_candlesResult?.reason)
                    : (_useNativeFallback || _webViewController == null)
                        ? _buildNativePriceFallback(candles)
                        : ClipRRect(
                            borderRadius: BorderRadius.circular(10),
                            child: WebViewWidget(
                              controller: _webViewController!,
                              gestureRecognizers: <Factory<OneSequenceGestureRecognizer>>{
                                Factory<HorizontalDragGestureRecognizer>(
                                  () => HorizontalDragGestureRecognizer(),
                                ),
                                Factory<ScaleGestureRecognizer>(
                                  () => ScaleGestureRecognizer(),
                                ),
                                Factory<TapGestureRecognizer>(
                                  () => TapGestureRecognizer(),
                                ),
                                Factory<LongPressGestureRecognizer>(
                                  () => LongPressGestureRecognizer(),
                                ),
                              },
                            ),
                          ),
          ),
        ],
      ),
    );
  }

  Widget _legendDot(Color color, String text) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 10,
          height: 3,
          decoration: BoxDecoration(
            color: color,
            borderRadius: BorderRadius.circular(2),
          ),
        ),
        const SizedBox(width: 4),
        Text(
          text,
          style: const TextStyle(fontSize: 11, color: Color(0xFF64748B)),
        ),
      ],
    );
  }

  Widget _legendBadge(Color color, String badge, String text) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 14,
          height: 14,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
          alignment: Alignment.center,
          child: Text(
            badge,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 9,
              fontWeight: FontWeight.w800,
            ),
          ),
        ),
        const SizedBox(width: 4),
        Text(
          text,
          style: const TextStyle(fontSize: 11, color: Color(0xFF64748B)),
        ),
      ],
    );
  }

  Widget _buildEmptyChartState(String? reason) {
    final msg = _humanizeReason(reason, isCandles: true);
    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        color: const Color(0xFFF8FAFC),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFE2E8F0)),
      ),
      padding: const EdgeInsets.all(20),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          const Icon(
            Icons.candlestick_chart_outlined,
            size: 38,
            color: Color(0xFF94A3B8),
          ),
          const SizedBox(height: 10),
          Text(
            msg,
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontSize: 13,
              color: Color(0xFF475569),
              height: 1.4,
            ),
          ),
          const SizedBox(height: 12),
          OutlinedButton.icon(
            onPressed: () =>
                _loadStockData(loadFundamentals: false, forceRefresh: true),
            icon: const Icon(Icons.refresh_rounded, size: 16),
            label: const Text('Retry'),
            style: OutlinedButton.styleFrom(
              foregroundColor: const Color(0xFF0F172A),
              side: const BorderSide(color: Color(0xFFCBD5E1)),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// Resilient native `fl_chart` fallback if WebView cannot initialize.
  Widget _buildNativePriceFallback(List<StockCandle> candles) {
    final visible = candles.length > 180
        ? candles.sublist(candles.length - 180)
        : candles;
    final spots = <FlSpot>[];
    double minY = double.infinity;
    double maxY = double.negativeInfinity;
    for (int i = 0; i < visible.length; i++) {
      final c = visible[i].close;
      spots.add(FlSpot(i.toDouble(), c));
      if (c < minY) minY = c;
      if (c > maxY) maxY = c;
    }
    final sma50 = computeSma(visible, 50)
        .map((p) => FlSpot(p.index.toDouble(), p.value))
        .toList();
    final rsi14 = computeRsi(candles, 14);
    final latestRsi = rsi14.isNotEmpty ? rsi14.last.value : null;
    final pad = (maxY - minY) * 0.08;

    return Column(
      children: [
        if (latestRsi != null)
          Align(
            alignment: Alignment.centerRight,
            child: Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Text(
                'RSI(14): ${latestRsi.toStringAsFixed(1)}',
                style: const TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w700,
                  color: Color(0xFF2563EB),
                ),
              ),
            ),
          ),
        Expanded(
          child: LineChart(
            LineChartData(
              minY: minY - (pad == 0 ? 1 : pad),
              maxY: maxY + (pad == 0 ? 1 : pad),
              gridData: FlGridData(
                show: true,
                drawVerticalLine: false,
                getDrawingHorizontalLine: (_) => const FlLine(
                  color: Color(0xFFF1F5F9),
                  strokeWidth: 1,
                ),
              ),
              borderData: FlBorderData(show: false),
              titlesData: FlTitlesData(
                topTitles: const AxisTitles(
                  sideTitles: SideTitles(showTitles: false),
                ),
                leftTitles: const AxisTitles(
                  sideTitles: SideTitles(showTitles: false),
                ),
                bottomTitles: const AxisTitles(
                  sideTitles: SideTitles(showTitles: false),
                ),
                rightTitles: AxisTitles(
                  sideTitles: SideTitles(
                    showTitles: true,
                    reservedSize: 52,
                    getTitlesWidget: (v, _) => Text(
                      v.toStringAsFixed(0),
                      style: const TextStyle(
                        fontSize: 10,
                        color: Color(0xFF64748B),
                      ),
                    ),
                  ),
                ),
              ),
              lineBarsData: [
                LineChartBarData(
                  spots: spots,
                  isCurved: false,
                  color: const Color(0xFF0F172A),
                  barWidth: 2,
                  dotData: const FlDotData(show: false),
                  belowBarData: BarAreaData(
                    show: true,
                    color: const Color(0xFF2563EB).withValues(alpha: 0.08),
                  ),
                ),
                if (sma50.isNotEmpty)
                  LineChartBarData(
                    spots: sma50,
                    isCurved: false,
                    color: const Color(0xFFF59E0B),
                    barWidth: 1.6,
                    dotData: const FlDotData(show: false),
                  ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  // ---------------------------------------------------------------------------
  // Key Fundamental Tiles (Native Flutter Cards)
  // ---------------------------------------------------------------------------

  Widget _buildKeyFundamentalsSection(StockKeyStats stats) {
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFFE2E8F0)),
      ),
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Text(
                'Key Fundamentals',
                style: TextStyle(
                  fontSize: 14.5,
                  fontWeight: FontWeight.w800,
                  color: Color(0xFF0F172A),
                ),
              ),
              const Spacer(),
              if (stats.consolidated != null)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: const Color(0xFFF1F5F9),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    stats.consolidated! ? 'Consolidated' : 'Standalone',
                    style: const TextStyle(
                      fontSize: 10.5,
                      fontWeight: FontWeight.w700,
                      color: Color(0xFF334155),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 10),
          if (_loadingFundamentals)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 24),
              child: Center(child: CircularProgressIndicator(strokeWidth: 2)),
            )
          else if (stats.isEmpty)
            Text(
              _humanizeReason(_fundamentalsResult?.reason, isCandles: false),
              style: const TextStyle(
                fontSize: 12.5,
                color: Color(0xFF64748B),
              ),
            )
          else
            LayoutBuilder(
              builder: (context, constraints) {
                final tileWidth = (constraints.maxWidth - 10) / 2;
                return Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  children: [
                    _statTile(
                      width: tileWidth,
                      label: 'P/E (TTM)',
                      value: stats.peTtm != null
                          ? '${_fmtNumber(stats.peTtm!, decimals: 1)}×'
                          : '—',
                      subtitle: stats.peTtm != null
                          ? 'Price ÷ TTM EPS'
                          : 'Requires positive EPS',
                    ),
                    _statTile(
                      width: tileWidth,
                      label: 'EPS (TTM)',
                      value: stats.epsTtm != null
                          ? '₹${_fmtNumber(stats.epsTtm!, decimals: 2)}'
                          : '—',
                      subtitle: 'Sum of last 4 quarters',
                    ),
                    _statTile(
                      width: tileWidth,
                      label: 'Revenue',
                      value: stats.latestRevenueCr != null
                          ? '₹${_fmtNumber(stats.latestRevenueCr!, decimals: 0)} cr'
                          : '—',
                      subtitle:
                          '${stats.latestQuarterLabel ?? ''} · YoY ${_fmtPct(stats.revenueYoyPct)}',
                      subtitleColor: _yoyColor(stats.revenueYoyPct),
                    ),
                    _statTile(
                      width: tileWidth,
                      label: 'Net Profit (PAT)',
                      value: stats.latestPatCr != null
                          ? '₹${_fmtNumber(stats.latestPatCr!, decimals: 0)} cr'
                          : '—',
                      subtitle:
                          '${stats.latestQuarterLabel ?? ''} · YoY ${_fmtPct(stats.patYoyPct)}',
                      subtitleColor: _yoyColor(stats.patYoyPct),
                    ),
                    _statTile(
                      width: tileWidth,
                      label: 'Net Margin',
                      value: stats.netMarginPct != null
                          ? '${stats.netMarginPct!.toStringAsFixed(1)}%'
                          : '—',
                      subtitle: stats.latestQuarterLabel ?? 'Latest quarter',
                    ),
                    _statTile(
                      width: tileWidth,
                      label: 'Results Filed',
                      value: stats.filingDate ?? '—',
                      subtitle: stats.consolidated == null
                          ? 'Exchange filing'
                          : (stats.consolidated!
                              ? 'Consolidated'
                              : 'Standalone'),
                    ),
                  ],
                );
              },
            ),
        ],
      ),
    );
  }

  Widget _statTile({
    required double width,
    required String label,
    required String value,
    required String subtitle,
    Color? subtitleColor,
  }) {
    return Container(
      width: width,
      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 10),
      decoration: BoxDecoration(
        color: const Color(0xFFF8FAFC),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFE2E8F0)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: const TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w600,
              color: Color(0xFF64748B),
            ),
          ),
          const SizedBox(height: 4),
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w800,
              color: Color(0xFF0F172A),
            ),
          ),
          const SizedBox(height: 3),
          Text(
            subtitle,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 10.5,
              fontWeight: FontWeight.w600,
              color: subtitleColor ?? const Color(0xFF64748B),
            ),
          ),
        ],
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Quarterly Results Chart (Native fl_chart: Revenue Bars + PAT Trend)
  // ---------------------------------------------------------------------------

  Widget _buildQuarterlyChartCard(List<QuarterDisplayRow> rows) {
    if (_loadingFundamentals || rows.isEmpty) {
      return const SizedBox.shrink();
    }

    final display = rows.length > 12 ? rows.sublist(rows.length - 12) : rows;
    final revVals = display.map((r) => r.revenueCr ?? 0.0).toList();
    final patVals = display.map((r) => r.patCr ?? 0.0).toList();

    final maxRev = revVals.fold<double>(0.0, math.max);
    final revCeiling = maxRev > 0 ? maxRev * 1.18 : 100.0;

    final minPat = patVals.fold<double>(0.0, math.min);
    final maxPat = patVals.fold<double>(0.0, math.max);
    final patSpan = (maxPat - minPat).abs();
    final patMinY = minPat < 0 ? minPat - (patSpan * 0.15 + 1) : 0.0;
    final patMaxY = maxPat > 0 ? maxPat * 1.2 : (patMinY + 100.0);

    final patSpots = <FlSpot>[];
    for (int i = 0; i < display.length; i++) {
      if (display[i].patCr != null) {
        patSpots.add(FlSpot(i.toDouble(), display[i].patCr!));
      }
    }

    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFFE2E8F0)),
      ),
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Text(
                'Quarterly Results',
                style: TextStyle(
                  fontSize: 14.5,
                  fontWeight: FontWeight.w800,
                  color: Color(0xFF0F172A),
                ),
              ),
              const Spacer(),
              _legendDot(const Color(0xFF93C5FD), 'Rev (₹ cr)'),
              const SizedBox(width: 10),
              _legendDot(const Color(0xFF2563EB), 'PAT (₹ cr)'),
            ],
          ),
          const SizedBox(height: 12),
          SizedBox(
            height: 215,
            child: Stack(
              children: [
                // Layer 1: Revenue bars (right axis) + interactive tooltip for both Rev & PAT
                BarChart(
                  BarChartData(
                    minY: 0,
                    maxY: revCeiling,
                    alignment: BarChartAlignment.spaceAround,
                    gridData: FlGridData(
                      show: true,
                      drawVerticalLine: false,
                      getDrawingHorizontalLine: (_) => const FlLine(
                        color: Color(0xFFF1F5F9),
                        strokeWidth: 1,
                      ),
                    ),
                    borderData: FlBorderData(show: false),
                    barTouchData: BarTouchData(
                      enabled: true,
                      touchTooltipData: BarTouchTooltipData(
                        getTooltipColor: (_) => const Color(0xFF0F172A),
                        getTooltipItem: (group, groupIndex, rod, rodIndex) {
                          final r = display[groupIndex];
                          final revStr = r.revenueCr != null
                              ? '₹${_fmtNumber(r.revenueCr!, decimals: 0)} cr'
                              : '—';
                          final patStr = r.patCr != null
                              ? '₹${_fmtNumber(r.patCr!, decimals: 0)} cr'
                              : '—';
                          return BarTooltipItem(
                            '${r.label}\nRev: $revStr\nPAT: $patStr',
                            const TextStyle(
                              color: Colors.white,
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                            ),
                          );
                        },
                      ),
                    ),
                    titlesData: FlTitlesData(
                      topTitles: const AxisTitles(
                        sideTitles: SideTitles(showTitles: false),
                      ),
                      leftTitles: const AxisTitles(
                        sideTitles: SideTitles(
                          showTitles: true,
                          reservedSize: 42,
                          getTitlesWidget: _emptyAxisWidget,
                        ),
                      ),
                      rightTitles: AxisTitles(
                        sideTitles: SideTitles(
                          showTitles: true,
                          reservedSize: 46,
                          getTitlesWidget: (v, meta) {
                            if (v == meta.max) return const SizedBox.shrink();
                            return Padding(
                              padding: const EdgeInsets.only(left: 4),
                              child: Text(
                                _compactCr(v),
                                style: const TextStyle(
                                  fontSize: 9.5,
                                  color: Color(0xFF64748B),
                                ),
                              ),
                            );
                          },
                        ),
                      ),
                      bottomTitles: AxisTitles(
                        sideTitles: SideTitles(
                          showTitles: true,
                          reservedSize: 28,
                          getTitlesWidget: (v, _) {
                            final idx = v.round();
                            if (idx < 0 || idx >= display.length) {
                              return const SizedBox.shrink();
                            }
                            // Thin out labels when > 6 quarters so text never collides
                            final step = display.length > 8 ? 3 : 2;
                            if (idx != 0 &&
                                idx != display.length - 1 &&
                                idx % step != 0) {
                              return const SizedBox.shrink();
                            }
                            return Padding(
                              padding: const EdgeInsets.only(top: 6),
                              child: Text(
                                display[idx].label.replaceFirst(' ', '\n'),
                                textAlign: TextAlign.center,
                                style: const TextStyle(
                                  fontSize: 9,
                                  height: 1.1,
                                  color: Color(0xFF64748B),
                                ),
                              ),
                            );
                          },
                        ),
                      ),
                    ),
                    barGroups: List.generate(display.length, (i) {
                      return BarChartGroupData(
                        x: i,
                        barRods: [
                          BarChartRodData(
                            toY: math.max(0.0, revVals[i]),
                            width: display.length > 8 ? 12 : 18,
                            color: const Color(0xFF93C5FD),
                            borderRadius: const BorderRadius.vertical(
                              top: Radius.circular(4),
                            ),
                          ),
                        ],
                      );
                    }),
                  ),
                ),

                // Layer 2: Net Profit / PAT trend line (left axis)
                if (patSpots.isNotEmpty)
                  IgnorePointer(
                    child: LineChart(
                      LineChartData(
                        minX: -0.5,
                        maxX: display.length - 0.5,
                        minY: patMinY,
                        maxY: patMaxY,
                        gridData: const FlGridData(show: false),
                        borderData: FlBorderData(show: false),
                        titlesData: FlTitlesData(
                          topTitles: const AxisTitles(
                            sideTitles: SideTitles(showTitles: false),
                          ),
                          rightTitles: const AxisTitles(
                            sideTitles: SideTitles(
                              showTitles: true,
                              reservedSize: 46,
                              getTitlesWidget: _emptyAxisWidget,
                            ),
                          ),
                          bottomTitles: const AxisTitles(
                            sideTitles: SideTitles(
                              showTitles: true,
                              reservedSize: 28,
                              getTitlesWidget: _emptyAxisWidget,
                            ),
                          ),
                          leftTitles: AxisTitles(
                            sideTitles: SideTitles(
                              showTitles: true,
                              reservedSize: 42,
                              getTitlesWidget: (v, meta) {
                                if (v == meta.max) {
                                  return const SizedBox.shrink();
                                }
                                return Text(
                                  _compactCr(v),
                                  style: const TextStyle(
                                    fontSize: 9.5,
                                    color: Color(0xFF2563EB),
                                    fontWeight: FontWeight.w600,
                                  ),
                                );
                              },
                            ),
                          ),
                        ),
                        lineBarsData: [
                          LineChartBarData(
                            spots: patSpots,
                            isCurved: false,
                            color: const Color(0xFF2563EB),
                            barWidth: 2.5,
                            dotData: FlDotData(
                              show: true,
                              getDotPainter: (_, __, ___, ____) =>
                                  FlDotCirclePainter(
                                radius: 3,
                                color: const Color(0xFF2563EB),
                                strokeWidth: 1.5,
                                strokeColor: Colors.white,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  static Widget _emptyAxisWidget(double _, TitleMeta __) =>
      const SizedBox.shrink();

  // ---------------------------------------------------------------------------
  // Last 8 Quarters XBRL Table
  // ---------------------------------------------------------------------------

  Widget _buildQuarterlyTableCard(List<QuarterDisplayRow> rows) {
    if (_loadingFundamentals || rows.isEmpty) {
      return const SizedBox.shrink();
    }

    final recent = rows.length > 8
        ? rows.sublist(rows.length - 8).reversed.toList()
        : rows.reversed.toList();

    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFFE2E8F0)),
      ),
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Last 8 Quarters',
            style: TextStyle(
              fontSize: 14.5,
              fontWeight: FontWeight.w800,
              color: Color(0xFF0F172A),
            ),
          ),
          const SizedBox(height: 10),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: ConstrainedBox(
              constraints: BoxConstraints(
                minWidth: MediaQuery.of(context).size.width - 58,
              ),
              child: DataTable(
                horizontalMargin: 6,
                columnSpacing: 14,
                headingRowHeight: 34,
                dataRowMinHeight: 34,
                dataRowMaxHeight: 38,
                headingTextStyle: const TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  color: Color(0xFF64748B),
                ),
                dataTextStyle: const TextStyle(
                  fontSize: 12,
                  color: Color(0xFF0F172A),
                ),
                columns: const [
                  DataColumn(label: Text('Quarter')),
                  DataColumn(label: Text('Rev (Cr)'), numeric: true),
                  DataColumn(label: Text('YoY %'), numeric: true),
                  DataColumn(label: Text('PAT (Cr)'), numeric: true),
                  DataColumn(label: Text('Margin %'), numeric: true),
                ],
                rows: List.generate(recent.length, (idx) {
                  final r = recent[idx];
                  final bg = idx.isEven
                      ? const Color(0xFFF8FAFC)
                      : Colors.white;
                  return DataRow(
                    color: WidgetStateProperty.all(bg),
                    cells: [
                      DataCell(
                        Text(
                          r.label,
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                      ),
                      DataCell(
                        Text(
                          r.revenueCr != null
                              ? _fmtNumber(r.revenueCr!, decimals: 0)
                              : '—',
                        ),
                      ),
                      DataCell(
                        Text(
                          _fmtPct(r.revenueYoyPct),
                          style: TextStyle(
                            fontWeight: FontWeight.w700,
                            color: _yoyColor(r.revenueYoyPct),
                          ),
                        ),
                      ),
                      DataCell(
                        Text(
                          r.patCr != null
                              ? _fmtNumber(r.patCr!, decimals: 0)
                              : '—',
                          style: TextStyle(
                            fontWeight: FontWeight.w600,
                            color: (r.patCr ?? 0) < 0
                                ? const Color(0xFFDC2626)
                                : const Color(0xFF0F172A),
                          ),
                        ),
                      ),
                      DataCell(
                        Text(
                          r.netMarginPct != null
                              ? '${r.netMarginPct!.toStringAsFixed(1)}%'
                              : '—',
                        ),
                      ),
                    ],
                  );
                }),
              ),
            ),
          ),
        ],
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Formatting Helpers
  // ---------------------------------------------------------------------------

  static double _round2(double v) => (v * 100).roundToDouble() / 100.0;

  static String _fmtNumber(double v, {int decimals = 0}) {
    if (!v.isFinite) return '—';
    final pattern = decimals == 0
        ? '#,##,##0'
        : '#,##,##0.${'0' * decimals}';
    return NumberFormat(pattern, 'en_IN').format(v);
  }

  static String _fmtPct(double? v) {
    if (v == null || !v.isFinite) return '—';
    return '${v >= 0 ? '+' : ''}${v.toStringAsFixed(1)}%';
  }

  static Color _yoyColor(double? v) {
    if (v == null || !v.isFinite) return const Color(0xFF64748B);
    return v >= 0 ? const Color(0xFF15803D) : const Color(0xFFDC2626);
  }

  static String _compactCr(double v) {
    final abs = v.abs();
    if (abs >= 100000) return '${(v / 100000).toStringAsFixed(1)}L';
    if (abs >= 1000) return '${(v / 1000).toStringAsFixed(0)}k';
    return v.toStringAsFixed(0);
  }

  static String _humanizeReason(String? reason, {required bool isCandles}) {
    switch (reason) {
      case 'unknown_symbol':
        return isCandles
            ? 'Price history is not mapped for this symbol.'
            : 'Fundamentals are not available for this symbol yet.';
      case 'provider_unreachable':
        return 'Unable to reach market data service. Check your connection and retry.';
      case 'store_unavailable':
        return 'Quarterly fundamentals are temporarily unavailable.';
      case 'no_filings':
        return 'No quarterly fundamentals available for this stock yet.';
      case 'no_data':
        return 'No candle history available for the selected interval.';
      default:
        return isCandles
            ? 'Price chart data is currently unavailable.'
            : 'Quarterly fundamentals are not available for this stock.';
    }
  }
}

// =============================================================================
// Self-Contained HTML5 Canvas Interactive Chart (Zero External CDN Requests)
// Renders Candlestick + SMA(50/200) + Volume + RSI(14) + `R` Filing Markers
// with touch pan, pinch zoom, quick range buttons, and crosshair HUD.
// =============================================================================

String _buildSelfContainedChartHtml(String jsonPayload) {
  // Escape </script> defensively so symbol strings can never break HTML script tags.
  final safeJson = jsonPayload.replaceAll('</', '<\\/');
  return '''
<!DOCTYPE html>
<html lang="en">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1,maximum-scale=1,user-scalable=no">
<style>
  * { box-sizing: border-box; -webkit-tap-highlight-color: transparent; }
  html, body {
    margin: 0; padding: 0; width: 100%; height: 100%;
    background: #ffffff; color: #0f172a;
    font: 11px/1.3 -apple-system, BlinkMacSystemFont, "Segoe UI", Roboto, sans-serif;
    overflow: hidden; user-select: none;
  }
  .root { display: flex; flex-direction: column; width: 100%; height: 100%; }
  .toolbar {
    display: flex; align-items: center; justify-content: space-between;
    padding: 2px 4px 6px 4px; gap: 6px; min-height: 28px;
  }
  .hud {
    font-size: 10.5px; color: #334155; white-space: nowrap; overflow: hidden;
    text-overflow: ellipsis; flex: 1;
  }
  .hud b { color: #0f172a; }
  .hud .up { color: #16a34a; font-weight: 700; }
  .hud .dn { color: #dc2626; font-weight: 700; }
  .hud .mk { color: #2563eb; font-weight: 700; }
  .ranges { display: flex; gap: 4px; flex-shrink: 0; }
  .ranges button {
    border: 1px solid #cbd5e1; background: #f8fafc; color: #475569;
    font: 700 10px/1 -apple-system, sans-serif;
    padding: 4px 6px; border-radius: 6px; cursor: pointer;
  }
  .ranges button.on {
    background: #0f172a; border-color: #0f172a; color: #ffffff;
  }
  .stage { position: relative; flex: 1; width: 100%; min-height: 0; }
  canvas {
    display: block; width: 100%; height: 100%;
    touch-action: none;
  }
</style>
</head>
<body>
<div class="root">
  <div class="toolbar">
    <div class="hud" id="hud"></div>
    <div class="ranges" id="ranges"></div>
  </div>
  <div class="stage">
    <canvas id="c"></canvas>
  </div>
</div>
<script>
(function() {
  const DATA = $safeJson;
  const candles = DATA.candles || [];
  const interval = DATA.interval || 'day';
  const n = candles.length;
  const hud = document.getElementById('hud');
  const rangesEl = document.getElementById('ranges');
  const canvas = document.getElementById('c');
  const ctx = canvas.getContext('2d');

  // Index lookup maps for O(1) rendering
  const sma50Map = new Map((DATA.sma50 || []).map(p => [p[0], p[1]]));
  const sma200Map = new Map((DATA.sma200 || []).map(p => [p[0], p[1]]));
  const rsiMap = new Map((DATA.rsi14 || []).map(p => [p[0], p[1]]));
  const markerMap = new Map((DATA.markers || []).map(m => [m.index, m]));

  const rangeDefs = interval === '15minute'
    ? [['1D', 26], ['5D', 130], ['1M', 520], ['All', n]]
    : interval === 'week'
      ? [['1Y', 52], ['3Y', 156], ['5Y', 260], ['All', n]]
      : [['3M', 63], ['6M', 126], ['1Y', 250], ['3Y', 750], ['All', n]];

  let activeRange = interval === '15minute' ? '5D' : (interval === 'week' ? '3Y' : '1Y');
  let viewStart = Math.max(0, n - Math.min(n, 126));
  let viewEnd = n; // exclusive
  let crossIdx = -1;

  function applyRange(label) {
    activeRange = label;
    const def = rangeDefs.find(r => r[0] === label) || rangeDefs[rangeDefs.length - 1];
    const count = Math.min(n, Math.max(15, def[1]));
    viewEnd = n;
    viewStart = Math.max(0, n - count);
    renderButtons();
    draw();
  }

  function renderButtons() {
    rangesEl.innerHTML = rangeDefs.map(r =>
      '<button class="' + (r[0] === activeRange ? 'on' : '') + '" data-r="' + r[0] + '">' + r[0] + '</button>'
    ).join('');
  }

  rangesEl.addEventListener('click', (e) => {
    const r = e.target && e.target.getAttribute('data-r');
    if (r) applyRange(r);
  });

  function fmtPx(v) {
    if (v == null || !isFinite(v)) return '—';
    return v >= 1000 ? v.toFixed(1) : v.toFixed(2);
  }

  function fmtVol(v) {
    if (!v || !isFinite(v)) return '0';
    if (v >= 1e7) return (v / 1e7).toFixed(2) + 'Cr';
    if (v >= 1e5) return (v / 1e5).toFixed(1) + 'L';
    if (v >= 1e3) return (v / 1e3).toFixed(1) + 'K';
    return String(Math.round(v));
  }

  function updateHud(idx) {
    const i = (idx >= 0 && idx < n) ? idx : (n - 1);
    if (i < 0) { hud.textContent = ''; return; }
    const c = candles[i];
    const up = c.close >= c.open;
    const cls = up ? 'up' : 'dn';
    const rVal = rsiMap.get(i);
    const mk = markerMap.get(i);
    let html = '<b>' + c.time + '</b> ' +
      'O <span class="' + cls + '">' + fmtPx(c.open) + '</span> ' +
      'H <b>' + fmtPx(c.high) + '</b> ' +
      'L <b>' + fmtPx(c.low) + '</b> ' +
      'C <span class="' + cls + '">' + fmtPx(c.close) + '</span> ' +
      'V ' + fmtVol(c.volume);
    if (rVal != null) html += ' · RSI <b>' + rVal.toFixed(1) + '</b>';
    if (mk) {
      const py = mk.patYoy != null ? (' PAT ' + (mk.patYoy >= 0 ? '+' : '') + mk.patYoy.toFixed(1) + '%') : '';
      html += ' · <span class="mk">[R ' + mk.quarter + py + ']</span>';
    }
    hud.innerHTML = html;
  }

  function draw() {
    const rect = canvas.getBoundingClientRect();
    const w = Math.max(1, rect.width);
    const h = Math.max(1, rect.height);
    const dpr = Math.min(window.devicePixelRatio || 1, 3);
    if (canvas.width !== Math.round(w * dpr) || canvas.height !== Math.round(h * dpr)) {
      canvas.width = Math.round(w * dpr);
      canvas.height = Math.round(h * dpr);
    }
    ctx.setTransform(dpr, 0, 0, dpr, 0, 0);
    ctx.clearRect(0, 0, w, h);

    if (n === 0) return;

    const padRight = 50;
    const padLeft = 4;
    const padTop = 8;
    const padBottom = 18;
    const plotW = Math.max(10, w - padLeft - padRight);
    const plotH = Math.max(60, h - padTop - padBottom);

    const priceH = Math.floor(plotH * 0.58);
    const volTop = padTop + priceH + 6;
    const volH = Math.floor(plotH * 0.16);
    const rsiTop = volTop + volH + 8;
    const rsiH = Math.max(36, padTop + plotH - rsiTop);

    const sIdx = Math.max(0, Math.floor(viewStart));
    const eIdx = Math.min(n, Math.ceil(viewEnd));
    const visCount = Math.max(1, eIdx - sIdx);
    const step = plotW / visCount;
    const bodyW = Math.max(1.5, Math.min(12, step * 0.68));

    // Compute visible price min/max & volume max
    let pMin = Infinity, pMax = -Infinity, vMax = 0;
    for (let i = sIdx; i < eIdx; i++) {
      const c = candles[i];
      if (c.low < pMin) pMin = c.low;
      if (c.high > pMax) pMax = c.high;
      if (c.volume > vMax) vMax = c.volume;
      const s50 = sma50Map.get(i);
      if (s50 != null) { if (s50 < pMin) pMin = s50; if (s50 > pMax) pMax = s50; }
      const s200 = sma200Map.get(i);
      if (s200 != null) { if (s200 < pMin) pMin = s200; if (s200 > pMax) pMax = s200; }
    }
    if (!isFinite(pMin) || !isFinite(pMax)) return;
    if (pMax === pMin) { pMax += 1; pMin -= 1; }
    const pPad = (pMax - pMin) * 0.08;
    pMin -= pPad; pMax += pPad;

    const xOf = (i) => padLeft + (i - sIdx + 0.5) * step;
    const yPrice = (v) => padTop + (1 - (v - pMin) / (pMax - pMin)) * priceH;
    const yRsi = (v) => rsiTop + (1 - v / 100) * rsiH;

    // Horizontal gridlines in Price pane
    ctx.strokeStyle = '#f1f5f9';
    ctx.lineWidth = 1;
    ctx.fillStyle = '#64748b';
    ctx.font = '10px -apple-system, sans-serif';
    ctx.textAlign = 'left';
    ctx.textBaseline = 'middle';
    for (let g = 0; g <= 4; g++) {
      const frac = g / 4;
      const val = pMax - frac * (pMax - pMin);
      const y = padTop + frac * priceH;
      ctx.beginPath();
      ctx.moveTo(padLeft, y);
      ctx.lineTo(w - padRight, y);
      ctx.stroke();
      ctx.fillText(fmtPx(val), w - padRight + 4, y);
    }

    // Pane separators
    ctx.strokeStyle = '#e2e8f0';
    ctx.beginPath();
    ctx.moveTo(padLeft, volTop - 3);
    ctx.lineTo(w, volTop - 3);
    ctx.moveTo(padLeft, rsiTop - 4);
    ctx.lineTo(w, rsiTop - 4);
    ctx.stroke();

    // Volume bars
    if (vMax > 0) {
      for (let i = sIdx; i < eIdx; i++) {
        const c = candles[i];
        const vh = (c.volume / vMax) * volH;
        const x = xOf(i) - bodyW / 2;
        ctx.fillStyle = c.close >= c.open ? 'rgba(22,163,74,0.38)' : 'rgba(220,38,38,0.38)';
        ctx.fillRect(x, volTop + volH - vh, bodyW, vh);
      }
      ctx.fillStyle = '#94a3b8';
      ctx.font = '9px -apple-system, sans-serif';
      ctx.fillText('VOL', w - padRight + 4, volTop + 6);
    }

    // Candlesticks
    for (let i = sIdx; i < eIdx; i++) {
      const c = candles[i];
      const x = xOf(i);
      const isUp = c.close >= c.open;
      const color = isUp ? '#16a34a' : '#dc2626';
      const yH = yPrice(c.high);
      const yL = yPrice(c.low);
      const yO = yPrice(c.open);
      const yC = yPrice(c.close);

      ctx.strokeStyle = color;
      ctx.lineWidth = 1;
      ctx.beginPath();
      ctx.moveTo(x, yH);
      ctx.lineTo(x, yL);
      ctx.stroke();

      const top = Math.min(yO, yC);
      const bh = Math.max(1.2, Math.abs(yC - yO));
      ctx.fillStyle = color;
      ctx.fillRect(x - bodyW / 2, top, bodyW, bh);
    }

    // SMA lines helper
    function drawLine(map, color, lw) {
      ctx.strokeStyle = color;
      ctx.lineWidth = lw;
      ctx.beginPath();
      let started = false;
      for (let i = sIdx; i < eIdx; i++) {
        const v = map.get(i);
        if (v == null) { started = false; continue; }
        const x = xOf(i), y = yPrice(v);
        if (!started) { ctx.moveTo(x, y); started = true; }
        else ctx.lineTo(x, y);
      }
      ctx.stroke();
    }
    drawLine(sma50Map, '#f59e0b', 1.6);
    drawLine(sma200Map, '#7c3aed', 1.6);

    // Filing Markers ('R')
    for (let i = sIdx; i < eIdx; i++) {
      const mk = markerMap.get(i);
      if (!mk) continue;
      const x = xOf(i);
      const cy = Math.max(padTop + 9, yPrice(candles[i].high) - 10);
      ctx.fillStyle = '#2563eb';
      ctx.beginPath();
      ctx.arc(x, cy, 7, 0, Math.PI * 2);
      ctx.fill();
      ctx.fillStyle = '#ffffff';
      ctx.font = 'bold 9px -apple-system, sans-serif';
      ctx.textAlign = 'center';
      ctx.textBaseline = 'middle';
      ctx.fillText('R', x, cy + 0.5);
    }

    // RSI(14) pane: 70/30 dashed reference bands + RSI line
    ctx.save();
    ctx.setLineDash([3, 3]);
    ctx.strokeStyle = '#cbd5e1';
    ctx.lineWidth = 1;
    [70, 30].forEach(lvl => {
      const y = yRsi(lvl);
      ctx.beginPath();
      ctx.moveTo(padLeft, y);
      ctx.lineTo(w - padRight, y);
      ctx.stroke();
    });
    ctx.restore();

    ctx.fillStyle = '#64748b';
    ctx.font = '9.5px -apple-system, sans-serif';
    ctx.textAlign = 'left';
    ctx.textBaseline = 'middle';
    ctx.fillText('70', w - padRight + 4, yRsi(70));
    ctx.fillText('30', w - padRight + 4, yRsi(30));

    ctx.strokeStyle = '#2563eb';
    ctx.lineWidth = 1.4;
    ctx.beginPath();
    let rsiStarted = false;
    for (let i = sIdx; i < eIdx; i++) {
      const v = rsiMap.get(i);
      if (v == null) { rsiStarted = false; continue; }
      const x = xOf(i), y = yRsi(v);
      if (!rsiStarted) { ctx.moveTo(x, y); rsiStarted = true; }
      else ctx.lineTo(x, y);
    }
    ctx.stroke();

    // X-axis date ticks (4 evenly spaced labels)
    ctx.fillStyle = '#64748b';
    ctx.font = '9.5px -apple-system, sans-serif';
    ctx.textAlign = 'center';
    ctx.textBaseline = 'top';
    const ticks = 4;
    for (let t = 0; t < ticks; t++) {
      const idx = Math.min(eIdx - 1, Math.round(sIdx + (t / (ticks - 1)) * (visCount - 1)));
      const raw = candles[idx].time;
      const lbl = interval === '15minute' ? raw.slice(5, 16) : raw.slice(2, 10);
      const tx = Math.max(padLeft + 24, Math.min(w - padRight - 24, xOf(idx)));
      ctx.fillText(lbl, tx, h - padBottom + 4);
    }

    // Crosshair
    if (crossIdx >= sIdx && crossIdx < eIdx) {
      const cx = xOf(crossIdx);
      const cy = yPrice(candles[crossIdx].close);
      ctx.save();
      ctx.setLineDash([3, 3]);
      ctx.strokeStyle = '#64748b';
      ctx.lineWidth = 1;
      ctx.beginPath();
      ctx.moveTo(cx, padTop);
      ctx.lineTo(cx, h - padBottom);
      ctx.moveTo(padLeft, cy);
      ctx.lineTo(w - padRight, cy);
      ctx.stroke();
      ctx.restore();

      // Price tag on right axis
      ctx.fillStyle = '#0f172a';
      ctx.fillRect(w - padRight, cy - 8, padRight - 1, 16);
      ctx.fillStyle = '#ffffff';
      ctx.font = 'bold 9.5px -apple-system, sans-serif';
      ctx.textAlign = 'left';
      ctx.textBaseline = 'middle';
      ctx.fillText(fmtPx(candles[crossIdx].close), w - padRight + 3, cy);
    }

    updateHud(crossIdx);
  }

  // Touch & pointer gestures: drag to pan, pinch to zoom, tap for crosshair
  let dragging = false;
  let lastX = 0;
  let pinchDist = 0;
  let moved = false;

  function idxFromClientX(clientX) {
    const rect = canvas.getBoundingClientRect();
    const x = clientX - rect.left;
    const plotW = Math.max(10, rect.width - 54);
    const vis = Math.max(1, viewEnd - viewStart);
    const rel = Math.max(0, Math.min(1, (x - 4) / plotW));
    return Math.min(n - 1, Math.max(0, Math.floor(viewStart + rel * vis)));
  }

  function panByPx(dx) {
    const rect = canvas.getBoundingClientRect();
    const plotW = Math.max(10, rect.width - 54);
    const vis = viewEnd - viewStart;
    const shift = -(dx / plotW) * vis;
    let ns = viewStart + shift;
    let ne = viewEnd + shift;
    if (ns < 0) { ne -= ns; ns = 0; }
    if (ne > n) { ns -= (ne - n); ne = n; }
    viewStart = Math.max(0, ns);
    viewEnd = Math.min(n, ne);
    activeRange = '';
    renderButtons();
    draw();
  }

  function zoomByFactor(factor, anchorFrac) {
    const vis = viewEnd - viewStart;
    const newVis = Math.max(15, Math.min(n, vis * factor));
    const anchor = viewStart + vis * anchorFrac;
    let ns = anchor - newVis * anchorFrac;
    let ne = ns + newVis;
    if (ns < 0) { ne -= ns; ns = 0; }
    if (ne > n) { ns -= (ne - n); ne = n; }
    viewStart = Math.max(0, ns);
    viewEnd = Math.min(n, ne);
    activeRange = '';
    renderButtons();
    draw();
  }

  canvas.addEventListener('touchstart', (e) => {
    if (e.touches.length === 1) {
      dragging = true;
      moved = false;
      lastX = e.touches[0].clientX;
    } else if (e.touches.length === 2) {
      dragging = false;
      pinchDist = Math.abs(e.touches[0].clientX - e.touches[1].clientX);
    }
  }, { passive: true });

  canvas.addEventListener('touchmove', (e) => {
    if (e.touches.length === 1 && dragging) {
      const dx = e.touches[0].clientX - lastX;
      if (Math.abs(dx) > 2) moved = true;
      lastX = e.touches[0].clientX;
      panByPx(dx);
    } else if (e.touches.length === 2 && pinchDist > 0) {
      const d = Math.abs(e.touches[0].clientX - e.touches[1].clientX);
      if (d > 5) {
        const factor = pinchDist / d;
        pinchDist = d;
        zoomByFactor(factor, 0.5);
      }
    }
  }, { passive: true });

  canvas.addEventListener('touchend', (e) => {
    if (!moved && e.changedTouches.length === 1) {
      const tapped = idxFromClientX(e.changedTouches[0].clientX);
      crossIdx = (crossIdx === tapped) ? -1 : tapped;
      draw();
    }
    dragging = false;
    pinchDist = 0;
  }, { passive: true });

  window.addEventListener('resize', draw);
  applyRange(activeRange);
})();
</script>
</body>
</html>
''';
}
