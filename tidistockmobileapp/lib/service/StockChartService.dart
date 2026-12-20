import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import 'AppConfigService.dart';

/// Represents a chartable NSE/BSE equity symbol passed into [StockChartSheet].
class StockChartTarget {
  final String symbol;
  final String exchange;
  final double? lastPrice;

  const StockChartTarget({
    required this.symbol,
    this.exchange = 'NSE',
    this.lastPrice,
  });

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is StockChartTarget &&
          symbol == other.symbol &&
          exchange == other.exchange &&
          lastPrice == other.lastPrice;

  @override
  int get hashCode => Object.hash(symbol, exchange, lastPrice);

  @override
  String toString() =>
      'StockChartTarget(symbol: $symbol, exchange: $exchange, lastPrice: $lastPrice)';
}

/// Single OHLCV candle returned by `/api/stock-chart/candles/<symbol>`.
class StockCandle {
  /// ISO date (`YYYY-MM-DD`) for day/week, or ISO timestamp / epoch string for intraday.
  final String time;

  /// Unix epoch seconds (if intraday or parsed from ISO timestamp).
  final int? timestampSec;

  final double open;
  final double high;
  final double low;
  final double close;
  final double volume;

  const StockCandle({
    required this.time,
    this.timestampSec,
    required this.open,
    required this.high,
    required this.low,
    required this.close,
    required this.volume,
  });

  /// Canonical `YYYY-MM-DD` date key used to snap result filing markers.
  String get dateKey {
    if (time.length >= 10 &&
        RegExp(r'^\d{4}-\d{2}-\d{2}').hasMatch(time)) {
      return time.substring(0, 10);
    }
    if (timestampSec != null) {
      final dt = DateTime.fromMillisecondsSinceEpoch(
        timestampSec! * 1000,
        isUtc: true,
      );
      final y = dt.year.toString().padLeft(4, '0');
      final m = dt.month.toString().padLeft(2, '0');
      final d = dt.day.toString().padLeft(2, '0');
      return '$y-$m-$d';
    }
    return time;
  }

  Map<String, dynamic> toJson() => {
        'time': time,
        if (timestampSec != null) 'ts': timestampSec,
        'open': open,
        'high': high,
        'low': low,
        'close': close,
        'volume': volume,
      };
}

/// Single point on a technical indicator series (SMA, RSI).
class IndicatorPoint {
  final int index;
  final String time;
  final double value;

  const IndicatorPoint({
    required this.index,
    required this.time,
    required this.value,
  });

  Map<String, dynamic> toJson() => {
        'index': index,
        'time': time,
        'value': value,
      };
}

/// Result-filing marker (`R`) snapped to the first trading candle on or after `filed`.
class FilingMarker {
  final int candleIndex;
  final String time;
  final String periodTo;
  final String quarter;
  final String filed;
  final double? patYoy;
  final double? revenueYoy;
  final String label;

  const FilingMarker({
    required this.candleIndex,
    required this.time,
    required this.periodTo,
    required this.quarter,
    required this.filed,
    this.patYoy,
    this.revenueYoy,
    this.label = 'R',
  });

  Map<String, dynamic> toJson() => {
        'index': candleIndex,
        'time': time,
        'periodTo': periodTo,
        'quarter': quarter,
        'filed': filed,
        'patYoy': patYoy,
        'revenueYoy': revenueYoy,
        'label': label,
      };
}

/// Single XBRL quarterly financial result row (amounts in rupees).
class XbrlQuarter {
  final String periodTo;
  final String filed;
  final bool consolidated;
  final double? revenue;
  final double? totalIncome;
  final double? pat;
  final double? pbt;
  final double? eps;
  final double? epsDiluted;
  final bool bankFormat;
  final double? revenueYoy;
  final double? patYoy;
  final double? netMargin;

  const XbrlQuarter({
    required this.periodTo,
    required this.filed,
    this.consolidated = true,
    this.revenue,
    this.totalIncome,
    this.pat,
    this.pbt,
    this.eps,
    this.epsDiluted,
    this.bankFormat = false,
    this.revenueYoy,
    this.patYoy,
    this.netMargin,
  });

  double? get effectiveRevenue => revenue ?? totalIncome;

  String get filedDate => filed.length >= 10 ? filed.substring(0, 10) : filed;

