import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:tidistockmobileapp/service/StockChartService.dart';

List<StockCandle> _makeCandles(List<double> closes, {String startDate = '2026-01-01'}) {
  final start = DateTime.utc(
    int.parse(startDate.substring(0, 4)),
    int.parse(startDate.substring(5, 7)),
    int.parse(startDate.substring(8, 10)),
  );
  return List.generate(closes.length, (i) {
    final d = start.add(Duration(days: i));
    final iso =
        '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
    final c = closes[i];
    return StockCandle(
      time: iso,
      timestampSec: d.millisecondsSinceEpoch ~/ 1000,
      open: c - 1,
      high: c + 2,
      low: c - 2,
      close: c,
      volume: 100000 + i * 1000.0,
    );
  });
}

void main() {
  group('chartableStocks & symbol normalization', () {
    test('strips -EQ/-BE/-SM/-BZ/.NS/.BO, drops indices & F&O, deduplicates', () {
      final result = chartableStocks(const [
        StockChartTarget(symbol: 'RELIANCE-EQ', exchange: 'NSE', lastPrice: 2850),
        StockChartTarget(symbol: 'reliance.ns', exchange: 'NSE', lastPrice: 2855),
        StockChartTarget(symbol: 'TCS-BE', exchange: 'NSE'),
        StockChartTarget(symbol: 'INFY-SM', exchange: 'BSE', lastPrice: 1500),
        StockChartTarget(symbol: 'HDFCBANK-BZ', exchange: 'NSE'),
        StockChartTarget(symbol: 'NIFTY', exchange: 'NSE'),
        StockChartTarget(symbol: 'BANKNIFTY', exchange: 'NSE'),
        StockChartTarget(symbol: 'SENSEX', exchange: 'BSE'),
        StockChartTarget(symbol: '^NSEI', exchange: 'NSE'),
        StockChartTarget(symbol: 'RELIANCE', exchange: 'NFO'),
        StockChartTarget(symbol: 'SBIN', exchange: 'NFO'),
        StockChartTarget(symbol: 'ITC.BO', exchange: 'BSE'),
      ]);

      expect(
        result.map((e) => e.symbol).toList(),
        ['RELIANCE', 'TCS', 'INFY', 'HDFCBANK', 'ITC'],
      );
      expect(result[0].exchange, 'NSE');
      expect(result[0].lastPrice, 2850);
      expect(result[2].exchange, 'BSE');
      expect(result[4].exchange, 'BSE');
    });
  });

  group('computeSma', () {
    test('returns empty when candles shorter than period or invalid period', () {
      final candles = _makeCandles([10, 20, 30]);
      expect(computeSma(candles, 4), isEmpty);
      expect(computeSma(candles, 0), isEmpty);
    });

    test('computes exact sliding simple moving average', () {
      final candles = _makeCandles([10, 20, 30, 40, 50]);
      final sma3 = computeSma(candles, 3);
      expect(sma3.length, 3);
      expect(sma3[0].index, 2);
      expect(sma3[0].value, closeTo(20.0, 1e-9));
      expect(sma3[1].index, 3);
      expect(sma3[1].value, closeTo(30.0, 1e-9));
      expect(sma3[2].index, 4);
      expect(sma3[2].value, closeTo(40.0, 1e-9));
    });
  });

  group('computeRsi', () {
    test('returns empty when candles length <= period', () {
      final candles = _makeCandles(List.generate(14, (i) => 100.0 + i));
      expect(computeRsi(candles, 14), isEmpty);
    });

    test('monotonic up gives 100, monotonic down gives 0, flat gives 50', () {
      final up = _makeCandles(List.generate(20, (i) => 100.0 + i * 2));
      final rsiUp = computeRsi(up, 14);
      expect(rsiUp.length, 6);
      expect(rsiUp.first.index, 14);
      expect(rsiUp.last.value, closeTo(100.0, 1e-9));

      final down = _makeCandles(List.generate(20, (i) => 200.0 - i * 2));
      final rsiDown = computeRsi(down, 14);
      expect(rsiDown.last.value, closeTo(0.0, 1e-9));

      final flat = _makeCandles(List.generate(20, (_) => 150.0));
      final rsiFlat = computeRsi(flat, 14);
      expect(rsiFlat.last.value, closeTo(50.0, 1e-9));
    });

    test('matches Wilder RSI(14) smoothing on mixed series', () {
      // Classic Wilder textbook closes
      final closes = [
        44.34, 44.09, 44.15, 43.61, 44.33, 44.83, 45.10, 45.42, 45.84, 46.08,
        45.89, 46.03, 45.61, 46.28, 46.28, 46.00, 46.03, 46.41, 46.22, 45.64,
      ];
      final rsi = computeRsi(_makeCandles(closes), 14);
      expect(rsi.length, closes.length - 14);
      // First point (index 14) is ~70.46, second ~66.25
      expect(rsi[0].value, closeTo(70.46, 0.2));
      expect(rsi[1].value, closeTo(66.25, 0.2));
    });
  });

  group('quarterLabel', () {
    test('maps Indian FY (April–March) quarter end dates accurately', () {
      expect(quarterLabel('2026-06-30'), 'Q1 FY27');
      expect(quarterLabel('2026-09-30'), 'Q2 FY27');
      expect(quarterLabel('2026-12-31'), 'Q3 FY27');
      expect(quarterLabel('2026-03-31'), 'Q4 FY26');
      expect(quarterLabel('2025-03-31'), 'Q4 FY25');
      expect(quarterLabel('2025-04-30'), 'Q1 FY26');
    });
  });

  group('filingMarkers', () {
    test('snaps filing date to first trading candle on or after filed', () {
      // Trading days skipping weekend 2026-05-02 & 2026-05-03
      final candles = [
        const StockCandle(
          time: '2026-05-01',
          open: 100,
          high: 105,
          low: 99,
          close: 104,
          volume: 1000,
        ),
        const StockCandle(
          time: '2026-05-04',
          open: 104,
          high: 110,
          low: 103,
          close: 109,
          volume: 2000,
        ),
        const StockCandle(
          time: '2026-05-05',
          open: 109,
          high: 112,
          low: 108,
          close: 111,
          volume: 1500,
        ),
      ];

      final quarters = [
        // Filed before chart history -> ignored
        const XbrlQuarter(
          periodTo: '2025-12-31',
          filed: '2026-01-20',
          revenue: 100e7,
          pat: 10e7,
          eps: 5,
        ),
        // Filed on Saturday 2026-05-02 -> snaps to Monday 2026-05-04 (index 1)
        const XbrlQuarter(
          periodTo: '2026-03-31',
          filed: '2026-05-02T18:30:00Z',
          revenue: 120e7,
          pat: 15e7,
          eps: 7,
        ),
      ];

      final markers = filingMarkers(candles, quarters);
      expect(markers.length, 1);
      expect(markers.first.candleIndex, 1);
      expect(markers.first.time, '2026-05-04');
      expect(markers.first.quarter, 'Q4 FY26');
      expect(markers.first.label, 'R');
    });
  });

  group('buildKeyStats', () {
    test('computes P/E TTM, EPS TTM, YoY %, Net Margin %, Filing Date & Consolidated', () {
      final quarters = [
        const XbrlQuarter(
          periodTo: '2025-09-30',
          filed: '2025-10-18',
          consolidated: true,
          revenue: 1000e7, // 1000 cr
          pat: 100e7, // 100 cr
          eps: 10.0,
        ),
        const XbrlQuarter(
          periodTo: '2025-12-31',
          filed: '2026-01-20',
          consolidated: true,
          revenue: 1100e7,
          pat: 110e7,
          eps: 11.0,
        ),
        const XbrlQuarter(
          periodTo: '2026-03-31',
          filed: '2026-04-22',
          consolidated: true,
          revenue: 1150e7,
          pat: 115e7,
          eps: 12.0,
        ),
        const XbrlQuarter(
          periodTo: '2026-06-30',
          filed: '2026-07-19',
          consolidated: true,
          revenue: 1200e7,
          pat: 120e7,
          eps: 13.0,
        ),
        const XbrlQuarter(
          periodTo: '2026-09-30',
          filed: '2026-10-16T14:00:00Z',
          consolidated: true,
          revenue: 1250e7, // +25% YoY vs 1000 cr
          pat: 150e7, // +50% YoY vs 100 cr, 12% margin
          eps: 14.0, // TTM EPS = 11 + 12 + 13 + 14 = 50.0
        ),
      ];

      final stats = buildKeyStats(quarters: quarters, lastPrice: 1250.0);
      expect(stats.epsTtm, closeTo(50.0, 1e-9));
      expect(stats.peTtm, closeTo(25.0, 1e-9));
      expect(stats.latestRevenueCr, closeTo(1250.0, 1e-9));
      expect(stats.revenueYoyPct, closeTo(25.0, 1e-9));
      expect(stats.latestPatCr, closeTo(150.0, 1e-9));
      expect(stats.patYoyPct, closeTo(50.0, 1e-9));
      expect(stats.netMarginPct, closeTo(12.0, 1e-9));
      expect(stats.latestQuarterLabel, 'Q2 FY27');
      expect(stats.filingDate, '2026-10-16');
      expect(stats.consolidated, isTrue);
    });

    test('omits P/E (TTM) when TTM EPS is zero or negative', () {
      final lossQuarters = [
        const XbrlQuarter(
          periodTo: '2025-12-31',
          filed: '2026-01-20',
          consolidated: false,
          revenue: 500e7,
          pat: -20e7,
          eps: -2.0,
        ),
        const XbrlQuarter(
          periodTo: '2026-03-31',
          filed: '2026-04-20',
          consolidated: false,
          revenue: 520e7,
          pat: -15e7,
          eps: -1.5,
        ),
        const XbrlQuarter(
          periodTo: '2026-06-30',
          filed: '2026-07-20',
          consolidated: false,
          revenue: 530e7,
          pat: -10e7,
          eps: -1.0,
        ),
        const XbrlQuarter(
          periodTo: '2026-09-30',
          filed: '2026-10-20',
          consolidated: false,
          revenue: 540e7,
          pat: 5e7,
          eps: 0.5,
        ),
      ];

      final stats = buildKeyStats(quarters: lossQuarters, lastPrice: 400.0);
      expect(stats.epsTtm, closeTo(-4.0, 1e-9));
      expect(stats.peTtm, isNull);
      expect(stats.consolidated, isFalse);
    });
  });

  group('StockChartService HTTP proxy client', () {
    test('fetches candles and fundamentals from TIDI proxy routes UTF-8 safely', () async {
      final requests = <Uri>[];
      final client = MockClient((req) async {
        requests.add(req.url);
        if (req.url.path.contains('/api/stock-chart/candles/RELIANCE')) {
          return http.Response.bytes(
            utf8.encode(jsonEncode({
              'candles': [
                {
                  'time': '2026-12-18',
                  'open': 2800,
                  'high': 2850,
                  'low': 2790,
                  'close': 2840,
                  'volume': 1234567,
                },
                {
                  'time': '2026-12-17',
                  'open': 2780,
                  'high': 2810,
                  'low': 2770,
                  'close': 2800,
                  'volume': 987654,
                },
              ],
            })),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }
        if (req.url.path.contains('/api/stock-chart/fundamentals/RELIANCE')) {
          return http.Response.bytes(
            utf8.encode(jsonEncode({
              'quarters': [
                {
                  'period_to': '2026-09-30',
                  'filed': '2026-10-18',
                  'consolidated': true,
                  'revenue': 240000e7,
                  'pat': 19000e7,
                  'eps': 14.5,
                },
              ],
            })),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }
        return http.Response('Not found', 404);
      });

      final service = StockChartService.forTesting(
        httpClient: client,
        baseUrl: 'https://api.tidi.test',
      );

      final candlesRes = await service.fetchCandles(
        'RELIANCE-EQ',
        exchange: 'NSE',
        interval: 'day',
      );
      expect(candlesRes.candles.length, 2);
      // Sorted chronologically ascending
      expect(candlesRes.candles.first.time, '2026-12-17');
      expect(candlesRes.candles.last.close, 2840);
      expect(requests.first.queryParameters['exchange'], 'NSE');
      expect(requests.first.queryParameters['interval'], 'day');

      final fundRes = await service.fetchFundamentals('RELIANCE-EQ');
      expect(fundRes.quarters.length, 1);
      expect(fundRes.quarters.first.periodTo, '2026-09-30');
    });

    test('degrades gracefully with empty list and reason when offline', () async {
      final client = MockClient((_) async => throw Exception('SocketException'));
      final service = StockChartService.forTesting(
        httpClient: client,
        baseUrl: 'https://api.tidi.test',
      );

      final candlesRes = await service.fetchCandles('TCS');
      expect(candlesRes.candles, isEmpty);
      expect(candlesRes.reason, 'provider_unreachable');

      final fundRes = await service.fetchFundamentals('TCS');
      expect(fundRes.quarters, isEmpty);
      expect(fundRes.reason, 'store_unavailable');
    });
  });
}
