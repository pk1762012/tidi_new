import { describe, expect, it } from 'vitest';
import {
  IST_OFFSET_SEC,
  basketLegChartStock,
  buildKeyStats,
  chartableStocks,
  filingMarkers,
  parseInrPrice,
  quarterLabel,
  rsi,
  sma,
  toChartCandles,
} from '../lib/stockChartMath';

const series = (closes) =>
  closes.map((close, i) => ({
    time: `2026-01-${String(i + 1).padStart(2, '0')}`,
    close,
  }));

describe('stockChartMath.js — indicators, filing markers & key stats', () => {
  it('computes sliding-window SMA and returns empty array when candles < period', () => {
    expect(sma(series([1, 2, 3, 4]), 2)).toEqual([
      { time: '2026-01-02', value: 1.5 },
      { time: '2026-01-03', value: 2.5 },
      { time: '2026-01-04', value: 3.5 },
    ]);
    expect(sma(series([1, 2]), 5)).toEqual([]);
    expect(sma(series([1, 2, 3]), 0)).toEqual([]);
  });

  it('computes Wilder RSI(14): 100 on rising series, 0 on falling, 50 on flat', () => {
    const up = rsi(series([...Array(20)].map((_, i) => 10 + i)), 14);
    expect(up[up.length - 1].value).toBe(100);

    const down = rsi(series([...Array(20)].map((_, i) => 50 - i)), 14);
    expect(down[down.length - 1].value).toBe(0);

    const flat = rsi(series([...Array(16)].map(() => 100)), 14);
    expect(flat[flat.length - 1].value).toBe(50);

    expect(rsi(series([1, 2, 3]), 14)).toEqual([]);
  });

  it('formats Indian financial year quarterLabel (Apr–Mar)', () => {
    expect(quarterLabel('2026-06-30')).toBe('Q1 FY27');
    expect(quarterLabel('2026-09-30')).toBe('Q2 FY27');
    expect(quarterLabel('2026-12-31')).toBe('Q3 FY27');
    expect(quarterLabel('2027-03-31')).toBe('Q4 FY27');
    expect(quarterLabel(null)).toBe('');
    expect(quarterLabel('')).toBe('');
  });

  it('shifts intraday numeric epoch candles to IST while leaving daily strings unchanged', () => {
    expect(toChartCandles([{ time: 1000, close: 10 }])[0].time).toBe(1000 + IST_OFFSET_SEC);
    expect(toChartCandles([{ time: '2026-01-02', close: 10 }])[0].time).toBe('2026-01-02');
  });

  it('places filingMarkers on the first daily/weekly bar on or after the filing date', () => {
    const candles = series([1, 1, 1, 1, 1]); // 2026-01-01..05
    const markers = filingMarkers(
      [
        { filed: '2026-01-03T10:00:00', period_to: '2025-12-31' },
        { filed: '2025-10-01', period_to: '2025-09-30' }, // before chart window
        { filed: '2026-02-01', period_to: '2026-03-31' }, // after chart window
      ],
      candles,
    );
    expect(markers).toEqual([{ time: '2026-01-03', label: 'Q3 FY26' }]);
    expect(filingMarkers([{ filed: '2026-01-03' }], [{ time: 5, close: 1 }])).toEqual([]);
  });

  it('builds key stats safely without inventing zeros or P/E for loss-making stocks', () => {
    const stats = buildKeyStats(
      {
        ttm_eps: 40,
        latest: {
          period_to: '2026-09-30',
          revenue: 1e9,
          revenue_yoy_pct: 14.2,
          pat: 2e8,
          pat_yoy_pct: 18.5,
          net_margin_pct: 20,
          filed: '2026-10-25',
          consolidated: true,
        },
      },
      800,
    );
    expect(stats.pe).toBe(20);
    expect(stats.ttmEps).toBe(40);
    expect(stats.quarter).toBe('Q2 FY27');
    expect(stats.revenue).toBe(1e9);
    expect(stats.revenueYoyPct).toBe(14.2);
    expect(stats.pat).toBe(2e8);
    expect(stats.patYoyPct).toBe(18.5);
    expect(stats.netMarginPct).toBe(20);
    expect(stats.filed).toBe('2026-10-25');
    expect(stats.consolidated).toBe(true);

    expect(buildKeyStats({ ttm_eps: -5, latest: {} }, 800).pe).toBeNull();
    expect(buildKeyStats({ ttm_eps: null }, 800).pe).toBeNull();

    const empty = buildKeyStats(null, null);
    expect(empty.revenue).toBeNull();
    expect(empty.quarter).toBeNull();
    expect(empty.consolidated).toBeNull();
  });

  it('filters and deduplicates chartableStocks, stripping series suffixes and dropping indices/F&O', () => {
    expect(
      chartableStocks([
        { symbol: 'RELIANCE-EQ', exchange: 'NSE', lastPrice: 1300 },
        { symbol: 'reliance', exchange: 'NSE' },
        { symbol: 'NIFTY', exchange: 'NSE' },
        { symbol: 'BANKNIFTY', exchange: 'NSE' },
        { symbol: 'TCS', exchange: 'BSE', lastPrice: 'bad' },
        { symbol: 'INFY26JAN1500CE', exchange: 'NFO' },
        { symbol: '' },
      ]),
    ).toEqual([
      { symbol: 'RELIANCE', exchange: 'NSE', lastPrice: 1300 },
      { symbol: 'TCS', exchange: 'BSE', lastPrice: undefined },
    ]);
  });

  it('extracts underlying cash equity via basketLegChartStock', () => {
    expect(basketLegChartStock({ symbol: 'RELIANCE26JAN1300CE', exchange: 'NFO' })).toEqual({
      symbol: 'RELIANCE',
      exchange: 'NSE',
    });
    expect(basketLegChartStock({ Symbol: 'M&M26JANFUT', Exchange: 'NFO' })).toEqual({
      symbol: 'M&M',
      exchange: 'NSE',
    });
    expect(basketLegChartStock({ symbol: 'SENSEX26JAN80000PE', exchange: 'BFO' })).toEqual({
      symbol: 'SENSEX',
      exchange: 'BSE',
    });
    expect(basketLegChartStock({ symbol: 'HDFCBANK', exchange: 'NSE' })).toEqual({
      symbol: 'HDFCBANK',
      exchange: 'NSE',
    });
    expect(basketLegChartStock({})).toBeNull();
  });

  it('parses formatted INR price strings cleanly', () => {
    expect(parseInrPrice('₹1,768')).toBe(1768);
    expect(parseInrPrice('₹3,124.50')).toBe(3124.5);
    expect(parseInrPrice(722)).toBe(722);
    expect(parseInrPrice('—')).toBeUndefined();
    expect(parseInrPrice(null)).toBeUndefined();
  });
});