  factory XbrlQuarter.fromJson(Map<String, dynamic> json) {
    final bankFormat = _boolVal(json['bank_format'] ?? json['bankFormat'], false);
    final rawRev = _optDouble(
      json['revenue'] ??
          (bankFormat ? (json['interest_earned'] ?? json['interestEarned']) : null),
    );
    final totalInc = _optDouble(json['total_income'] ?? json['totalIncome']);
    return XbrlQuarter(
      periodTo: _str(json['period_to'] ?? json['periodTo']),
      filed: _str(json['filed'] ?? json['filed_at'] ?? json['filingDate']),
      consolidated: _boolVal(json['consolidated'], true),
      revenue: rawRev ?? totalInc,
      totalIncome: totalInc,
      pat: _optDouble(json['pat'] ?? json['net_profit'] ?? json['netProfit']),
      pbt: _optDouble(json['pbt']),
      eps: _optDouble(json['eps'] ?? json['eps_basic']),
      epsDiluted: _optDouble(json['eps_diluted'] ?? json['epsDiluted']),
      bankFormat: bankFormat,
      revenueYoy: _optDouble(
        json['revenue_yoy'] ?? json['revenue_yoy_pct'] ?? json['revenueYoy'],
      ),
      patYoy: _optDouble(
        json['pat_yoy'] ?? json['pat_yoy_pct'] ?? json['patYoy'],
      ),
      netMargin: _optDouble(
        json['net_margin'] ?? json['net_margin_pct'] ?? json['netMargin'],
      ),
    );
  }
}

/// Enriched quarter row for display in charts and the Last 8 Quarters table.
class QuarterDisplayRow {
  final XbrlQuarter quarter;
  final String label;
  final double? revenueCr;
  final double? patCr;
  final double? revenueYoyPct;
  final double? patYoyPct;
  final double? netMarginPct;

  const QuarterDisplayRow({
    required this.quarter,
    required this.label,
    this.revenueCr,
    this.patCr,
    this.revenueYoyPct,
    this.patYoyPct,
    this.netMarginPct,
  });
}

/// Key fundamental summary tiles derived from XBRL quarters and current price.
class StockKeyStats {
  final double? peTtm;
  final double? epsTtm;
  final double? latestRevenueCr;
  final double? revenueYoyPct;
  final double? latestPatCr;
  final double? patYoyPct;
  final double? netMarginPct;
  final String? latestQuarterLabel;
  final String? filingDate;
  final bool? consolidated;

  const StockKeyStats({
    this.peTtm,
    this.epsTtm,
    this.latestRevenueCr,
    this.revenueYoyPct,
    this.latestPatCr,
    this.patYoyPct,
    this.netMarginPct,
    this.latestQuarterLabel,
    this.filingDate,
    this.consolidated,
  });

  bool get isEmpty =>
      peTtm == null &&
      epsTtm == null &&
      latestRevenueCr == null &&
      latestPatCr == null &&
      netMarginPct == null &&
      (filingDate == null || filingDate!.isEmpty);
}

class StockCandlesResult {
  final String symbol;
  final String exchange;
  final String interval;
  final List<StockCandle> candles;
  final String? reason;

  const StockCandlesResult({
    required this.symbol,
    required this.exchange,
    required this.interval,
    required this.candles,
    this.reason,
  });
}

class StockFundamentalsResult {
  final String symbol;
  final List<XbrlQuarter> quarters;
  final double? ttmEps;
  final String? reason;

  const StockFundamentalsResult({
    required this.symbol,
    required this.quarters,
    this.ttmEps,
    this.reason,
  });
}

// =============================================================================
// Pure Dart Symbol Normalization, Chartable Filter & Indicator Math
// (SMA & RSI ported from OpenTick engine.js, MIT License; matching prod's
// stockChartMath.js)
// =============================================================================

const double _kCrore = 1e7;

const Set<String> _kIndexSymbols = {
  'NIFTY',
  'NIFTY50',
  'NIFTY 50',
  'BANKNIFTY',
  'NIFTYBANK',
  'NIFTY BANK',
  'FINNIFTY',
  'NIFTYFINSERVICE',
  'MIDCPNIFTY',
  'NIFTYMIDCAP',
  'NIFTYMIDCAP50',
  'NIFTYMIDCAP100',
  'NIFTYMIDSELECT',
  'NIFTYNEXT50',
  'NIFTY100',
  'NIFTY200',
  'NIFTY500',
  'NIFTY 500',
  'CNX500',
  'CNX100',
  'CNX200',
  'CNXNIFTY',
  'SENSEX',
  'SENSEX50',
  'BANKEX',
  'INDIAVIX',
  'INDIA VIX',
  'VIX',
  'NIFTYIT',
  'NIFTYPHARMA',
  'NIFTYAUTO',
  'NIFTYFMCG',
  'NIFTYMETAL',
  'NIFTYREALTY',
  'NIFTYENERGY',
  'NIFTYINFRA',
  'NIFTYPSU',
  'NIFTYPSUBANK',
  'NIFTYPVTBANK',
  'NIFTYMEDIA',
};

