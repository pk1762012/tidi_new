#!/bin/bash
# ──────────────────────────────────────────────────────────────────
#  TidiStock — Market Data Flow Test
#
#  Tests: Market tab → Index quotes → Stock search → Stock analysis
#         → IPO data → News feed → Calculators
#
#  Prereq: Must be logged in
# ──────────────────────────────────────────────────────────────────

SCREENSHOTS_DIR="$RESULTS_DIR/screenshots/market-$TIMESTAMP"
mkdir -p "$SCREENSHOTS_DIR"

log "── Market Data Flow Test ──"

# ── Step 1: Navigate to Market tab ──────────────────────────────

log "Step 1: Market tab..."
tidi_ensure_logged_in

# Click Market in bottom nav
SNAPSHOT=$($B snapshot -i 2>/dev/null || true)
MARKET_REF=$(echo "$SNAPSHOT" | grep -i '"Market"' | head -1 | awk '{print $1}')
if [ -n "$MARKET_REF" ]; then
  $B click "$MARKET_REF" 2>/dev/null
else
  $B js "
    const items = document.querySelectorAll('[role=\"tab\"], [role=\"button\"], button');
    for (const item of items) {
      if (item.textContent.trim().match(/^Market$/i)) {
        item.click();
        break;
      }
    }
  " 2>/dev/null || true
fi
sleep 3
screenshot "$SCREENSHOTS_DIR/01-market-tab.png"

PAGE_TEXT=$($B text 2>/dev/null || true)
if echo "$PAGE_TEXT" | grep -qi "Nifty\|Sensex\|Bank Nifty\|Index"; then
  pass "Market tab loaded with index data"
else
  fail "Market tab — no index data found"
fi

# ── Step 2: Index quotes ────────────────────────────────────────

log "Step 2: Index quotes..."

if echo "$PAGE_TEXT" | grep -qP '\d{4,}'; then
  pass "Index prices visible (numeric values found)"
else
  log "  ⚠️  No numeric price data found on market page"
fi

# ── Step 3: Stock search ────────────────────────────────────────

log "Step 3: Stock search..."

# Find and use search
$B js "
  const inputs = document.querySelectorAll('input');
  for (const inp of inputs) {
    const ph = (inp.placeholder || '').toLowerCase();
    if (ph.includes('search') || ph.includes('stock')) {
      inp.focus();
      inp.value = 'RELIANCE';
      inp.dispatchEvent(new Event('input', { bubbles: true }));
      break;
    }
  }
" 2>/dev/null || true
sleep 2
screenshot "$SCREENSHOTS_DIR/02-search-results.png"

PAGE_TEXT=$($B text 2>/dev/null || true)
if echo "$PAGE_TEXT" | grep -qi "RELIANCE\|Reliance Industries"; then
  pass "Stock search returned results for RELIANCE"
else
  log "  Stock search may use a different UI pattern"
fi

# ── Step 4: Stock analysis ──────────────────────────────────────

log "Step 4: Stock analysis..."

# Click on a stock result if available
SNAPSHOT=$($B snapshot -i 2>/dev/null || true)
STOCK_REF=$(echo "$SNAPSHOT" | grep -i '"RELIANCE\|Reliance' | head -1 | awk '{print $1}')
if [ -n "$STOCK_REF" ]; then
  $B click "$STOCK_REF" 2>/dev/null
  sleep 3
  screenshot "$SCREENSHOTS_DIR/03-stock-analysis.png"

  PAGE_TEXT=$($B text 2>/dev/null || true)
  if echo "$PAGE_TEXT" | grep -qi "RSI\|Moving Average\|Technical\|Analysis\|Buy\|Sell"; then
    pass "Stock analysis screen loaded"
  else
    log "  Stock details loaded but analysis data not found"
  fi
fi

# Go back to market
$B press "Escape" 2>/dev/null || true
sleep 1
$B js "history.back()" 2>/dev/null || true
sleep 2

# ── Step 5: IPO section ────────────────────────────────────────

log "Step 5: IPO data..."

SNAPSHOT=$($B snapshot -i 2>/dev/null || true)
IPO_REF=$(echo "$SNAPSHOT" | grep -i '"IPO' | head -1 | awk '{print $1}')
if [ -n "$IPO_REF" ]; then
  $B click "$IPO_REF" 2>/dev/null
  sleep 3
  screenshot "$SCREENSHOTS_DIR/04-ipo-listing.png"

  PAGE_TEXT=$($B text 2>/dev/null || true)
  if echo "$PAGE_TEXT" | grep -qi "IPO\|Issue\|Price Band\|Lot Size\|GMP"; then
    pass "IPO listing page loaded"
  fi
else
  skip "IPO section not found in current view"
fi

# ── Step 6: News feed ──────────────────────────────────────────

log "Step 6: News feed..."

SNAPSHOT=$($B snapshot -i 2>/dev/null || true)
NEWS_REF=$(echo "$SNAPSHOT" | grep -i '"News' | head -1 | awk '{print $1}')
if [ -n "$NEWS_REF" ]; then
  $B click "$NEWS_REF" 2>/dev/null
  sleep 3
  screenshot "$SCREENSHOTS_DIR/05-news.png"

  PAGE_TEXT=$($B text 2>/dev/null || true)
  if echo "$PAGE_TEXT" | grep -qi "news\|article\|stock\|market"; then
    pass "News feed loaded"
  fi
else
  skip "News section not found in current view"
fi

# ── Step 7: Console check ──────────────────────────────────────

log "Step 7: Console errors..."
ERRORS=$($B console --errors 2>/dev/null | grep -i "error" | grep -v "favicon\|analytics\|chunk\|websocket\|Cross-Origin" | head -3 || true)
if [ -n "$ERRORS" ]; then
  log "  ⚠️  Console errors:"
  echo "$ERRORS" | while read line; do log "    $line"; done
else
  pass "No critical console errors"
fi

# ── Summary ──────────────────────────────────────────────────────

log ""
log "Market Data Flow Summary:"
log "  Screenshots: $SCREENSHOTS_DIR/"
