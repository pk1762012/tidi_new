# Stock Analysis & Technical Indicators Architecture

> **Last updated:** 2026-04-13
> **Covers:** Data pipeline, technical indicator calculations, trend/reversal signals, cron schedules, caching strategy, shared utilities

## Change Log

| Date | Change | Files |
|------|--------|-------|
| 2026-03-31 | Initial doc; fixed deriveTrend (RSI trend-confirming), added reversal_signal, fixed live candle duplication, expanded 180 Rule, extracted shared utils | `utils/market.ts`, `marketData.service.ts`, `nse.service.ts`, `marketDataSync.service.ts`, `intradayWebsocket.service.ts`, `market.job.ts`, `market.types.ts` |
| 2026-04-12 | **FNO stock analysis (180+ stocks) not displaying in app** — two bugs fixed: (1) `MarketPage.preloadStockData()` assigned `stockData` without `setState()`, so the UI never rebuilt and `StockScannerSection` always received empty `[]`; (2) `getCachedStockAnalysis()` (individual stock) was missing `parseResponse: (r) => jsonDecode(r.body)['data']` so `StockDetailsScreen` got `{data: {summary: {...}}}` instead of `{summary: {...}}`. Also added retry-on-tap when preload failed so users can recover without killing the app | `lib/components/home/MarketPage.dart`, `lib/service/ApiService.dart` |

---

## 1. System Overview

```
┌─────────────────────────────────────────────────────────────────┐
│                       DATA SOURCES                               │
│                                                                   │
│  Yahoo Finance (yf2)         NSE India API          PostgreSQL    │
│  ├─ chart() → OHLC history   ├─ getStockIndices()   ├─ dailyStockPrice   │
│  ├─ quote() → live price     ├─ getEquityQuote()    ├─ stockFundamentals │
│  └─ quoteSummary() → funds   └─ getAllIndices()      ├─ nifty50Stock     │
│                                                       ├─ marketHoliday    │
│                                                       └─ stockAnalysisCache│
└──────────────┬──────────────────┬──────────────────┬────────────┘
               │                  │                  │
               ▼                  ▼                  ▼
┌─────────────────────────────────────────────────────────────────┐
│              SHARED UTILITIES (utils/market.ts)                   │
│                                                                   │
│  yahooFinance ──── singleton instance (rate-limit safe)           │
│  CacheManager ──── inflight dedup + TTL cache                     │
│  isMarketHoursSync() ──── weekend + IST time (sync, for TTL)     │
│  isMarketOpen() ──── weekend + holiday + IST time (async)         │
│  withRetry() ──── configurable: rate-limit-only or all-errors     │
│  batchProcess() ──── concurrent Promise.allSettled batching       │
│  todayIST() ──── IST-relative date string for candle dedup        │
└──────────────┬──────────────────────────────────────────────────┘
               │
               ▼
┌─────────────────────────────────────────────────────────────────┐
│              COMPUTATION LAYER (marketData.service.ts)            │
│                                                                   │
│  Technical Indicators:                                            │
│  ├─ calculateRSI() ─── Wilder's smoothed RSI (14-period)         │
│  ├─ calculateMACD() ── EMA(12) - EMA(26), signal = EMA(9)        │
│  ├─ calculateSMA() ─── Simple Moving Average (20/50/100/180/200) │
│  ├─ calculateEMA() ─── Exponential Moving Average (20/50)        │
│  ├─ calculateBollingerBands() ── 20-period, 2 std dev            │
│  ├─ calculatePivotPoints() ──── Classic pivot (H+L+C)/3          │
│  ├─ calculateATR() ──── Average True Range (14-period)            │
│  ├─ calculateFibonacci() ── 38.2% and 61.8% retracement         │
│  └─ detectCandlestickPatterns() ── Doji, Hammer, Engulfing, etc  │
│                                                                   │
│  Signal Derivation:                                               │
│  ├─ deriveTrend() ──── TREND-FOLLOWING composite score            │
│  ├─ deriveReversalSignal() ── MEAN-REVERSION (RSI + patterns)     │
│  └─ deriveVerdict() ── combined verdict for display               │
│                                                                   │
│  Data Pipeline:                                                   │
│  ├─ getHistoricalOHLCFromDB() ── DB → Yahoo fallback              │
│  ├─ appendLiveCandle() ── dedup-safe today's candle append        │
│  ├─ aggregateWeeklyCandles() ── daily → weekly OHLC buckets       │
│  ├─ getFlutterStockAnalysis() ── individual stock endpoint        │
│  └─ getFlutterNifty50Analysis() ── bulk 50-stock endpoint         │
└─────────────────────────────────────────────────────────────────┘
```

---

## 2. Data Flow

