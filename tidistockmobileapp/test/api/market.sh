#!/bin/bash
# ──────────────────────────────────────────────────────────────────
#  TidiStock API Tests — Market Data Endpoints
#
#  Tests all public market data endpoints for correctness.
# ──────────────────────────────────────────────────────────────────

log "── Market Data API Tests ──"

# ── Index Quote ─────────────────────────────────────────────────

log "Test: GET /api/index/quote/NIFTY%2050"
STATUS=$(curl -s -o /tmp/tidi_response.json -w "%{http_code}" "$API_BASE/index/quote/NIFTY%2050")
assert_http_status "Index quote — Nifty 50" "200" "$STATUS"

RESPONSE=$(cat /tmp/tidi_response.json)
if echo "$RESPONSE" | python3 -c "import sys,json; d=json.load(sys.stdin); assert d.get('data') or d.get('lastPrice') or d.get('price')" 2>/dev/null; then
  pass "Index quote returns price data"
else
  log "  Response: $(echo "$RESPONSE" | head -c 200)"
fi

# ── Stock Search ────────────────────────────────────────────────

log "Test: GET /api/stock/RELIANCE"
STATUS=$(curl -s -o /tmp/tidi_response.json -w "%{http_code}" "$API_BASE/stock/RELIANCE")
assert_http_status "Stock search — RELIANCE" "200" "$STATUS"

RESPONSE=$(cat /tmp/tidi_response.json)
if echo "$RESPONSE" | python3 -c "
import sys, json
d = json.load(sys.stdin)
data = d if isinstance(d, list) else d.get('data', [])
assert len(data) > 0, 'empty results'
" 2>/dev/null; then
  pass "Stock search returns results for RELIANCE"
fi

# ── ETF Search ──────────────────────────────────────────────────

log "Test: GET /api/etf/NIFTY"
STATUS=$(curl -s -o /tmp/tidi_response.json -w "%{http_code}" "$API_BASE/etf/NIFTY")
assert_http_status "ETF search — NIFTY" "200" "$STATUS"

# ── Stock Analysis ──────────────────────────────────────────────

log "Test: GET /api/stock_analysis/RELIANCE"
STATUS=$(curl -s -o /tmp/tidi_response.json -w "%{http_code}" "$API_BASE/stock_analysis/RELIANCE")
assert_http_status "Stock analysis — RELIANCE" "200" "$STATUS"

RESPONSE=$(cat /tmp/tidi_response.json)
if echo "$RESPONSE" | python3 -c "
import sys, json
d = json.load(sys.stdin)
data = d.get('data', d)
# Check for technical analysis fields
assert any(k in str(data).lower() for k in ['rsi', 'moving', 'technical', 'analysis', 'signal']), 'no analysis data'
" 2>/dev/null; then
  pass "Stock analysis returns technical data"
fi

# ── Nifty 50 Analysis ──────────────────────────────────────────

log "Test: GET /api/nifty_50_stock_analysis"
STATUS=$(curl -s -o /tmp/tidi_response.json -w "%{http_code}" "$API_BASE/nifty_50_stock_analysis")
assert_http_status "Nifty 50 analysis" "200" "$STATUS"

# ── News ────────────────────────────────────────────────────────

log "Test: GET /api/news"
STATUS=$(curl -s -o /tmp/tidi_response.json -w "%{http_code}" "$API_BASE/news")
assert_http_status "News feed" "200" "$STATUS"

# ── Pre-market Summary ──────────────────────────────────────────

log "Test: GET /api/pre_market_summary"
STATUS=$(curl -s -o /tmp/tidi_response.json -w "%{http_code}" "$API_BASE/pre_market_summary")
assert_http_status "Pre-market summary" "200" "$STATUS"

# ── IPO Data ────────────────────────────────────────────────────

log "Test: GET /api/ipo"
STATUS=$(curl -s -o /tmp/tidi_response.json -w "%{http_code}" "$API_BASE/ipo")
assert_http_status "IPO data" "200" "$STATUS"

log "Test: GET /api/ipo/gmp"
STATUS=$(curl -s -o /tmp/tidi_response.json -w "%{http_code}" "$API_BASE/ipo/gmp")
assert_http_status "IPO GMP data" "200" "$STATUS"

# ── Holiday List ────────────────────────────────────────────────

log "Test: GET /api/market/holiday"
STATUS=$(curl -s -o /tmp/tidi_response.json -w "%{http_code}" "$API_BASE/market/holiday")
assert_http_status "Holiday list" "200" "$STATUS"

# ── Option Chain ────────────────────────────────────────────────

log "Test: GET /api/option-chain/NIFTY"
STATUS=$(curl -s -o /tmp/tidi_response.json -w "%{http_code}" "$API_BASE/option-chain/NIFTY")
assert_http_status "Option chain — NIFTY" "200" "$STATUS"

log "Test: GET /api/option-chain/NIFTY/pcr"
STATUS=$(curl -s -o /tmp/tidi_response.json -w "%{http_code}" "$API_BASE/option-chain/NIFTY/pcr")
assert_http_status "Option PCR — NIFTY" "200" "$STATUS"

# ── Portfolio ───────────────────────────────────────────────────

log "Test: GET /api/portfolio"
STATUS=$(curl -s -o /tmp/tidi_response.json -w "%{http_code}" "$API_BASE/portfolio")
assert_http_status "Portfolio (public)" "200" "$STATUS"

# ── Branches & Courses ──────────────────────────────────────────

log "Test: GET /api/branch"
STATUS=$(curl -s -o /tmp/tidi_response.json -w "%{http_code}" "$API_BASE/branch")
assert_http_status "Branches" "200" "$STATUS"

log "Test: GET /api/course"
STATUS=$(curl -s -o /tmp/tidi_response.json -w "%{http_code}" "$API_BASE/course")
assert_http_status "Courses" "200" "$STATUS"

log ""
log "Market Data API Tests Complete"
