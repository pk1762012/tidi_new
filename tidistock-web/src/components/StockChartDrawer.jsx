import React, { useEffect, useMemo, useRef, useState } from 'react';
import { CandlestickChart, X } from 'lucide-react';
import { useApp } from '../context/AppContext';
import { getStockCandles, getStockFundamentals } from '../lib/api';
import {
  buildKeyStats,
  chartableStocks,
  filingMarkers,
  quarterLabel,
  rsi,
  sma,
  toChartCandles,
} from '../lib/stockChartMath';

/**
 * Interactive Stock Chart & XBRL Fundamentals Drawer.
 * Charts: TradingView Lightweight Charts™ (Apache-2.0); its attribution logo
 * stays visible (licence requirement).
 *
 * The chart library is loaded lazily via dynamic import() only when a chart
 * actually mounts so the initial bundle stays small.
 */

let chartLibPromise = null;
const loadChartLib = () => {
  if (!chartLibPromise) {
    chartLibPromise = import('lightweight-charts').catch((err) => {
      chartLibPromise = null;
      throw err;
    });
  }
  return chartLibPromise;
};

// Mount a chart once the library has loaded; returns the effect cleanup.
const mountChart = (build) => {
  let chart = null;
  let cancelled = false;
  loadChartLib()
    .then((lib) => {
      if (!cancelled) chart = build(lib);
    })
    .catch(() => {});
  return () => {
    cancelled = true;
    if (chart) chart.remove();
  };
};

// Moving-average pair per interval, with the legend label shown above the chart.
const AVERAGES = {
  day: [
    [50, '50-day average'],
    [200, '200-day average'],
  ],
  week: [
    [10, '10-week average'],
    [40, '40-week average'],
  ],
  '15minute': [
    [20, '20-bar average'],
    [50, '50-bar average'],
  ],
};

export const INTERVALS = [
  { id: '15minute', label: '15 min' },
  { id: 'day', label: 'Daily' },
  { id: 'week', label: 'Weekly' },
];

const COLORS = {
  primary: '#0B1221',
  primaryDark: '#1B2A4A',
  profit: '#059669',
  loss: '#DC2626',
  warning: '#D97706',
  info: '#2563EB',
  textMuted: '#64748B',
  textSubtle: '#94A3B8',
  border: '#E2E8F0',
};

const CRORE = 1e7;

const fmt = (n, digits = 0) =>
  n === null || n === undefined || !Number.isFinite(n)
    ? '—'
    : n.toLocaleString('en-IN', {
        maximumFractionDigits: digits,
        minimumFractionDigits: digits,
      });

const pct = (n) =>
  n === null || n === undefined || !Number.isFinite(n)
    ? '—'
    : `${n >= 0 ? '+' : ''}${n.toFixed(1)}%`;

const crore = (n) => (Number.isFinite(n) ? `₹${fmt(n / CRORE)} cr` : '—');

const chartTheme = () => ({
  layout: {
    background: { color: 'transparent' },
    textColor: COLORS.textMuted,
    panes: { separatorColor: COLORS.border },
  },
  grid: {
    vertLines: { color: COLORS.border },
    horzLines: { color: COLORS.border },
  },
  rightPriceScale: { borderColor: COLORS.border },
  leftPriceScale: { borderColor: COLORS.border },
  timeScale: { borderColor: COLORS.border },
});