### 2.1 Individual Stock Analysis (`GET /api/stock_analysis/:symbol`)

```
Request → getFlutterStockAnalysis(symbol)
  │
  ├─ [parallel] NSE getEquityQuote()     → live price, day OHLC, 52W range
  ├─ [parallel] DB stockFundamentals     → PE, EPS, market cap, sector
  ├─ [parallel] getHistoricalOHLCFromDB  → 500 daily candles from DB
  │              └─ if empty → Yahoo chart(2yr) → write to DB → return
  └─ [parallel] Yahoo quoteSummary()     → analyst targets, financials
  │
  ├─ appendLiveCandle()   ← dedup: checks if DB has today before appending
  ├─ calculateRSI/MACD/SMA/EMA/BB/ATR/Fib/Patterns on extended OHLC
  ├─ deriveTrend()         ← trend-following score
  ├─ deriveReversalSignal() ← mean-reversion (separate from trend)
  └─ deriveVerdict()       ← combined verdict
```

### 2.2 Nifty 50 Bulk Analysis (`GET /api/nifty_50_stock_analysis`)

```
Request → getFlutterNifty50Analysis()
  │
  ├─ NSE getStockIndices('NIFTY 50')  → all 50 stocks live data in 1 call
  ├─ DB nifty50Stock.findMany()       → stock list
  │
  └─ batchProcess(50 stocks, concurrency=10):
       for each stock:
       ├─ getHistoricalOHLCFromDB()   → 500 candles
       ├─ appendLiveCandle()          ← same dedup logic
       ├─ calculateRSI/MACD/SMA/EMA/BB/ATR/Fib/Patterns
       ├─ deriveTrend() + deriveReversalSignal()
       ├─ calculateSMA(180) → 180 Rule
       ├─ aggregateWeeklyCandles() → Weekly RSI
       ├─ Daily 180: today vs yesterday high/low
       └─ Weekly breakout/breakdown
```

---

## 3. Signal Framework

### 3.1 deriveTrend() — Trend-Following

All signals point in the **same direction as momentum**. No contrarian logic.

| Factor | Bullish | Bearish | Weight |
|--------|---------|---------|--------|
| RSI > 70 | +2 | — | Strong upward momentum |
| RSI 60-70 | +1 | — | Moderate bullish momentum |
| RSI 30-40 | — | -1 | Moderate bearish momentum |
| RSI < 30 | — | -2 | Strong downward momentum |
| MACD > Signal | +1 | — | Bullish crossover |
| MACD < Signal | — | -1 | Bearish crossover |
| SMA20 > SMA50 | +1 | — | Short-term trend up |
| SMA20 < SMA50 | — | -1 | Short-term trend down |
| Price > EMA20 | +1 | — | Above short-term average |
| Price < EMA20 | — | -1 | Below short-term average |

**Score mapping:**
- `>= 3` → Strong Bullish
- `>= 1` → Bullish
- `<= -3` → Strong Bearish
- `<= -1` → Bearish
- `0` → Neutral

### 3.2 deriveReversalSignal() — Mean-Reversion (Separate)

This is **intentionally separate** from the trend signal. A stock can be in a bearish trend AND show an oversold reversal opportunity.

| Condition | Signal |
|-----------|--------|
| RSI < 30 + bullish candlestick pattern (Hammer, Morning Star, Bullish Engulfing) or BB% < 5% | `Oversold — Reversal Likely` |
| RSI < 30 (no confirming pattern) | `Oversold` |
| RSI > 70 + bearish pattern (Shooting Star, Evening Star, Bearish Engulfing) or BB% > 95% | `Overbought — Reversal Likely` |
| RSI > 70 (no confirming pattern) | `Overbought` |
| 30 ≤ RSI ≤ 70 | `null` (no reversal signal) |

### 3.3 180 Rule

**Definition:** Price position vs SMA(180), combined with RSI > 50 momentum filter.

| Price vs SMA(180) | RSI vs 50 | Signal |
|-------------------|-----------|--------|
| Above | > 50 | **Bullish** |
| Below | < 50 | **Bearish** |
| Above | < 50 | **Weak Bullish** (price above but momentum fading) |
| Below | > 50 | **Weak Bearish** (price below but momentum recovering) |

This eliminates the previous issue where 8/50 stocks showed no signal.

### 3.4 Daily 180