const Set<String> _kNonCashExchanges = {
  'NFO',
  'BFO',
  'MCX',
  'CDS',
  'BCD',
  'NCO',
  'BCO',
};

/// Normalizes an Indian equity ticker by trimming, uppercasing, and stripping
/// exchange/series suffixes (`-EQ`, `-BE`, `-SM`, `-BZ`, `.NS`, `.BO`).
String normalizeChartSymbol(String raw) {
  var sym = raw.trim().toUpperCase();
  if (sym.isEmpty) return '';
  if (sym.contains(':')) {
    sym = sym.split(':').last.trim();
  }
  sym = sym.replaceAll(RegExp(r'\.(NS|BO)$'), '');
  sym = sym.replaceAll(RegExp(r'-(EQ|BE|SM|BZ)$'), '');
  return sym.trim();
}

/// Returns true if [symbol] refers to a market index (no ISIN / equity candles).
bool isIndexSymbol(String symbol) {
  final clean = normalizeChartSymbol(symbol);
  if (clean.isEmpty) return true;
  if (clean.startsWith('^')) return true;
  final compact = clean.replaceAll(RegExp(r'[\s_-]+'), '');
  return _kIndexSymbols.contains(clean) || _kIndexSymbols.contains(compact);
}

/// Normalizes an exchange string to `NSE` or `BSE`.
String normalizeChartExchange(String? exchange) {
  final raw = (exchange ?? '').trim().toUpperCase();
  if (raw == 'BSE' || raw == 'BSE_EQ' || raw == 'BO') return 'BSE';
  return 'NSE';
}

/// Filters and deduplicates a list of candidate stocks to cash-equity
/// chartable targets:
/// - Strips `-EQ`, `-BE`, `-SM`, `-BZ` (and `.NS`/`.BO`) suffixes
/// - Drops index names (`NIFTY`, `BANKNIFTY`, `SENSEX`, etc.) and F&O exchanges
/// - Deduplicates by normalized symbol while preserving order
List<StockChartTarget> chartableStocks(Iterable<StockChartTarget> candidates) {
  final seen = <String>{};
  final result = <StockChartTarget>[];
  for (final item in candidates) {
    final rawExch = item.exchange.trim().toUpperCase();
    if (_kNonCashExchanges.contains(rawExch)) continue;
    final clean = normalizeChartSymbol(item.symbol);
    if (clean.isEmpty || isIndexSymbol(clean)) continue;
    if (!seen.add(clean)) continue;
    result.add(
      StockChartTarget(
        symbol: clean,
        exchange: normalizeChartExchange(rawExch),
        lastPrice: item.lastPrice != null && item.lastPrice!.isFinite && item.lastPrice! > 0
            ? item.lastPrice
            : null,
      ),
    );
  }
  return result;
}

/// Simple Moving Average over candle close prices (OpenTick MIT port).
List<IndicatorPoint> computeSma(List<StockCandle> candles, int period) {
  final n = candles.length;
  if (period <= 0 || n < period) return const [];
  final out = <IndicatorPoint>[];
  double sum = 0;
  int i = 0;
  for (; i < period; i++) {
    sum += candles[i].close;
  }
  out.add(IndicatorPoint(
    index: period - 1,
    time: candles[period - 1].time,
    value: sum / period,
  ));
  for (; i < n; i++) {
    sum += candles[i].close - candles[i - period].close;
    out.add(IndicatorPoint(
      index: i,
      time: candles[i].time,
      value: sum / period,
    ));
  }
  return out;
}

double _rsiFormula(double avgGain, double avgLoss) {
  if (avgLoss == 0) {
    return avgGain == 0 ? 50.0 : 100.0;
  }
  return 100.0 - 100.0 / (1.0 + avgGain / avgLoss);
}

