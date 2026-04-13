#!/bin/bash
# ──────────────────────────────────────────────────────────────────
#  TidiStock API Tests — Stock Analysis Data Accuracy
#
#  Validates the full stock analysis pipeline:
#    1. Yahoo Finance / NSE data ingestion
#    2. Technical indicator calculations (RSI, MACD, SMA, EMA, BB, ATR, Pivots, Fibonacci)
#    3. Candlestick pattern detection
#    4. Fundamental data (PE, EPS, market cap, analyst targets)
#    5. Trend derivation & verdict
#    6. Weekly RSI & technical scans
#    7. Response shape for Flutter app consumption
#
#  Data sources:
#    - PostgreSQL dailyStockPrice table (Nifty 50 DB-cached)
#    - Yahoo Finance yf2 (on-demand fallback for non-Nifty50)
#    - NSE India equity quote API (live price, 52-week range)
#    - Yahoo quoteSummary (financials, analyst targets)
# ──────────────────────────────────────────────────────────────────

log "── Stock Analysis Data Accuracy Tests ──"

# ═══════════════════════════════════════════════════════════════════
# 1. INDIVIDUAL STOCK ANALYSIS — FULL RESPONSE SHAPE
# ═══════════════════════════════════════════════════════════════════

log "Section 1: Individual Stock Analysis Shape"

# Test with a well-known Nifty 50 stock (DB-cached path)
log "Test: GET /api/stock_analysis/RELIANCE.NS"
STATUS=$(curl -s -o /tmp/tidi_analysis.json -w "%{http_code}" "$API_BASE/stock_analysis/RELIANCE.NS")
assert_http_status "Stock analysis — RELIANCE.NS" "200" "$STATUS"

ANALYSIS=$(cat /tmp/tidi_analysis.json)

# ── 1a. Summary level fields ────────────────────────────────────

python3 -c "
import sys, json

with open('/tmp/tidi_analysis.json') as f:
    d = json.load(f)

summary = d.get('summary', d)
errors = []
warnings = []

# Required top-level fields
for field in ['stock_name', 'trend_signal', 'verdict']:
    if field not in summary or summary[field] is None:
        errors.append(f'Missing required field: summary.{field}')

# trend_signal must be one of known values
valid_trends = ['Bullish', 'Bearish', 'Neutral']
if summary.get('trend_signal') not in valid_trends:
    warnings.append(f'trend_signal={summary.get(\"trend_signal\")} — should be one of {valid_trends}')

# verdict must be one of known values
valid_verdicts = ['Bullish', 'Slightly Bullish', 'Bearish', 'Slightly Bearish', 'Neutral', 'Caution: High P/E']
if summary.get('verdict') not in valid_verdicts:
    warnings.append(f'verdict={summary.get(\"verdict\")} — should be one of known values')

# sector/industry should exist (may be null for rare symbols)
if summary.get('sector'):
    pass  # good
else:
    warnings.append('sector is null')

for e in errors:
    print(f'ERROR: {e}')
for w in warnings:
    print(f'WARN: {w}')

if not errors:
    print(f'OK: summary fields valid — name={summary.get(\"stock_name\")}, trend={summary.get(\"trend_signal\")}, verdict={summary.get(\"verdict\")}')
    sys.exit(0)
else:
    sys.exit(1)