Compares today's current price vs **yesterday's** high/low:
- `currentPrice > prevDayHigh` → Daily 180 Bullish (breakout above yesterday's range)
- `currentPrice < prevDayLow` → Daily 180 Bearish (breakdown below yesterday's range)

### 3.5 Weekly 180

Compares current price vs **last completed week's** high/low:
- `currentPrice > lastWeekHigh` → Weekly High Breakout
- `currentPrice < lastWeekLow` → Weekly Low Breakdown

---

## 4. Live Candle Handling

### The Problem

The `dailyStockPrice` table is updated by a cron job at 4:30 PM IST (after market close). During market hours (9:15 AM - 3:30 PM), the DB lacks today's candle, making all technical indicators stale by one day.

### The Solution: `appendLiveCandle()`

Before computing any technical indicators, the backend appends today's live price as a synthetic candle:

```typescript
function appendLiveCandle(ohlc, currentPrice, nseOpen, dayHigh, dayLow) {
  const today = todayIST();  // IST-relative to avoid UTC boundary issues
  const lastDate = ohlc.dates[last].toISOString().split('T')[0];

  if (lastDate === today) {
    // DB already has today (cron ran) — UPDATE in-place
    ohlc.closes[last] = currentPrice;
    ohlc.highs[last] = max(ohlc.highs[last], dayHigh);
    ohlc.lows[last] = min(ohlc.lows[last], dayLow);
  } else {
    // No today in DB — APPEND new candle
    ohlc.closes.push(currentPrice);
    ohlc.opens.push(nseOpen);
    ohlc.highs.push(dayHigh);
    ohlc.lows.push(dayLow);
  }
}
```

**Key invariant:** Today's candle appears exactly once, regardless of:
- Whether the daily price cron has run
- Whether the OHLC DB cache (10min TTL) is stale
- What time of day the request arrives

Both `getFlutterStockAnalysis()` and `getFlutterNifty50Analysis()` use the same `appendLiveCandle()` function, ensuring RSI consistency between individual and bulk endpoints.

---

## 5. RSI Implementation

### Algorithm: Wilder's Smoothed RSI (matches TradingView/StockEdge)

```
1. Compute initial avgGain/avgLoss as SMA of first `period` changes
2. For each subsequent bar:
     avgGain = (avgGain × (period-1) + gain) / period
     avgLoss = (avgLoss × (period-1) + loss) / period
3. RS = avgGain / avgLoss
4. RSI = 100 - (100 / (1 + RS))
```

**Data requirement:** 500 daily candles fetched from DB (not just 14+1). The Wilder smoothing formula is recursive — the initial seed (step 1) cascades through all subsequent values. With only 15 data points, the RSI is dominated by the seed and produces different values than TradingView which uses full history.

**Weekly RSI:** Daily candles are aggregated into weekly OHLC buckets via ISO week key (`YYYY-Www`), then RSI(14) is calculated on weekly closes.

### Intraday RSI (intradayWebsocket.service.ts)

Uses a **simple SMA-based RSI** (not Wilder's) — appropriate for 5-minute candles where the smoothing advantage is negligible. This is intentionally a different algorithm.

---

## 6. Cron Schedule

| Job | Schedule (IST) | What it does |
|-----|----------------|--------------|
| Fundamentals refresh | 6:00 AM weekdays | Yahoo quoteSummary → `stockFundamentals` table |
| Pre-market data | 8:00 AM weekdays | Cache pre-market summary + Nifty50 analysis |
| Market data cache | Every 5 min, 9 AM-4 PM | Refresh Nifty50 analysis + index snapshots |
| Daily price append | 4:30 PM weekdays | Yahoo chart → `dailyStockPrice` table (last 30 days upserted) |
| NSE EOD cache | 7:30 PM weekdays | Cache Nifty50 analysis with EOD data |
| Startup backfill | On server start | If DB empty: 2-year history backfill |

All cron jobs check `isMarketOpen()` (weekend + holiday) before running. The holiday check queries `marketHoliday` table.

### Daily Price Append Details

- Fetches last 30 days from Yahoo `chart()` (not just today) to pick up retroactive price adjustments (dividends, splits, bonuses)
- Uses `upsert` (not `createMany`) to update existing rows with adjusted prices
- First run for a symbol fetches 2 years (730 days) for accurate Wilder RSI seeding

---

## 7. Caching Strategy

### In-Memory Cache (CacheManager)

| Data | TTL (market hours) | TTL (off hours) | Key pattern |
|------|-------------------|-----------------|-------------|
| Individual stock analysis | 1 min | 5 min | `flutter_stock:${symbol}` |
| Nifty 50 bulk analysis | 2 min | 2 min | `flutter_nifty50:analysis` |
| OHLC history (DB rows) | 10 min | 10 min | `ohlc:${symbol}` |
| Yahoo quoteSummary | 1 min | 5 min | `quoteSummary:${symbol}` |
| Index quote | 30 sec | 20 min | `index:${symbol}` |
| NSE stock indices | 30 sec | 20 min | `nse:stockIndices:${index}` |
| Pre-market summary | 5 min | 5 min | `flutter_premarket:summary` |

### HTTP Cache (Cache-Control headers)

| Endpoint | max-age | Scope |
|----------|---------|-------|
| `/api/index/quote/:symbol` | 30s | public |
| `/api/option-chain/:symbol` | 30s | public |
| `/api/stock_analysis/:symbol` | 43200 (12h) | public |
| `/api/nifty_50_stock_analysis` | 43200 (12h) | public |
| `/api/news` | 600 (10m) | public |
| `/api/ipo`, `/api/ipo/gmp` | 14400 (4h) | public |
| `/api/branch`, `/api/course`, `/api/market/holiday` | 2592000 (30d) | public |
| `/api/user` | 14400 (4h) | private |

### DB Fallback Cache

`stockAnalysisCache` table stores the last successful JSON response per symbol. When Yahoo/NSE APIs fail, the backend serves from this table. The cached data may be hours old but avoids returning errors to clients.

---

## 8. Shared Utilities (`utils/market.ts`)

Single source of truth — all service files import from here.

| Utility | Previous copies | Notes |
|---------|-----------------|-------|
| `yahooFinance` | 4 (marketData, nse, marketDataSync, intradayWebsocket) | Single instance avoids rate limit fragmentation |
| `CacheManager` | 2 (CacheManager, NSECacheManager) | Identical logic, now one class |
| `isMarketHoursSync()` | 3 (marketData, nse, intradayWebsocket) | Fast sync check for cache TTL |
| `isMarketOpen()` | 1 (market.job) | Async, checks holidays via DB |
| `isMarketHoliday()` | 1 (market.job) | Day-cached DB lookup |
| `withRetry()` | 3 (marketData, nse, marketDataSync) | Configurable: `retryOn: 'rate-limit-only' | 'all-errors'` |
| `batchProcess()` | 2 (marketData, marketDataSync) | Configurable concurrency |
| `todayIST()` | 0 (new) | IST-relative date string for candle dedup |

---

## 9. Error Conditions & Mitigations

| Condition | Impact | Mitigation |
|-----------|--------|------------|
| Yahoo 429 rate limit | Indicators return null | `withRetry` (3 attempts, exponential backoff) + DB cache fallback |
| NSE API down | Live price = 0 for Nifty50 bulk | Falls back to Yahoo `quote()` for individual stocks |
| `appendDailyPrices` cron fails | Indicators 1 day stale | `appendLiveCandle()` adds today's price during market hours |
| Market holiday not in DB | Cron skips (correct), but `isMarketHoursSync` returns true | Only affects cache TTL (shorter TTL on holiday = harmless) |
| Stock newly added to Nifty50 | < 180 data points → SMA180 null → 180 Rule null | Startup backfill fetches 2 years; Yahoo fallback for non-DB stocks |
| Yahoo adjusts prices retroactively | SMA/RSI shift slightly | Daily cron re-fetches last 30 days with `upsert` |
| Concurrent requests for same stock | Duplicate API calls | `CacheManager.getOrFetch()` with inflight deduplication |

---

## 10. Frontend Consumption (Flutter)

### API calls from Flutter app

| Flutter call | Backend endpoint | Cache TTL |
|-------------|-----------------|-----------|
| `getNifty50StockAnalysis()` | `GET ${MARKET_DATA_URL}/nifty_50_stock_analysis` | 12h (CacheService) |
| `getStockAnalysis(symbol)` | `GET ${MARKET_DATA_URL}/stock_analysis/${symbol}.NS` | Per-symbol (CacheService) |
| `getIndexQuote(symbol)` | `GET ${API_URL}/api/index/quote/${symbol}` | 30s |

### Key response fields consumed by Flutter

**StockScannerSection.dart** (Nifty50 scanner):
- `RSI_14` → RSI Overbought (>70) / Oversold (<30) counts
- `Weekly_RSI_14` → Weekly RSI counts
- `Technical_Scans.180_Rule` → 180 Bullish/Bearish counts (`.contains('bull')`)
- `Daily_180_Bullish`, `Daily_180_Bearish` → Daily 180 counts
- `Weekly.Weekly_High_Breakout`, `Weekly.Weekly_Low_Breakdown` → Weekly counts
- `MACD`, `MACD_signal` → MACD Bullish/Bearish
- `SMA_20`, `SMA_50` → SMA crossover
- `Trend` → displayed per stock
- `reversal_signal` → new field, available for display

**StockDetailsScreen.dart** (individual stock):
- `summary.technical_data.RSI_14` → RSI gauge
- `summary.trend_signal` → Trend badge (Bullish/Bearish/Neutral)
- `summary.reversal_signal` → Reversal badge (new)
- `summary.verdict` → Overall verdict
- All SMA/EMA/BB/Pivot values → technical data table