/// Wilder's Relative Strength Index over candle close prices (OpenTick MIT port).
List<IndicatorPoint> computeRsi(List<StockCandle> candles, [int period = 14]) {
  final n = candles.length;
  if (period <= 0 || n <= period) return const [];
  final out = <IndicatorPoint>[];
  double gainSum = 0;
  double lossSum = 0;
  int i = 1;
  for (; i <= period; i++) {
    final diff = candles[i].close - candles[i - 1].close;
    if (diff > 0) {
      gainSum += diff;
    } else {
      lossSum -= diff;
    }
  }
  double avgGain = gainSum / period;
  double avgLoss = lossSum / period;
  out.add(IndicatorPoint(
    index: period,
    time: candles[period].time,
    value: _rsiFormula(avgGain, avgLoss),
  ));
  for (; i < n; i++) {
    final diff = candles[i].close - candles[i - 1].close;
    avgGain = (avgGain * (period - 1) + (diff > 0 ? diff : 0)) / period;
    avgLoss = (avgLoss * (period - 1) + (diff < 0 ? -diff : 0)) / period;
    out.add(IndicatorPoint(
      index: i,
      time: candles[i].time,
      value: _rsiFormula(avgGain, avgLoss),
    ));
  }
  return out;
}

/// Converts a period-end ISO date string (`YYYY-MM-DD`) into an Indian
/// Financial Year (April–March) quarter label, e.g. `2026-09-30` -> `Q2 FY27`.
String quarterLabel(String isoDate) {
  final trimmed = isoDate.trim();
  if (trimmed.isEmpty) return '—';
  final dt = DateTime.tryParse(trimmed.length >= 10 ? trimmed.substring(0, 10) : trimmed);
  if (dt == null) return trimmed;
  final m = dt.month;
  final fy = m >= 4 ? dt.year + 1 : dt.year;
  final q = (m >= 4 && m <= 6)
      ? 1
      : (m >= 7 && m <= 9)
          ? 2
          : (m >= 10 && m <= 12)
              ? 3
              : 4;
  final fyShort = (fy % 100).toString().padLeft(2, '0');
  return 'Q$q FY$fyShort';
}

XbrlQuarter? _findPriorYearQuarter(
  XbrlQuarter current,
  Map<String, XbrlQuarter> byPeriod,
) {
  final dt = DateTime.tryParse(
    current.periodTo.length >= 10 ? current.periodTo.substring(0, 10) : current.periodTo,
  );
  if (dt == null) return null;
  final targetYear = dt.year - 1;
  final exactDay = (dt.month == 2 && dt.day == 29) ? 28 : dt.day;
  final exactKey =
      '${targetYear.toString().padLeft(4, '0')}-${dt.month.toString().padLeft(2, '0')}-${exactDay.toString().padLeft(2, '0')}';
  if (byPeriod.containsKey(exactKey)) return byPeriod[exactKey];

  // Allow +/- 5 days (handles month-end 28/29/30/31 variations)
  final target = DateTime.utc(targetYear, dt.month, exactDay);
  XbrlQuarter? best;
  int bestDiff = 6;
  for (final entry in byPeriod.entries) {
    final candDt = DateTime.tryParse(entry.key);
    if (candDt == null) continue;
    final diff = candDt.difference(target).inDays.abs();
    if (diff < bestDiff) {
      bestDiff = diff;
      best = entry.value;
    }
  }
  return best;
}

double? _computeYoyPct(double? cur, double? prev) {
  if (cur == null || prev == null || prev == 0) return null;
  final v = ((cur - prev) / prev.abs()) * 100.0;
  return v.isFinite ? v : null;
}

/// Returns chronological [QuarterDisplayRow]s with derived YoY % and Net Margin %.
List<QuarterDisplayRow> buildQuarterRows(List<XbrlQuarter> quarters) {
  if (quarters.isEmpty) return const [];
  final sorted = List<XbrlQuarter>.from(quarters)
    ..sort((a, b) => a.periodTo.compareTo(b.periodTo));

  final byPeriod = <String, XbrlQuarter>{};
  for (final q in sorted) {
    final key = q.periodTo.length >= 10 ? q.periodTo.substring(0, 10) : q.periodTo;
    if (key.isNotEmpty) byPeriod[key] = q;
  }

  return sorted.map((q) {
    final prior = _findPriorYearQuarter(q, byPeriod);
    final rev = q.effectiveRevenue;
    final pat = q.pat;
    final revYoy = q.revenueYoy ?? _computeYoyPct(rev, prior?.effectiveRevenue);
    final patYoy = q.patYoy ?? _computeYoyPct(pat, prior?.pat);
    final margin = q.netMargin ??
        (pat != null && rev != null && rev != 0 ? (pat / rev) * 100.0 : null);
    return QuarterDisplayRow(
      quarter: q,
      label: quarterLabel(q.periodTo),
      revenueCr: rev != null ? rev / _kCrore : null,
      patCr: pat != null ? pat / _kCrore : null,
      revenueYoyPct: revYoy,
      patYoyPct: patYoy,
      netMarginPct: (margin != null && margin.isFinite) ? margin : null,
    );
  }).toList();
}

