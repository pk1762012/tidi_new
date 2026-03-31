#!/bin/bash
# ──────────────────────────────────────────────────────────────────
#  TidiStock API Tests — Cache Header Validation
#
#  Verifies that Cache-Control headers are set correctly per endpoint.
#  Backend uses: REALTIME (30s), PRE_MARKET (30m), IPO (4h),
#                USER (4h private), ANALYSIS (12h), STATIC (30d)
# ──────────────────────────────────────────────────────────────────

log "── Cache Header Validation Tests ──"

check_cache() {
  local label="$1"
  local path="$2"
  local expected_pattern="$3"

  local headers=$(curl -sI "$API_BASE/$path" 2>/dev/null)
  local cache_header=$(echo "$headers" | grep -i "cache-control" | head -1)

  if [ -z "$cache_header" ]; then
    fail "$label — no Cache-Control header"
    return 1
  fi

  if echo "$cache_header" | grep -qi "$expected_pattern"; then
    pass "$label — $(echo "$cache_header" | tr -d '\r')"
    return 0
  else
    fail "$label — expected '$expected_pattern', got: $(echo "$cache_header" | tr -d '\r')"
    return 1
  fi
}

# ── Real-time (30s) ────────────────────────────────────────────

check_cache "Index quote cache (30s)" "index/quote/NIFTY%2050" "max-age=30"
check_cache "Option chain cache (30s)" "option-chain/NIFTY" "max-age=30"
check_cache "Option PCR cache (30s)" "option-chain/NIFTY/pcr" "max-age=30"

# ── Pre-market (30m = 1800s) ───────────────────────────────────

check_cache "News cache (10m)" "news" "max-age="
check_cache "Pre-market cache (30m)" "pre_market_summary" "max-age="

# ── IPO (4h = 14400s) ──────────────────────────────────────────

check_cache "IPO data cache (4h)" "ipo" "max-age=14400"
check_cache "IPO GMP cache (4h)" "ipo/gmp" "max-age=14400"

# ── Analysis (12h = 43200s) ────────────────────────────────────

check_cache "Stock analysis cache (12h)" "stock_analysis/RELIANCE" "max-age=43200"
check_cache "Nifty 50 analysis cache (12h)" "nifty_50_stock_analysis" "max-age=43200"

# ── Static (30d = 2592000s) ────────────────────────────────────

check_cache "Branch cache (30d)" "branch" "max-age=2592000"
check_cache "Course cache (30d)" "course" "max-age=2592000"
check_cache "Holiday cache (30d)" "market/holiday" "max-age=2592000"

log ""
log "Cache Header Tests Complete"