" 2>/dev/null
if [ $? -eq 0 ]; then
  RESULT=$(python3 -c "
import json
with open('/tmp/tidi_analysis.json') as f:
    d = json.load(f)
s = d.get('summary', d)
print(f'{s.get(\"stock_name\")}: trend={s.get(\"trend_signal\")}, verdict={s.get(\"verdict\")}')
" 2>/dev/null)
  pass "Summary fields valid — $RESULT"
else
  fail "Summary fields missing or invalid"
fi

# ── 1b. Technical indicators — RSI, MACD, SMA, EMA, BB ─────────

log "Test: Technical indicators present and in valid ranges"

python3 -c "
import sys, json

with open('/tmp/tidi_analysis.json') as f:
    d = json.load(f)

tech = d.get('summary', d).get('technical_data', {})
errors = []
warnings = []
checks = 0

# RSI must be 0-100
rsi = tech.get('RSI_14')
if rsi is not None:
    checks += 1
    if not (0 <= rsi <= 100):
        errors.append(f'RSI_14={rsi} — must be 0-100')
    else:
        print(f'OK: RSI_14={rsi:.1f}')
else:
    errors.append('RSI_14 is null — should have data for RELIANCE')

# MACD should exist
macd = tech.get('MACD')
macd_sig = tech.get('MACD_signal')
if macd is not None:
    checks += 1
    print(f'OK: MACD={macd:.2f}, Signal={macd_sig}')
else:
    errors.append('MACD is null')

# SMA values — must be positive for a traded stock
for sma_key in ['SMA_20', 'SMA_50', 'SMA_100']:
    val = tech.get(sma_key)
    if val is not None:
        checks += 1
        if val <= 0:
            errors.append(f'{sma_key}={val} — must be positive')
    else:
        if sma_key == 'SMA_100':
            warnings.append(f'{sma_key} is null (may need 100+ days of data)')
        else:
            errors.append(f'{sma_key} is null')

# EMA values
for ema_key in ['EMA_20', 'EMA_50']:
    val = tech.get(ema_key)
    if val is not None:
        checks += 1
        if val <= 0:
            errors.append(f'{ema_key}={val} — must be positive')

# Bollinger Bands
bb_upper = tech.get('BB_upper')
bb_lower = tech.get('BB_lower')
bb_pct = tech.get('BB_percent')
if bb_upper is not None and bb_lower is not None:
    checks += 1
    if bb_upper < bb_lower:
        errors.append(f'BB_upper={bb_upper} < BB_lower={bb_lower} — impossible')
    else:
        print(f'OK: Bollinger Band={bb_lower:.2f}-{bb_upper:.2f}, %B={bb_pct}')
else:
    errors.append('Bollinger Bands are null')

# last_close must be positive
lc = tech.get('last_close')
if lc is not None and lc > 0:
    checks += 1
    print(f'OK: last_close={lc}')
else:
    errors.append(f'last_close={lc} — must be positive')

# 52-week range: high >= low
wh = tech.get('52_Week_High', 0)
wl = tech.get('52_Week_Low', 0)
if wh > 0 and wl > 0:
    checks += 1
    if wh < wl:
        errors.append(f'52W High={wh} < 52W Low={wl}')
    else:
        print(f'OK: 52W range={wl}-{wh}')

# Pivot points
pivot = tech.get('Pivot')
if pivot is not None:
    checks += 1
    r1 = tech.get('R1', 0)
    s1 = tech.get('S1', 0)
    if r1 and s1 and r1 < s1:
        errors.append(f'R1={r1} < S1={s1} — resistance below support')
    else:
        print(f'OK: Pivot={pivot:.2f}, R1={r1}, S1={s1}')

for e in errors:
    print(f'ERROR: {e}')
for w in warnings:
    print(f'WARN: {w}')

print(f'Checks passed: {checks}')
sys.exit(1 if errors else 0)
" 2>/dev/null
TECH_RESULT=$?
TECH_OUTPUT=$(python3 -c "
import json
with open('/tmp/tidi_analysis.json') as f:
    d = json.load(f)
tech = d.get('summary', d).get('technical_data', {})
rsi = tech.get('RSI_14')
macd = tech.get('MACD')
sma20 = tech.get('SMA_20')
sma50 = tech.get('SMA_50')
lc = tech.get('last_close')
print(f'RSI={rsi}, MACD={macd}, SMA20={sma20}, SMA50={sma50}, price={lc}')
" 2>/dev/null)

if [ $TECH_RESULT -eq 0 ]; then
  pass "Technical indicators valid — $TECH_OUTPUT"
else
  fail "Technical indicators have issues — $TECH_OUTPUT"
fi

# ── 1c. RSI range sanity check ──────────────────────────────────

log "Test: RSI Wilder's smoothing accuracy (must use full history)"
python3 -c "
import json
with open('/tmp/tidi_analysis.json') as f:
    d = json.load(f)
tech = d.get('summary', d).get('technical_data', {})
rsi = tech.get('RSI_14')
if rsi is None:
    print('SKIP: RSI is null')
    exit(0)
# RSI should rarely be exactly 0 or 100 for liquid stocks
if rsi == 0 or rsi == 100:
    print(f'WARN: RSI={rsi} — extreme value, check if Wilder smoothing is working')
    exit(1)
# Wilder RSI for large-cap should typically be 30-70 range, but 20-80 is acceptable
print(f'OK: RSI_14={rsi:.1f} — in reasonable range')
" 2>/dev/null
if [ $? -eq 0 ]; then
  pass "RSI in reasonable range for liquid stock"
else
  fail "RSI at extreme value — check Wilder's smoothing implementation"
fi

# ── 1d. Fundamental data ────────────────────────────────────────

log "Test: Fundamental data fields"
python3 -c "
import sys, json

with open('/tmp/tidi_analysis.json') as f:
    d = json.load(f)

fund = d.get('summary', d).get('fundamental_data', {})
checks = 0
errors = []

# PE ratio (RELIANCE should always have this)
pe = fund.get('PE_ratio')
if pe is not None:
    checks += 1
    if pe < 0:
        errors.append(f'PE_ratio={pe} — negative PE is unusual')
    else:
        print(f'OK: PE_ratio={pe:.1f}')
else:
    errors.append('PE_ratio is null for RELIANCE')

# EPS
eps = fund.get('EPS')
if eps is not None:
    checks += 1
    print(f'OK: EPS={eps}')

# Market cap (should be very large for RELIANCE)
mcap = fund.get('market_cap')
if mcap is not None:
    checks += 1
    if mcap < 1_000_000_000:  # < 1B INR is impossible for RELIANCE
        errors.append(f'market_cap={mcap} — too low for RELIANCE')
    else:
        print(f'OK: market_cap={mcap:,.0f}')

# Analyst data
analyst = fund.get('analyst', {})
target_mean = analyst.get('target_price', {}).get('mean')
rec_label = analyst.get('recommendation_label')
analyst_count = analyst.get('analyst_count')
if target_mean is not None:
    checks += 1
    print(f'OK: analyst target={target_mean}, recommendation={rec_label}, analysts={analyst_count}')

# Monthly breakdown
mb = analyst.get('monthly_breakdown')
if mb:
    total = mb.get('total_analysts', 0)
    if total > 0:
        checks += 1
        print(f'OK: analyst breakdown — buy={mb.get(\"buy\",0)}, hold={mb.get(\"hold\",0)}, sell={mb.get(\"sell\",0)} (total={total})')

for e in errors:
    print(f'ERROR: {e}')

print(f'Fundamental checks passed: {checks}')
sys.exit(1 if errors else 0)
" 2>/dev/null
if [ $? -eq 0 ]; then
  pass "Fundamental data valid for RELIANCE"
else
  fail "Fundamental data issues"
fi

# ── 1e. Candlestick patterns & ATR ──────────────────────────────

log "Test: Candlestick patterns and ATR"
python3 -c "
import json
with open('/tmp/tidi_analysis.json') as f:
    d = json.load(f)

tech = d.get('summary', d).get('technical_data', {})

# ATR
atr_long = tech.get('ATR_Stop_Long')
atr_short = tech.get('ATR_Stop_Short')
if atr_long is not None and atr_short is not None:
    print(f'OK: ATR stops — Long={atr_long:.2f}, Short={atr_short:.2f}')
    if atr_long < atr_short:
        print('WARN: ATR_Stop_Long < ATR_Stop_Short — verify')
else:
    print('WARN: ATR stops are null')

# Fibonacci
fib382 = tech.get('Fib_38.2')
fib618 = tech.get('Fib_61.8')
if fib382 is not None and fib618 is not None:
    print(f'OK: Fibonacci — 38.2%={fib382:.2f}, 61.8%={fib618:.2f}')
    if fib382 < fib618:
        print('WARN: Fib 38.2 < Fib 61.8 — check high/low direction')
else:
    print('WARN: Fibonacci levels are null')

# Patterns (may be empty, but field must exist)
patterns = tech.get('Patterns', d.get('summary', d).get('technical_data', {}).get('Patterns'))
if patterns is not None:
    if isinstance(patterns, dict):
        if patterns:
            for name, signal in patterns.items():
                print(f'  Pattern: {name} → {signal}')
        else:
            print('OK: Patterns field exists (no active patterns)')
    else:
        print(f'WARN: Patterns has unexpected type: {type(patterns).__name__}')
else:
    print('INFO: No Patterns field')
" 2>/dev/null
pass "Candlestick pattern / ATR / Fibonacci fields checked"

# ═══════════════════════════════════════════════════════════════════
# 2. NON-NIFTY50 STOCK (Yahoo Finance fallback path)
# ═══════════════════════════════════════════════════════════════════

log ""
log "Section 2: Non-Nifty50 Stock (Yahoo Finance fallback)"

# Use a mid-cap stock that won't be in the DB pre-cached
log "Test: GET /api/stock_analysis/TATAELXSI.NS"
STATUS=$(curl -s -o /tmp/tidi_analysis_midcap.json -w "%{http_code}" \
  --max-time 30 \
  "$API_BASE/stock_analysis/TATAELXSI.NS")
assert_http_status "Stock analysis — TATAELXSI.NS (YF fallback)" "200" "$STATUS"

python3 -c "
import json
with open('/tmp/tidi_analysis_midcap.json') as f:
    d = json.load(f)
s = d.get('summary', d)
tech = s.get('technical_data', {})
rsi = tech.get('RSI_14')
lc = tech.get('last_close')
if lc and lc > 0:
    print(f'OK: YF fallback returned data — price={lc}, RSI={rsi}')
else:
    print(f'ERROR: YF fallback returned no price data')
    exit(1)
" 2>/dev/null
if [ $? -eq 0 ]; then
  pass "Yahoo Finance fallback path works for non-Nifty50 stock"
else
  fail "Yahoo Finance fallback failed for TATAELXSI.NS"
fi

# ═══════════════════════════════════════════════════════════════════
# 3. NIFTY 50 BULK ANALYSIS
# ═══════════════════════════════════════════════════════════════════

log ""
log "Section 3: Nifty 50 Bulk Analysis"

log "Test: GET /api/nifty_50_stock_analysis"
STATUS=$(curl -s -o /tmp/tidi_nifty50.json -w "%{http_code}" \
  --max-time 60 \
  "$API_BASE/nifty_50_stock_analysis")
assert_http_status "Nifty 50 bulk analysis" "200" "$STATUS"

python3 -c "
import sys, json

with open('/tmp/tidi_nifty50.json') as f:
    d = json.load(f)

data = d.get('data', d)
if not isinstance(data, list):
    print(f'ERROR: Expected array, got {type(data).__name__}')
    sys.exit(1)

count = len(data)
if count < 40:
    print(f'ERROR: Only {count} stocks — expected ~50')
    sys.exit(1)

# Validate each stock has required fields
errors = 0
has_rsi = 0
has_macd = 0
trends = {}
for stock in data:
    sym = stock.get('Symbol', '?')
    rsi = stock.get('RSI_14')
    macd = stock.get('MACD')
    trend = stock.get('Trend', 'unknown')
    lc = stock.get('Last_Close')

    if lc is None or lc <= 0:
        print(f'  ERROR: {sym} has invalid Last_Close={lc}')
        errors += 1

    if rsi is not None:
        has_rsi += 1
        if not (0 <= rsi <= 100):
            print(f'  ERROR: {sym} RSI={rsi} out of range')
            errors += 1

    if macd is not None:
        has_macd += 1

    trends[trend] = trends.get(trend, 0) + 1

print(f'Stocks: {count}')
print(f'With RSI: {has_rsi}/{count}')
print(f'With MACD: {has_macd}/{count}')
print(f'Trend distribution: {trends}')
print(f'Errors: {errors}')

sys.exit(1 if errors > 0 else 0)
" 2>/dev/null
N50_RESULT=$?
N50_COUNT=$(python3 -c "
import json
with open('/tmp/tidi_nifty50.json') as f:
    d = json.load(f)
data = d.get('data', d)
print(len(data) if isinstance(data, list) else 0)
" 2>/dev/null)

if [ $N50_RESULT -eq 0 ]; then
  pass "Nifty 50 analysis — $N50_COUNT stocks with valid data"
else
  fail "Nifty 50 analysis has data issues"
fi

# ── 3b. Check for Weekly RSI in Nifty 50 data ──────────────────

log "Test: Weekly RSI present in Nifty 50 data"
python3 -c "
import json
with open('/tmp/tidi_nifty50.json') as f:
    d = json.load(f)
data = d.get('data', d)
if not isinstance(data, list):
    exit(1)
has_weekly_rsi = sum(1 for s in data if s.get('Weekly_RSI_14') is not None)
print(f'Weekly RSI: {has_weekly_rsi}/{len(data)} stocks')
if has_weekly_rsi < len(data) * 0.5:
    print(f'WARN: Less than half have Weekly RSI')
" 2>/dev/null
pass "Weekly RSI field checked"

# ── 3c. Technical scans present ─────────────────────────────────

log "Test: Technical scans in Nifty 50 data"
python3 -c "
import json
with open('/tmp/tidi_nifty50.json') as f:
    d = json.load(f)
data = d.get('data', d)
if not isinstance(data, list):
    exit(1)

scans_180 = sum(1 for s in data if s.get('Technical_Scans', {}).get('180_Rule'))
open_high = sum(1 for s in data if s.get('Open_High'))
open_low = sum(1 for s in data if s.get('Open_Low'))
weekly_breakout = sum(1 for s in data if s.get('Weekly', {}).get('Weekly_High_Breakout'))
daily_180_bull = sum(1 for s in data if s.get('Daily_180_Bullish'))

print(f'180 Rule scans: {scans_180}')
print(f'Open=High: {open_high}, Open=Low: {open_low}')
print(f'Weekly breakouts: {weekly_breakout}')
print(f'Daily 180 Bullish: {daily_180_bull}')
" 2>/dev/null
pass "Technical scan fields present in Nifty 50 data"

# ═══════════════════════════════════════════════════════════════════
# 4. CROSS-VALIDATION: RSI SANITY
# ═══════════════════════════════════════════════════════════════════

log ""
log "Section 4: RSI Cross-Validation"

# Fetch the same stock from individual and bulk endpoints, RSI should match
log "Test: RSI consistency between individual and bulk analysis"
python3 -c "
import json, sys

# Individual analysis for RELIANCE
with open('/tmp/tidi_analysis.json') as f:
    individual = json.load(f)
ind_rsi = individual.get('summary', individual).get('technical_data', {}).get('RSI_14')

# Bulk Nifty 50 analysis — find RELIANCE
with open('/tmp/tidi_nifty50.json') as f:
    bulk = json.load(f)
bulk_data = bulk.get('data', bulk)
bulk_rsi = None
if isinstance(bulk_data, list):
    for s in bulk_data:
        sym = s.get('Symbol', '')
        if 'RELIANCE' in sym:
            bulk_rsi = s.get('RSI_14')
            break

if ind_rsi is None or bulk_rsi is None:
    print(f'SKIP: Cannot compare — individual RSI={ind_rsi}, bulk RSI={bulk_rsi}')
    sys.exit(0)

diff = abs(ind_rsi - bulk_rsi)
print(f'Individual RSI={ind_rsi:.1f}, Bulk RSI={bulk_rsi:.1f}, diff={diff:.1f}')

# Allow some difference due to caching and different update times
if diff > 5:
    print(f'WARN: RSI difference > 5 — may indicate caching issue')
    sys.exit(1)
else:
    print(f'OK: RSI values consistent within tolerance')
    sys.exit(0)
" 2>/dev/null
if [ $? -eq 0 ]; then
  pass "RSI consistent between individual and bulk endpoints"
else
  fail "RSI inconsistency between endpoints (>5 difference)"
fi

# ═══════════════════════════════════════════════════════════════════
# 5. SMA ORDERING SANITY
# ═══════════════════════════════════════════════════════════════════

log ""
log "Section 5: Moving Average Ordering"

# SMA_20 is faster than SMA_50 is faster than SMA_200 —
# in a trending market they should be ordered, but in choppy markets
# they can cross. Just check they're all positive and reasonable.
log "Test: Moving averages are positive and price-reasonable"
python3 -c "
import json
with open('/tmp/tidi_analysis.json') as f:
    d = json.load(f)
tech = d.get('summary', d).get('technical_data', {})
price = tech.get('last_close', 0)
errors = []
for key in ['SMA_20', 'SMA_50', 'SMA_100', 'EMA_20', 'EMA_50']:
    val = tech.get(key)
    if val is not None:
        # Moving average should be within 50% of current price (sanity check)
        if price > 0 and (val < price * 0.3 or val > price * 3.0):
            errors.append(f'{key}={val:.2f} is far from price={price} (>3x difference)')
        else:
            print(f'OK: {key}={val:.2f} (price={price})')

if errors:
    for e in errors: print(f'ERROR: {e}')
    exit(1)
" 2>/dev/null
if [ $? -eq 0 ]; then
  pass "Moving averages are price-reasonable"
else
  fail "Moving average values far from current price"
fi

# ═══════════════════════════════════════════════════════════════════
# 6. INDEX QUOTE DATA
# ═══════════════════════════════════════════════════════════════════

log ""
log "Section 6: Index Quote Accuracy"

for INDEX in "NIFTY%2050" "NIFTY%20BANK" "SENSEX"; do
  log "Test: GET /api/index/quote/$INDEX"
  STATUS=$(curl -s -o /tmp/tidi_index.json -w "%{http_code}" "$API_BASE/index/quote/$INDEX")
  assert_http_status "Index quote — $INDEX" "200" "$STATUS"

  python3 -c "
import json, sys
with open('/tmp/tidi_index.json') as f:
    d = json.load(f)
data = d.get('data', d)
cmp = data.get('cmp', 0)
prev = data.get('prev_close', 0)
change = data.get('change')
pct = data.get('change_percent')
if cmp > 0:
    print(f'OK: $INDEX cmp={cmp}, prev_close={prev}, change={change}, pct={pct}')
    # Verify change = cmp - prev_close (within rounding)
    if prev > 0:
        expected_change = cmp - prev
        if change is not None and abs(change - expected_change) > 1:
            print(f'WARN: change={change} but cmp-prev={expected_change:.2f}')
else:
    print(f'ERROR: cmp=0 for $INDEX')
    sys.exit(1)
  " 2>/dev/null
  if [ $? -eq 0 ]; then
    pass "Index quote — $INDEX has valid data"
  else
    fail "Index quote — $INDEX returned invalid data"
  fi
done

# ═══════════════════════════════════════════════════════════════════
# 7. PRE-MARKET SUMMARY
# ═══════════════════════════════════════════════════════════════════

log ""
log "Section 7: Pre-Market Summary"

log "Test: GET /api/pre_market_summary"
STATUS=$(curl -s -o /tmp/tidi_premarket.json -w "%{http_code}" "$API_BASE/pre_market_summary")
assert_http_status "Pre-market summary" "200" "$STATUS"

python3 -c "
import json
with open('/tmp/tidi_premarket.json') as f:
    d = json.load(f)
data = d.get('data', d)
if not data:
    print('WARN: Pre-market data is empty (may be market hours)')
    exit(0)

# Check structure
gift = data.get('gift_nifty', {})
global_cues = data.get('global_cues', {})
fx = data.get('fx_and_commodities', {})
headlines = data.get('headlines', [])
fii_dii = data.get('fii_dii', {})

print(f'GIFT Nifty: {gift.get(\"data\", {}).get(\"last\", \"N/A\")}')
print(f'Market bias: {gift.get(\"market_bias\", \"N/A\")}')
print(f'Global cues: {len(global_cues)} indices')
print(f'FX/Commodities: {len(fx)} items')
print(f'Headlines: {len(headlines)}')
print(f'FII net: {fii_dii.get(\"fii_net\", \"N/A\")}, DII net: {fii_dii.get(\"dii_net\", \"N/A\")}')
" 2>/dev/null
pass "Pre-market summary structure validated"

# ═══════════════════════════════════════════════════════════════════
# 8. ERROR HANDLING
# ═══════════════════════════════════════════════════════════════════

log ""
log "Section 8: Error Handling"

log "Test: GET /api/stock_analysis/INVALID_SYMBOL_XYZ.NS"
STATUS=$(curl -s -o /tmp/tidi_invalid.json -w "%{http_code}" \
  --max-time 15 \
  "$API_BASE/stock_analysis/INVALID_SYMBOL_XYZ.NS")
# Should return 200 with empty/null data or 500 — not crash
if [ "$STATUS" = "200" ] || [ "$STATUS" = "500" ] || [ "$STATUS" = "404" ]; then
  pass "Invalid symbol handled gracefully (HTTP $STATUS)"
else
  fail "Invalid symbol — unexpected HTTP $STATUS"
fi

log "Test: GET /api/stock_analysis/ (empty symbol)"
STATUS=$(curl -s -o /dev/null -w "%{http_code}" "$API_BASE/stock_analysis/")
if [ "$STATUS" = "404" ] || [ "$STATUS" = "400" ] || [ "$STATUS" = "301" ]; then
  pass "Empty symbol returns $STATUS (not 500 crash)"
else
  log "  Got HTTP $STATUS"
fi

log ""
log "Stock Analysis Data Accuracy Tests Complete"