/// Snaps each quarterly XBRL result filing date to the first trading candle
/// on or after `filed` (for filings within the candle history window).
List<FilingMarker> filingMarkers(
  List<StockCandle> candles,
  List<XbrlQuarter> quarters,
) {
  if (candles.isEmpty || quarters.isEmpty) return const [];
  final firstDate = candles.first.dateKey;
  final rows = buildQuarterRows(quarters);

  // Map candleIndex -> FilingMarker (keep latest period if two filings land on same bar)
  final byIndex = <int, FilingMarker>{};
  for (final row in rows) {
    final filedDate = row.quarter.filedDate;
    if (filedDate.length < 10) continue;
    if (filedDate.compareTo(firstDate) < 0) continue;

    // Binary search for first candle whose dateKey >= filedDate
    int lo = 0;
    int hi = candles.length;
    while (lo < hi) {
      final mid = (lo + hi) >> 1;
      if (candles[mid].dateKey.compareTo(filedDate) < 0) {
        lo = mid + 1;
      } else {
        hi = mid;
      }
    }
    if (lo >= candles.length) continue;

    byIndex[lo] = FilingMarker(
      candleIndex: lo,
      time: candles[lo].time,
      periodTo: row.quarter.periodTo,
      quarter: row.label,
      filed: filedDate,
      patYoy: row.patYoyPct,
      revenueYoy: row.revenueYoyPct,
    );
  }

  final markers = byIndex.values.toList()
    ..sort((a, b) => a.candleIndex.compareTo(b.candleIndex));
  return markers;
}

/// Builds the 6 key fundamental summary metrics from XBRL quarters & price.
/// P/E (TTM) is computed ONLY when `ttmEps > 0` and `lastPrice > 0`.
StockKeyStats buildKeyStats({
  required List<XbrlQuarter> quarters,
  double? lastPrice,
  double? ttmEpsOverride,
}) {
  if (quarters.isEmpty) return const StockKeyStats();
  final rows = buildQuarterRows(quarters);
  final latestRow = rows.last;
  final latest = latestRow.quarter;

  double? ttmEps = ttmEpsOverride;
  if (ttmEps == null && rows.length >= 4) {
    final last4 = rows.sublist(rows.length - 4);
    if (last4.every((r) => r.quarter.eps != null)) {
      ttmEps = last4.fold<double>(0.0, (sum, r) => sum + r.quarter.eps!);
    }
  }

  final double? peTtm =
      (ttmEps != null && ttmEps > 0 && lastPrice != null && lastPrice > 0)
          ? lastPrice / ttmEps
          : null;

  return StockKeyStats(
    peTtm: peTtm,
    epsTtm: ttmEps,
    latestRevenueCr: latestRow.revenueCr,
    revenueYoyPct: latestRow.revenueYoyPct,
    latestPatCr: latestRow.patCr,
    patYoyPct: latestRow.patYoyPct,
    netMarginPct: latestRow.netMarginPct,
    latestQuarterLabel: latestRow.label,
    filingDate: latest.filedDate.isNotEmpty ? latest.filedDate : null,
    consolidated: latest.consolidated,
  );
}

// =============================================================================
// StockChartService — Backend Proxy Client (Zero Secrets)
// =============================================================================

class _CacheEntry<T> {
  final T value;
  final DateTime expiresAt;
  const _CacheEntry(this.value, this.expiresAt);
}

class StockChartService {
  static StockChartService _instance = StockChartService._internal();
  static StockChartService get instance => _instance;

  final http.Client _httpClient;
  final String Function() _baseUrlProvider;
  final Future<Map<String, String>> Function() _headersProvider;

  final Map<String, _CacheEntry<StockCandlesResult>> _candleCache = {};
  final Map<String, _CacheEntry<StockFundamentalsResult>> _fundamentalsCache = {};

