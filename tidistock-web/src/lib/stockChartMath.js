/**
 * Pure helpers for the interactive Stock Chart & XBRL Fundamentals drawer.
 *
 * sma() and rsi() are ported from OpenTick's browser engine
 * (https://github.com/RitOnchain/opentick, web/engine.js, MIT licence,
 * © @RitOnchain); the reference clone lives at codes/reference/opentick.
 * Inputs are chart candles {time, close}; outputs are {time, value} points.
 */

export const IST_OFFSET_SEC = 19800;

export function sma(candles, period) {
  const n = candles.length;
  const out = [];
  if (period <= 0 || n < period) return out;
  let sum = 0;
  let i = 0;
  for (; i < period; i += 1) sum += candles[i].close;
  out.push({ time: candles[period - 1].time, value: sum / period });
  for (; i < n; i += 1) {
    sum += candles[i].close - candles[i - period].close;
    out.push({ time: candles[i].time, value: sum / period });
  }
  return out;
}

const rsiValue = (gain, loss) => {
  if (loss === 0) return gain === 0 ? 50 : 100;
  return 100 - 100 / (1 + gain / loss);
};

export function rsi(candles, period = 14) {
  const n = candles.length;
  const out = [];
  if (period <= 0 || n <= period) return out;
  let gains = 0;
  let losses = 0;
  let i = 1;
  for (; i <= period; i += 1) {
    const d = candles[i].close - candles[i - 1].close;
    if (d > 0) gains += d;
    else losses -= d;
  }
  let avgGain = gains / period;
  let avgLoss = losses / period;
  out.push({ time: candles[period].time, value: rsiValue(avgGain, avgLoss) });
  for (; i < n; i += 1) {
    const d = candles[i].close - candles[i - 1].close;
    avgGain = (avgGain * (period - 1) + (d > 0 ? d : 0)) / period;
    avgLoss = (avgLoss * (period - 1) + (d < 0 ? -d : 0)) / period;
    out.push({ time: candles[i].time, value: rsiValue(avgGain, avgLoss) });
  }
  return out;
}

/** "2026-09-30" -> "Q2 FY27" (Indian financial year, April–March). */
export function quarterLabel(isoDate) {
  if (!isoDate) return '';
  const [y, m] = isoDate.split('-').map(Number);
  if (!y || !m) return '';
  const fy = m >= 4 ? y + 1 : y;
  let q = 4;
  if (m >= 4 && m <= 6) q = 1;
  else if (m >= 7 && m <= 9) q = 2;
  else if (m >= 10) q = 3;
  return `Q${q} FY${String(fy).slice(2)}`;
}

/**
 * The chart library draws epoch times in UTC. Shift intraday bars by IST so the
 * axis reads market hours (09:15–15:30). Daily/weekly "YYYY-MM-DD" times pass
 * through unchanged.
 */
export function toChartCandles(candles) {
  return (candles || []).map((c) =>
    typeof c.time === 'number' ? { ...c, time: c.time + IST_OFFSET_SEC } : c,
  );
}

/**
 * One marker per results filing, on the first daily bar on or after the filing
 * date. Only meaningful for daily/weekly bars; intraday returns [].
 */
export function filingMarkers(quarters, candles) {
  const days = (candles || [])
    .map((c) => c.time)
    .filter((t) => typeof t === 'string');
  if (!days.length) return [];
  const markers = [];
  (quarters || []).forEach((q) => {
    const filed = (q.filed || '').slice(0, 10);
    if (!filed || filed < days[0]) return;
    const day = days.find((t) => t >= filed);
    if (day) markers.push({ time: day, label: quarterLabel(q.period_to) });
  });
  return markers;
}

/**
 * Key numbers for the tiles. Every value is null when its inputs are missing,
 * so the UI shows a dash rather than a made-up zero. P/E is shown only for a
 * positive TTM EPS (a loss-making company has no meaningful P/E).
 */