function PriceChart({ viewModel }) {
  const ref = useRef(null);
  const { candles, averages, rsiPoints, markers, interval } = viewModel;

  useEffect(() => {
    if (!ref.current || !candles.length) return undefined;
    const el = ref.current;
    return mountChart(
      ({
        createChart,
        createSeriesMarkers,
        CandlestickSeries,
        CrosshairMode,
        HistogramSeries,
        LineSeries,
      }) => {
        const theme = chartTheme();
        const chart = createChart(el, {
          autoSize: true,
          ...theme,
          crosshair: { mode: CrosshairMode.Normal },
          timeScale: {
            ...theme.timeScale,
            timeVisible: interval === '15minute',
          },
        });

        const series = chart.addSeries(CandlestickSeries, {
          upColor: COLORS.profit,
          downColor: COLORS.loss,
          wickUpColor: COLORS.profit,
          wickDownColor: COLORS.loss,
          borderVisible: false,
        });
        series.setData(candles);

        const lineColors = [COLORS.warning, COLORS.primaryDark];
        averages.forEach((avg, i) => {
          chart
            .addSeries(LineSeries, {
              color: lineColors[i % lineColors.length],
              lineWidth: 2,
              priceLineVisible: false,
              lastValueVisible: false,
              crosshairMarkerVisible: false,
            })
            .setData(avg.points);
        });

        const volume = chart.addSeries(
          HistogramSeries,
          {
            priceFormat: { type: 'volume' },
            priceLineVisible: false,
            lastValueVisible: false,
          },
          1,
        );
        volume.setData(
          candles.map((c) => ({
            time: c.time,
            value: c.volume,
            color: `${c.close >= c.open ? COLORS.profit : COLORS.loss}66`,
          })),
        );

        const rsiSeries = chart.addSeries(
          LineSeries,
          { color: COLORS.info, lineWidth: 1, priceLineVisible: false },
          2,
        );
        rsiSeries.setData(rsiPoints);
        [70, 30].forEach((level) =>
          rsiSeries.createPriceLine({
            price: level,
            color: COLORS.textSubtle,
            lineStyle: 2,
            lineWidth: 1,
            axisLabelVisible: false,
          }),
        );

        const panes = chart.panes();
        if (panes[1]) panes[1].setHeight(64);
        if (panes[2]) panes[2].setHeight(80);

        if (markers.length && typeof createSeriesMarkers === 'function') {
          createSeriesMarkers(
            series,
            markers.map((m) => ({
              time: m.time,
              position: 'aboveBar',
              color: COLORS.primary,
              shape: 'circle',
              text: 'R',
              size: 1,
            })),
          );
        }

        const visible = interval === 'day' ? 250 : interval === 'week' ? 156 : 75;
        const from = candles[Math.max(0, candles.length - visible)].time;
        chart
          .timeScale()
          .setVisibleRange({ from, to: candles[candles.length - 1].time });
        return chart;
      },
    );
  }, [candles, averages, rsiPoints, markers, interval]);

  return (
    <div
      ref={ref}
      className="h-[400px] w-full"
      data-testid="stock-chart-price"
    />
  );
}

function QuarterChart({ quarters }) {
  const ref = useRef(null);

  useEffect(() => {
    if (!ref.current || !quarters.length) return undefined;
    const el = ref.current;
    return mountChart(({ createChart, HistogramSeries, LineSeries }) => {
      const theme = chartTheme();
      const chart = createChart(el, {
        autoSize: true,
        ...theme,
        leftPriceScale: { ...theme.leftPriceScale, visible: true },
        grid: { ...theme.grid, vertLines: { visible: false } },
        timeScale: {
          ...theme.timeScale,
          tickMarkFormatter: (t) =>
            quarterLabel(
              typeof t === 'string'
                ? t
                : `${t.year}-${String(t.month).padStart(2, '0')}-${String(t.day).padStart(2, '0')}`,
            ),
        },
        localization: { priceFormatter: (v) => fmt(v) },
      });

      const rows = quarters.filter((q) => q.period_to).slice(-16);
      chart
        .addSeries(HistogramSeries, {
          color: `${COLORS.info}80`,
          priceLineVisible: false,
          lastValueVisible: false,
        })
        .setData(
          rows
            .filter((q) => Number.isFinite(q.revenue))
            .map((q) => ({ time: q.period_to, value: q.revenue / CRORE })),
        );

      chart
        .addSeries(LineSeries, {
          color: COLORS.primary,
          lineWidth: 3,
          priceScaleId: 'left',
          pointMarkersVisible: true,
          priceLineVisible: false,
          lastValueVisible: false,
        })
        .setData(
          rows
            .filter((q) => Number.isFinite(q.pat))
            .map((q) => ({ time: q.period_to, value: q.pat / CRORE })),
        );

      chart.timeScale().fitContent();
      return chart;
    });
  }, [quarters]);

  return (
    <div
      ref={ref}
      className="h-[230px] w-full"
      data-testid="stock-chart-quarters"
    />
  );
}

function Tile({ label, value, sub }) {
  return (
    <div className="rounded-xl border border-slate-200 bg-slate-50/70 p-3">
      <div className="text-xs font-medium text-slate-500">{label}</div>
      <div className="mt-0.5 font-mono text-lg font-bold text-navy-900 tabular-nums">
        {value}
      </div>
      {sub ? (
        <div className="mt-0.5 text-[11px] text-slate-500">{sub}</div>
      ) : null}
    </div>
  );
}