  StockChartService._internal({
    http.Client? httpClient,
    String Function()? baseUrlProvider,
    Future<Map<String, String>> Function()? headersProvider,
  })  : _httpClient = httpClient ?? http.Client(),
        _baseUrlProvider = baseUrlProvider ?? (() => AppConfigService.instance.apiBaseUrl),
        _headersProvider =
            headersProvider ?? (() => AppConfigService.instance.buildRequestHeaders());

  @visibleForTesting
  factory StockChartService.forTesting({
    required http.Client httpClient,
    String baseUrl = 'https://api.example.test',
    Future<Map<String, String>> Function()? headersProvider,
  }) {
    return StockChartService._internal(
      httpClient: httpClient,
      baseUrlProvider: () => baseUrl,
      headersProvider: headersProvider ??
          () async => const {
                'Content-Type': 'application/json',
                'Accept': 'application/json',
              },
    );
  }

  @visibleForTesting
  static void setInstanceForTesting(StockChartService service) {
    _instance = service;
  }

  @visibleForTesting
  static void resetInstanceForTesting() {
    _instance = StockChartService._internal();
  }

  void clearCache() {
    _candleCache.clear();
    _fundamentalsCache.clear();
  }

  Uri? _buildUri(String path, [Map<String, String>? queryParams]) {
    final base = _baseUrlProvider().trim();
    if (base.isEmpty) return null;
    final cleanBase = base.endsWith('/') ? base.substring(0, base.length - 1) : base;
    final cleanPath = path.startsWith('/') ? path : '/$path';
    final parsed = Uri.tryParse('$cleanBase$cleanPath');
    if (parsed == null) return null;
    if (queryParams == null || queryParams.isEmpty) return parsed;
    return parsed.replace(queryParameters: queryParams);
  }

  /// Fetches OHLCV candles from TIDI backend proxy:
  /// `GET /api/stock-chart/candles/<symbol>?exchange=NSE|BSE&interval=day|week|15minute`
  Future<StockCandlesResult> fetchCandles(
    String symbol, {
    String exchange = 'NSE',
    String interval = 'day',
    bool forceRefresh = false,
  }) async {
    final normSym = normalizeChartSymbol(symbol);
    final normExch = normalizeChartExchange(exchange);
    final normInterval = _normalizeInterval(interval);

    if (normSym.isEmpty || isIndexSymbol(normSym)) {
      return StockCandlesResult(
        symbol: normSym,
        exchange: normExch,
        interval: normInterval,
        candles: const [],
        reason: 'unknown_symbol',
      );
    }

    final cacheKey = '$normSym|$normExch|$normInterval';
    if (!forceRefresh) {
      final hit = _candleCache[cacheKey];
      if (hit != null && DateTime.now().isBefore(hit.expiresAt)) {
        return hit.value;
      }
    }

    final uri = _buildUri(
      '/api/stock-chart/candles/${Uri.encodeComponent(normSym)}',
      {'exchange': normExch, 'interval': normInterval},
    );
    if (uri == null) {
      return StockCandlesResult(
        symbol: normSym,
        exchange: normExch,
        interval: normInterval,
        candles: const [],
        reason: 'service_unconfigured',
      );
    }

    try {
      final resp = await _httpClient
          .get(uri, headers: await _headersProvider())
          .timeout(const Duration(seconds: 12));

      if (resp.statusCode >= 200 && resp.statusCode < 300) {
        final decoded = jsonDecode(utf8.decode(resp.bodyBytes));
        final map = _unwrapPayload(decoded);
        final rawCandles = map['candles'] ?? map['data'] ?? (decoded is List ? decoded : null);
        final candles = _parseCandles(rawCandles, isIntraday: normInterval == '15minute');
        final reason = _optStr(map['reason']) ?? (candles.isEmpty ? 'no_data' : null);
        final result = StockCandlesResult(
          symbol: normSym,
          exchange: normExch,
          interval: normInterval,
          candles: candles,
          reason: reason,
        );
        if (candles.isNotEmpty) {
          final ttl = normInterval == '15minute'
              ? const Duration(minutes: 2)
              : const Duration(minutes: 15);
          _candleCache[cacheKey] = _CacheEntry(result, DateTime.now().add(ttl));
        }
        return result;
      }

      return StockCandlesResult(
        symbol: normSym,
        exchange: normExch,
        interval: normInterval,
        candles: const [],
        reason: resp.statusCode == 404 ? 'unknown_symbol' : 'provider_error',
      );
    } catch (e) {
      debugPrint('[StockChartService] fetchCandles($normSym, $normInterval) failed: $e');
      return StockCandlesResult(
        symbol: normSym,
        exchange: normExch,
        interval: normInterval,
        candles: const [],
        reason: 'provider_unreachable',
      );
    }
  }