export function buildKeyStats(fundamentals, lastPrice) {
  const latest = fundamentals?.latest || null;
  const ttmEps = Number.isFinite(fundamentals?.ttm_eps) ? fundamentals.ttm_eps : null;
  const price = Number.isFinite(lastPrice) && lastPrice > 0 ? lastPrice : null;
  return {
    pe: ttmEps && ttmEps > 0 && price ? price / ttmEps : null,
    ttmEps,
    quarter: latest ? quarterLabel(latest.period_to) : null,
    revenue: latest?.revenue ?? null,
    revenueYoyPct: latest?.revenue_yoy_pct ?? null,
    pat: latest?.pat ?? null,
    patYoyPct: latest?.pat_yoy_pct ?? null,
    netMarginPct: latest?.net_margin_pct ?? null,
    filed: latest?.filed || null,
    consolidated: latest ? Boolean(latest.consolidated) : null,
  };
}

// Index underlyings have no ISIN, so the chart route cannot price them.
const INDEX_UNDERLYINGS = new Set([
  'NIFTY',
  'NIFTY50',
  'BANKNIFTY',
  'FINNIFTY',
  'MIDCPNIFTY',
  'NIFTYNXT50',
  'SENSEX',
  'BANKEX',
  'SENSEX50',
  'INDIAVIX',
]);

/**
 * The stocks a multi-stock chart view (model portfolio, basket) shows as tabs:
 * cash NSE/BSE stocks only, one tab per symbol (first occurrence wins, order
 * kept), "-EQ"/"-BE" suffixes stripped, index names dropped. Each input item
 * is { symbol, exchange?, lastPrice? }.
 */
export function chartableStocks(items) {
  const seen = new Set();
  const out = [];
  (items || []).forEach((it) => {
    const raw = String(it?.symbol || '').trim().toUpperCase();
    const symbol = raw.replace(/-(EQ|BE|SM|BZ)$/, '');
    if (!symbol || seen.has(symbol) || INDEX_UNDERLYINGS.has(symbol)) return;
    const ex = String(it?.exchange || 'NSE').toUpperCase();
    const exchange = ex === 'BSE' ? 'BSE' : ex === 'NSE' ? 'NSE' : null;
    if (!exchange) return;
    seen.add(symbol);
    const price = Number(it?.lastPrice);
    out.push({
      symbol,
      exchange,
      lastPrice: Number.isFinite(price) && price > 0 ? price : undefined,
    });
  });
  return out;
}

/**
 * The stock a basket leg is about: the cash stock itself, or the underlying
 * of an F&O contract (NFO/BFO "RELIANCE26JAN1300CE" -> NSE RELIANCE).
 * Index underlyings are dropped later by chartableStocks.
 */
export function basketLegChartStock(trade) {
  const symbol = String(trade?.symbol || trade?.Symbol || '').toUpperCase();
  const exchange = String(trade?.exchange || trade?.Exchange || 'NSE').toUpperCase();
  if (!symbol) return null;
  if (exchange === 'NFO' || exchange === 'BFO') {
    const m = symbol.match(/^([A-Z][A-Z0-9&-]*?)\d{2}[A-Z]{3}/);
    if (!m) return null;
    return { symbol: m[1], exchange: exchange === 'BFO' ? 'BSE' : 'NSE' };
  }
  return { symbol, exchange };
}

/**
 * Parse formatted INR price strings like "₹1,768" or numeric values into a
 * positive finite number, or undefined if not parseable.
 */
export function parseInrPrice(val) {
  if (typeof val === 'number') {
    return Number.isFinite(val) && val > 0 ? val : undefined;
  }
  if (typeof val !== 'string') return undefined;
  const cleaned = val.replace(/[₹,\s]/g, '');
  if (!cleaned) return undefined;
  const num = Number(cleaned);
  return Number.isFinite(num) && num > 0 ? num : undefined;
}