function Notice({ children }) {
  return (
    <div className="rounded-xl border border-dashed border-slate-300 bg-slate-50/50 p-4 text-sm text-slate-500">
      {children}
    </div>
  );
}

const candleMessage = (vm) => {
  if (vm.candlesReason === 'offline_unavailable') {
    return 'Live price candles are unavailable in offline preview mode. Connect to the TIDI backend to view historical charts.';
  }
  if (vm.candlesError || vm.candlesReason === 'request_failed') {
    return 'The chart could not be loaded right now. Please try again in a moment.';
  }
  if (vm.candlesReason === 'unknown_symbol') {
    return 'A price chart is not available for this instrument.';
  }
  return 'No price data is available for this period.';
};

const fundamentalsMessage = (vm) => {
  if (vm.fundamentalsReason === 'offline_unavailable') {
    return 'NSE XBRL quarterly results are unavailable in offline preview mode.';
  }
  if (vm.fundamentalsError || vm.fundamentalsReason === 'request_failed') {
    return 'Quarterly results could not be loaded right now.';
  }
  return 'No quarterly results are on file for this company.';
};

function StockChartDrawerContent({
  symbol: singleSymbol,
  exchange: singleExchange = 'NSE',
  lastPrice: singlePrice,
  stocks,
  title,
  onClose,
}) {
  const closeRef = useRef(null);

  const list = useMemo(() => {
    if (Array.isArray(stocks) && stocks.length > 0) {
      const cleaned = chartableStocks(stocks);
      if (cleaned.length > 0) return cleaned;
    }
    return [{ symbol: singleSymbol, exchange: singleExchange, lastPrice: singlePrice }];
  }, [stocks, singleSymbol, singleExchange, singlePrice]);

  const [active, setActive] = useState(0);
  const [interval, setChartInterval] = useState('day');
  const [candleState, setCandleState] = useState({ loading: true, data: null, error: false });
  const [fundState, setFundState] = useState({ loading: true, data: null, error: false });

  // Reset active tab when drawer opens for a new list or symbol
  useEffect(() => {
    setActive(0);
    setChartInterval('day');
  }, [singleSymbol, stocks]);

  const current = list[Math.min(active, list.length - 1)] || {};
  const symbol = current.symbol;
  const exchange = current.exchange || 'NSE';
  const lastPrice = current.lastPrice;

  // Fetch candles whenever symbol, exchange, or interval changes
  useEffect(() => {
    if (!symbol) return undefined;
    let alive = true;
    setCandleState((s) => ({ ...s, loading: true, error: false }));
    getStockCandles(symbol, exchange, interval)
      .then((data) => {
        if (!alive) return;
        setCandleState({ loading: false, data, error: Boolean(data?.error) });
      })
      .catch(() => {
        if (!alive) return;
        setCandleState({ loading: false, data: null, error: true });
      });
    return () => {
      alive = false;
    };
  }, [symbol, exchange, interval]);

  // Fetch XBRL fundamentals whenever symbol changes
  useEffect(() => {
    if (!symbol) return undefined;
    let alive = true;
    setFundState((s) => ({ ...s, loading: true, error: false }));
    getStockFundamentals(symbol)
      .then((data) => {
        if (!alive) return;
        setFundState({ loading: false, data, error: Boolean(data?.error) });
      })
      .catch(() => {
        if (!alive) return;
        setFundState({ loading: false, data: null, error: true });
      });
    return () => {
      alive = false;
    };
  }, [symbol]);

  // Focus management, Escape key, and body scroll lock
  useEffect(() => {
    closeRef.current?.focus();
    const onKey = (e) => {
      if (e.key === 'Escape') onClose?.();
    };
    document.addEventListener('keydown', onKey);
    const overflow = document.body.style.overflow;
    document.body.style.overflow = 'hidden';
    return () => {
      document.removeEventListener('keydown', onKey);
      document.body.style.overflow = overflow;
    };
  }, [onClose]);

  const viewModel = useMemo(() => {
    const raw = candleState.data?.candles || [];
    const candles = toChartCandles(raw);
    const quarters = fundState.data?.quarters || [];
    const last = candles[candles.length - 1];
    const prev = candles[candles.length - 2];
    const price = Number.isFinite(lastPrice) && lastPrice > 0 ? lastPrice : last?.close;
    const changePct = last && prev && prev.close ? (last.close / prev.close - 1) * 100 : null;
    return {
      symbol: candleState.data?.symbol || fundState.data?.symbol || symbol,
      exchange,
      interval,
      intervals: INTERVALS,
      price: Number.isFinite(price) ? price : null,
      changePct: interval === 'day' ? changePct : null,
      candles,
      averages: (AVERAGES[interval] || []).map(([period, label]) => ({
        label,
        points: sma(candles, period),
      })),
      rsiPoints: rsi(candles, 14),
      markers: interval === '15minute' ? [] : filingMarkers(quarters, candles),
      quarters,
      stats: buildKeyStats(fundState.data, price),
      candlesLoading: candleState.loading,
      candlesError: candleState.error,
      candlesReason: candleState.data?.reason || null,
      fundamentalsLoading: fundState.loading,
      fundamentalsError: fundState.error,
      fundamentalsReason: fundState.data?.reason || null,
      tabs: list.length > 1 ? list.map((s, i) => ({ id: String(i), label: s.symbol })) : [],
      activeTab: String(Math.min(active, list.length - 1)),
    };
  }, [candleState, fundState, interval, exchange, symbol, lastPrice, list, active]);

  const selectTab = (id) => {
    const i = Number(id);
    if (!Number.isInteger(i) || i === active) return;
    setCandleState({ loading: true, data: null, error: false });
    setFundState({ loading: true, data: null, error: false });
    setActive(i);
  };

  const { stats } = viewModel;
  const rows = viewModel.quarters.slice(-8).reverse();
  const changeColor = viewModel.changePct >= 0 ? COLORS.profit : COLORS.loss;

  return (
    <div
      className="fixed inset-0 z-[70] flex justify-end"
      data-testid="stock-chart-panel"
    >
      <button
        type="button"
        aria-label="Close chart"
        className="absolute inset-0 cursor-default bg-navy-950/60 backdrop-blur-[2px]"
        onClick={onClose}
        tabIndex={-1}
      />
      <div
        role="dialog"
        aria-modal="true"
        aria-labelledby="stock-chart-title"
        className="relative flex h-full w-full max-w-3xl flex-col overflow-y-auto bg-white shadow-2xl"
      >
        {/* Sticky Header */}
        <div className="sticky top-0 z-10 flex items-center justify-between border-b border-slate-200 bg-white px-4 py-3 sm:px-5">
          <div className="min-w-0">
            {title ? (
              <p className="truncate text-[11px] font-bold uppercase tracking-wider text-trust-700">
                {title}
              </p>
            ) : null}
            <div className="flex min-w-0 flex-wrap items-baseline gap-2">
              <span className="inline-flex items-center gap-1.5">
                <CandlestickChart className="h-4 w-4 shrink-0 text-trust-600" />
                <h2
                  id="stock-chart-title"
                  className="truncate font-mono text-lg font-extrabold text-navy-900"
                >
                  {viewModel.symbol}
                </h2>
              </span>
              <span className="rounded bg-slate-100 px-1.5 py-0.5 text-[11px] font-bold text-slate-600">
                {viewModel.exchange}
              </span>
              {Number.isFinite(viewModel.price) ? (
                <span className="font-mono text-base font-bold text-navy-900 tabular-nums">
                  ₹{fmt(viewModel.price, 2)}
                </span>
              ) : null}
              {Number.isFinite(viewModel.changePct) ? (
                <span
                  className="font-mono text-sm font-bold tabular-nums"
                  style={{ color: changeColor }}
                >
                  {pct(viewModel.changePct)}
                </span>
              ) : null}
            </div>
          </div>
          <button
            ref={closeRef}
            type="button"
            onClick={onClose}
            aria-label="Close chart"
            className="rounded-full p-2 text-slate-500 transition hover:bg-slate-100 hover:text-navy-900"
          >
            <X className="h-5 w-5" />
          </button>
        </div>

        {/* Multi-stock Tabs (Model Portfolios) */}
        {viewModel.tabs.length > 1 ? (
          <div
            role="tablist"
            aria-label="Stocks"
            className="thin-scroll flex gap-1.5 overflow-x-auto border-b border-slate-200 bg-slate-50/70 px-4 py-2 sm:px-5"
            data-testid="stock-chart-tabs"
          >
            {viewModel.tabs.map((tab) => {
              const selected = tab.id === viewModel.activeTab;
              return (
                <button
                  key={tab.id}
                  type="button"
                  role="tab"
                  aria-selected={selected}
                  onClick={() => selectTab(tab.id)}
                  className={`whitespace-nowrap rounded-full px-3 py-1 font-mono text-xs font-bold transition ${
                    selected
                      ? 'bg-navy-900 text-white shadow-sm'
                      : 'bg-white text-slate-700 border border-slate-200 hover:bg-slate-100'
                  }`}
                >
                  {tab.label}
                </button>
              );
            })}
          </div>
        ) : null}

        {/* Drawer Body */}
        <div className="space-y-6 px-4 py-5 sm:px-5">
          {/* Key Numbers Tiles */}
          <section aria-label="Key numbers">
            <div className="mb-2.5 flex flex-wrap items-baseline justify-between gap-1">
              <h3 className="text-sm font-extrabold text-navy-900">Key numbers</h3>
              <span className="text-[11px] text-slate-500">
                From quarterly results filed with NSE
              </span>
            </div>
            {viewModel.fundamentalsLoading ? (
              <Notice>Loading quarterly results…</Notice>
            ) : viewModel.quarters.length ? (
              <div className="grid grid-cols-2 gap-2.5 sm:grid-cols-3">
                <Tile
                  label="P/E (TTM)"
                  value={Number.isFinite(stats.pe) ? `${fmt(stats.pe, 1)}×` : '—'}
                  sub="Price ÷ last 4 quarters' EPS"
                />
                <Tile
                  label="EPS (TTM)"
                  value={Number.isFinite(stats.ttmEps) ? `₹${fmt(stats.ttmEps, 2)}` : '—'}
                  sub="Sum of last 4 quarters"
                />
                <Tile
                  label="Revenue"
                  value={crore(stats.revenue)}
                  sub={`${stats.quarter || ''} · YoY ${pct(stats.revenueYoyPct)}`}
                />
                <Tile
                  label="Net profit"
                  value={crore(stats.pat)}
                  sub={`${stats.quarter || ''} · YoY ${pct(stats.patYoyPct)}`}
                />
                <Tile
                  label="Net margin"
                  value={
                    Number.isFinite(stats.netMarginPct)
                      ? `${stats.netMarginPct.toFixed(1)}%`
                      : '—'
                  }
                  sub={stats.quarter}
                />
                <Tile
                  label="Results filed"
                  value={stats.filed || '—'}
                  sub={
                    stats.consolidated === null
                      ? null
                      : stats.consolidated
                        ? 'Consolidated'
                        : 'Standalone'
                  }
                />
              </div>
            ) : (
              <Notice>{fundamentalsMessage(viewModel)}</Notice>
            )}
          </section>

          {/* Price Chart Section */}
          <section aria-label="Price chart">
            <div className="mb-2 flex flex-wrap items-center justify-between gap-2">
              <h3 className="text-sm font-extrabold text-navy-900">Price</h3>
              <div
                className="flex gap-1"
                role="group"
                aria-label="Chart interval"
              >
                {viewModel.intervals.map((opt) => (
                  <button
                    key={opt.id}
                    type="button"
                    aria-pressed={viewModel.interval === opt.id}
                    onClick={() => setChartInterval(opt.id)}
                    className={`rounded-lg border px-3 py-1 text-xs font-bold transition ${
                      viewModel.interval === opt.id
                        ? 'border-navy-900 bg-navy-900 text-white'
                        : 'border-slate-200 bg-white text-slate-700 hover:bg-slate-50'
                    }`}
                  >
                    {opt.label}
                  </button>
                ))}
              </div>
            </div>

            <div className="mb-2 flex flex-wrap gap-x-4 gap-y-1 text-[11px] text-slate-500">
              {viewModel.averages.map((avg, i) => (
                <span key={avg.label} className="inline-flex items-center gap-1.5">
                  <span
                    className="inline-block h-[3px] w-3 rounded-full"
                    style={{
                      backgroundColor: i === 0 ? COLORS.warning : COLORS.primaryDark,
                    }}
                  />
                  {avg.label}
                </span>
              ))}
              {viewModel.markers.length ? (
                <span>R = quarterly result filed</span>
              ) : null}
              <span>Lower panels: volume, RSI (14)</span>
            </div>

            {viewModel.candlesLoading ? (
              <Notice>Loading chart…</Notice>
            ) : viewModel.candles.length ? (
              <div className="rounded-xl border border-slate-200 bg-white p-2">
                <PriceChart viewModel={viewModel} />
              </div>
            ) : (
              <Notice>{candleMessage(viewModel)}</Notice>
            )}
          </section>

          {/* Quarterly Revenue & PAT Chart + Last 8 Quarters Table */}
          {viewModel.quarters.length ? (
            <section aria-label="Quarterly results">
              <div className="mb-2 flex flex-wrap items-baseline justify-between gap-1">
                <h3 className="text-sm font-extrabold text-navy-900">
                  Quarterly results
                </h3>
                <span className="inline-flex flex-wrap gap-3 text-[11px] text-slate-500">
                  <span className="inline-flex items-center gap-1">
                    <span
                      className="inline-block h-2 w-3"
                      style={{ backgroundColor: `${COLORS.info}80` }}
                    />
                    Revenue (₹ cr, right axis)
                  </span>
                  <span className="inline-flex items-center gap-1">
                    <span
                      className="inline-block h-[3px] w-3"
                      style={{ backgroundColor: COLORS.primary }}
                    />
                    Net profit (₹ cr, left axis)
                  </span>
                </span>
              </div>

              <div className="rounded-xl border border-slate-200 bg-white p-2">
                <QuarterChart quarters={viewModel.quarters} />
              </div>

              <div className="mt-3 overflow-x-auto rounded-xl border border-slate-200">
                <table className="w-full text-xs">
                  <thead className="bg-slate-50">
                    <tr className="text-slate-500">
                      {[
                        'Quarter',
                        'Revenue (₹ cr)',
                        'YoY',
                        'Net profit (₹ cr)',
                        'YoY',
                        'Margin',
                        'EPS (₹)',
                        'Filed',
                      ].map((h, i) => (
                        <th
                          key={`${h}-${i}`}
                          className={`whitespace-nowrap border-b border-slate-200 px-2.5 py-2 font-bold ${
                            i ? 'text-right' : 'text-left'
                          }`}
                        >
                          {h}
                        </th>
                      ))}
                    </tr>
                  </thead>
                  <tbody className="divide-y divide-slate-100 text-slate-900">
                    {rows.map((r) => (
                      <tr key={r.period_to} className="hover:bg-slate-50/70">
                        <td className="whitespace-nowrap px-2.5 py-2 font-semibold text-navy-900">
                          {quarterLabel(r.period_to)}
                        </td>
                        <td className="whitespace-nowrap px-2.5 py-2 text-right font-mono tabular-nums">
                          {Number.isFinite(r.revenue) ? fmt(r.revenue / CRORE) : '—'}
                        </td>
                        <td className="whitespace-nowrap px-2.5 py-2 text-right font-mono tabular-nums">
                          {pct(r.revenue_yoy_pct)}
                        </td>
                        <td className="whitespace-nowrap px-2.5 py-2 text-right font-mono tabular-nums">
                          {Number.isFinite(r.pat) ? fmt(r.pat / CRORE) : '—'}
                        </td>
                        <td className="whitespace-nowrap px-2.5 py-2 text-right font-mono tabular-nums">
                          {pct(r.pat_yoy_pct)}
                        </td>
                        <td className="whitespace-nowrap px-2.5 py-2 text-right font-mono tabular-nums">
                          {Number.isFinite(r.net_margin_pct)
                            ? `${r.net_margin_pct.toFixed(1)}%`
                            : '—'}
                        </td>
                        <td className="whitespace-nowrap px-2.5 py-2 text-right font-mono tabular-nums">
                          {fmt(r.eps, 2)}
                        </td>
                        <td className="whitespace-nowrap px-2.5 py-2 text-right font-mono text-slate-500 tabular-nums">
                          {(r.filed || '').slice(0, 10)}
                        </td>
                      </tr>
                    ))}
                  </tbody>
                </table>
              </div>
            </section>
          ) : null}

          <p className="border-t border-slate-100 pt-3 text-[11px] leading-relaxed text-slate-500">
            For information only, not a recommendation.
          </p>
        </div>
      </div>
    </div>
  );
}

export default function StockChartDrawer() {
  const { stockChartModal, closeStockChart } = useApp();
  if (!stockChartModal?.open) return null;

  return (
    <StockChartDrawerContent
      symbol={stockChartModal.symbol}
      exchange={stockChartModal.exchange}
      lastPrice={stockChartModal.lastPrice}
      stocks={stockChartModal.stocks}
      title={stockChartModal.title}
      onClose={closeStockChart}
    />
  );
}