  /// Fetches quarterly XBRL fundamentals from TIDI backend proxy:
  /// `GET /api/stock-chart/fundamentals/<symbol>`
  Future<StockFundamentalsResult> fetchFundamentals(
    String symbol, {
    bool forceRefresh = false,
  }) async {
    final normSym = normalizeChartSymbol(symbol);
    if (normSym.isEmpty || isIndexSymbol(normSym)) {
      return StockFundamentalsResult(
        symbol: normSym,
        quarters: const [],
        reason: 'unknown_symbol',
      );
    }

    if (!forceRefresh) {
      final hit = _fundamentalsCache[normSym];
      if (hit != null && DateTime.now().isBefore(hit.expiresAt)) {
        return hit.value;
      }
    }

    final uri = _buildUri(
      '/api/stock-chart/fundamentals/${Uri.encodeComponent(normSym)}',
    );
    if (uri == null) {
      return StockFundamentalsResult(
        symbol: normSym,
        quarters: const [],
        reason: 'service_unconfigured',
      );
    }

    try {
      final resp = await _httpClient
          .get(uri, headers: await _headersProvider())
          .timeout(const Duration(seconds: 12));

      if (resp.statusCode >= 200 && resp.statusCode < 300) {
        final decoded = jsonDecode(utf8.decode(resp.bodyBytes));
        final map = _unwrapPayload(decoded);
        final rawQuarters = map['quarters'] ?? (decoded is List ? decoded : null);
        final quarters = <XbrlQuarter>[];
        if (rawQuarters is List) {
          for (final item in rawQuarters) {
            if (item is Map) {
              final q = XbrlQuarter.fromJson(Map<String, dynamic>.from(item));
              if (q.periodTo.isNotEmpty) quarters.add(q);
            }
          }
          quarters.sort((a, b) => a.periodTo.compareTo(b.periodTo));
        }
        final ttmEps = _optDouble(map['ttm_eps'] ?? map['ttmEps']);
        final reason = _optStr(map['reason']) ?? (quarters.isEmpty ? 'no_filings' : null);
        final result = StockFundamentalsResult(
          symbol: normSym,
          quarters: quarters,
          ttmEps: ttmEps,
          reason: reason,
        );
        if (quarters.isNotEmpty) {
          _fundamentalsCache[normSym] =
              _CacheEntry(result, DateTime.now().add(const Duration(minutes: 20)));
        }
        return result;
      }

      return StockFundamentalsResult(
        symbol: normSym,
        quarters: const [],
        reason: resp.statusCode == 404 ? 'no_filings' : 'store_unavailable',
      );
    } catch (e) {
      debugPrint('[StockChartService] fetchFundamentals($normSym) failed: $e');
      return StockFundamentalsResult(
        symbol: normSym,
        quarters: const [],
        reason: 'store_unavailable',
      );
    }
  }
}

// =============================================================================
// Parsing Helpers
// =============================================================================

String _normalizeInterval(String interval) {
  final low = interval.trim().toLowerCase();
  if (low == 'week' || low == 'weekly' || low == '1w') return 'week';
  if (low == '15minute' || low == '15m' || low == '15min') return '15minute';
  return 'day';
}

Map<String, dynamic> _unwrapPayload(dynamic decoded) {
  if (decoded is Map) {
    final map = Map<String, dynamic>.from(decoded);
    if (map['data'] is Map &&
        !map.containsKey('candles') &&
        !map.containsKey('quarters')) {
      return Map<String, dynamic>.from(map['data'] as Map);
    }
    return map;
  }
  return const {};
}

List<StockCandle> _parseCandles(dynamic raw, {required bool isIntraday}) {
  if (raw is! List) return const [];
  final out = <StockCandle>[];
  for (final item in raw) {
    StockCandle? c;
    if (item is Map) {
      final m = Map<String, dynamic>.from(item);
      final rawTime = m['time'] ?? m['t'] ?? m['timestamp'] ?? m['date'];
      final o = _optDouble(m['open'] ?? m['o']);
      final h = _optDouble(m['high'] ?? m['h']);
      final l = _optDouble(m['low'] ?? m['l']);
      final cl = _optDouble(m['close'] ?? m['c']);
      final v = _optDouble(m['volume'] ?? m['v']) ?? 0.0;
      if (rawTime != null && o != null && h != null && l != null && cl != null) {
        c = _buildCandle(rawTime, o, h, l, cl, v, isIntraday: isIntraday);
      }
    } else if (item is List && item.length >= 5) {
      final rawTime = item[0];
      final o = _optDouble(item[1]);
      final h = _optDouble(item[2]);
      final l = _optDouble(item[3]);
      final cl = _optDouble(item[4]);
      final v = item.length >= 6 ? (_optDouble(item[5]) ?? 0.0) : 0.0;
      if (rawTime != null && o != null && h != null && l != null && cl != null) {
        c = _buildCandle(rawTime, o, h, l, cl, v, isIntraday: isIntraday);
      }
    }
    if (c != null) out.add(c);
  }

  // Ensure chronological order (ascending by timestampSec or time string)
  out.sort((a, b) {
    if (a.timestampSec != null && b.timestampSec != null) {
      return a.timestampSec!.compareTo(b.timestampSec!);
    }
    return a.time.compareTo(b.time);
  });

  // Deduplicate identical timestamps (keep last)
  final deduped = <StockCandle>[];
  for (final c in out) {
    if (deduped.isNotEmpty && deduped.last.time == c.time) {
      deduped[deduped.length - 1] = c;
    } else {
      deduped.add(c);
    }
  }
  return deduped;
}

StockCandle _buildCandle(
  dynamic rawTime,
  double open,
  double high,
  double low,
  double close,
  double volume, {
  required bool isIntraday,
}) {
  if (rawTime is num) {
    int sec = rawTime.toInt();
    if (sec > 1000000000000) sec = sec ~/ 1000;
    final dt = DateTime.fromMillisecondsSinceEpoch(sec * 1000, isUtc: true);
    final timeStr = isIntraday
        ? _formatIsoDateTime(dt)
        : _formatIsoDate(dt);
    return StockCandle(
      time: timeStr,
      timestampSec: sec,
      open: open,
      high: high,
      low: low,
      close: close,
      volume: volume,
    );
  }
  final s = rawTime.toString().trim();
  final parsed = DateTime.tryParse(s);
  if (parsed != null) {
    // Shift intraday timestamps to IST (+5:30) for display if UTC/offset provided
    if (isIntraday) {
      final ist = parsed.toUtc().add(const Duration(hours: 5, minutes: 30));
      return StockCandle(
        time: _formatIsoDateTime(ist),
        timestampSec: parsed.toUtc().millisecondsSinceEpoch ~/ 1000,
        open: open,
        high: high,
        low: low,
        close: close,
        volume: volume,
      );
    }
    final dateOnly = _formatIsoDate(parsed);
    return StockCandle(
      time: dateOnly,
      timestampSec: DateTime.utc(parsed.year, parsed.month, parsed.day)
              .millisecondsSinceEpoch ~/
          1000,
      open: open,
      high: high,
      low: low,
      close: close,
      volume: volume,
    );
  }
  return StockCandle(
    time: s,
    open: open,
    high: high,
    low: low,
    close: close,
    volume: volume,
  );
}

String _formatIsoDate(DateTime dt) {
  final y = dt.year.toString().padLeft(4, '0');
  final m = dt.month.toString().padLeft(2, '0');
  final d = dt.day.toString().padLeft(2, '0');
  return '$y-$m-$d';
}

String _formatIsoDateTime(DateTime dt) {
  final h = dt.hour.toString().padLeft(2, '0');
  final min = dt.minute.toString().padLeft(2, '0');
  return '${_formatIsoDate(dt)} $h:$min';
}

String _str(dynamic v, [String fallback = '']) {
  if (v == null) return fallback;
  final s = v.toString().trim();
  return s.isEmpty ? fallback : s;
}

String? _optStr(dynamic v) {
  if (v == null) return null;
  final s = v.toString().trim();
  return s.isEmpty ? null : s;
}

double? _optDouble(dynamic v) {
  if (v == null) return null;
  if (v is double) return v.isFinite ? v : null;
  if (v is num) return v.toDouble();
  if (v is String) {
    final parsed = double.tryParse(v.trim());
    return (parsed != null && parsed.isFinite) ? parsed : null;
  }
  return null;
}

bool _boolVal(dynamic v, bool fallback) {
  if (v is bool) return v;
  if (v is num) return v != 0;
  if (v is String) {
    final low = v.trim().toLowerCase();
    if (low == 'true' || low == '1' || low == 'yes') return true;
    if (low == 'false' || low == '0' || low == 'no') return false;
  }
  return fallback;
}
