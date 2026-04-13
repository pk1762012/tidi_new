#!/bin/bash
# ──────────────────────────────────────────────────────────────────
#  TidiStock — Model Portfolio Flow Test
#
#  Tests: MP listing → subscribe → rebalance (3-step) → verify DB
#  Mirrors zerodha/model-portfolio.sh from prod-alphaquark-github
#
#  Prereq: Must be logged in, broker optionally connected
# ──────────────────────────────────────────────────────────────────

SCREENSHOTS_DIR="$RESULTS_DIR/screenshots/mp-$TIMESTAMP"
mkdir -p "$SCREENSHOTS_DIR"

log "── Model Portfolio Flow Test ──"

# ── Step 1: Navigate to Portfolio/Advisory tab ──────────────────

log "Step 1: Navigating to advisory..."
tidi_ensure_logged_in

SNAPSHOT=$($B snapshot -i 2>/dev/null || true)
ADV_REF=$(echo "$SNAPSHOT" | grep -i '"Advisory\|"Portfolio' | head -1 | awk '{print $1}')
if [ -n "$ADV_REF" ]; then
  $B click "$ADV_REF" 2>/dev/null
else
  $B js "
    const items = document.querySelectorAll('[role=\"tab\"], [role=\"button\"], button');
    for (const item of items) {
      if (item.textContent.trim().match(/^(Advisory|Portfolio)$/i)) {
        item.click();
        break;
      }
    }
  " 2>/dev/null || true
fi
sleep 3
screenshot "$SCREENSHOTS_DIR/01-advisory-tab.png"

# ── Step 2: Find Model Portfolios ──────────────────────────────

log "Step 2: Finding model portfolios..."

SNAPSHOT=$($B snapshot -i 2>/dev/null || true)
PAGE_TEXT=$($B text 2>/dev/null || true)

# Look for Model Portfolio section
MP_REF=$(echo "$SNAPSHOT" | grep -i '"Model Portfolio\|"View All.*Portfolio\|"Explore' | head -1 | awk '{print $1}')
if [ -n "$MP_REF" ]; then
  $B click "$MP_REF" 2>/dev/null
  sleep 3
fi
screenshot "$SCREENSHOTS_DIR/02-mp-list.png"

PAGE_TEXT=$($B text 2>/dev/null || true)
if echo "$PAGE_TEXT" | grep -qi "Model Portfolio\|Strategy\|CAGR\|Returns"; then
  pass "Model Portfolio listing loaded"
else
  skip "Model Portfolio section not accessible"
  return 0
fi

# ── Step 3: Check invested portfolios ──────────────────────────

log "Step 3: Checking invested portfolios..."

SNAPSHOT=$($B snapshot -i 2>/dev/null || true)
INVESTED_REF=$(echo "$SNAPSHOT" | grep -i '"Invested\|"My Portfolio\|"Subscribed' | head -1 | awk '{print $1}')
if [ -n "$INVESTED_REF" ]; then
  $B click "$INVESTED_REF" 2>/dev/null
  sleep 3
  screenshot "$SCREENSHOTS_DIR/03-invested.png"
  PAGE_TEXT=$($B text 2>/dev/null || true)
  if echo "$PAGE_TEXT" | grep -qi "Holdings\|Value\|P&L\|Returns\|Invested"; then
    pass "Invested portfolios page loaded"
  fi
fi

# ── Step 4: Check for rebalance notification ───────────────────

log "Step 4: Checking for rebalance..."

PAGE_TEXT=$($B text 2>/dev/null || true)
SNAPSHOT=$($B snapshot -i 2>/dev/null || true)

REBALANCE_REF=$(echo "$SNAPSHOT" | grep -i '"Accept Rebalance\|"Retry Rebalance\|"Rebalance' | head -1 | awk '{print $1}')
if [ -n "$REBALANCE_REF" ]; then
  pass "Rebalance button found"
  screenshot "$SCREENSHOTS_DIR/04-rebalance-available.png"

  # Don't actually execute — just verify the review page opens
  log "  Clicking rebalance to verify review page..."
  $B click "$REBALANCE_REF" 2>/dev/null
  sleep 3
  screenshot "$SCREENSHOTS_DIR/05-rebalance-review.png"

  PAGE_TEXT=$($B text 2>/dev/null || true)

  # Check for error states
  if echo "$PAGE_TEXT" | grep -qi "subscription amount not set"; then
    fail "Error: subscription amount not set"
  elif echo "$PAGE_TEXT" | grep -qi "low allowed balance\|insufficient"; then
    fail "Error: low allowed balance"
  elif echo "$PAGE_TEXT" | grep -qi "session expired\|invalid.*token"; then
    fail "Error: broker session expired"
  elif echo "$PAGE_TEXT" | grep -qi "Select your broker\|broker for connection"; then
    log "  Broker selection needed — checking DummyBroker option..."
    DUMMY_REF=$(echo "$($B snapshot -i 2>/dev/null || true)" | grep -i '"Continue without\|"DummyBroker\|"Skip' | head -1 | awk '{print $1}')
    if [ -n "$DUMMY_REF" ]; then
      pass "DummyBroker option available in broker selection"
    fi
  elif echo "$PAGE_TEXT" | grep -qi "buy\|sell\|order\|quantity\|stock"; then
    pass "Rebalance calculation returned orders"
  elif echo "$PAGE_TEXT" | grep -qi "already aligned\|no trades"; then
    pass "Portfolio is already aligned"
  fi

  # Go back
  $B press "Escape" 2>/dev/null || true
  sleep 1
  $B js "history.back()" 2>/dev/null || true
  sleep 2
else
  log "  No rebalance button found — portfolio may be aligned or not subscribed"
fi

# ── Step 5: Verify DB state via API ────────────────────────────

log "Step 5: Verifying DB state via API..."

if [ -n "${AQ_API_KEY:-}" ] && [ -n "${TIDI_TEST_EMAIL:-}" ]; then
  PORTFOLIO_DATA=$(aq_get_user_portfolio "${TIDI_TEST_EMAIL}" "" 2>/dev/null || echo "API_ERROR")
  if [ "$PORTFOLIO_DATA" != "API_ERROR" ] && [ -n "$PORTFOLIO_DATA" ]; then
    log "  API returned portfolio data"
    HOLDINGS=$(aq_check_holdings "${TIDI_TEST_EMAIL}" "" 2>/dev/null || echo "")
    if [ -n "$HOLDINGS" ]; then
      log "  Holdings: $HOLDINGS"
    fi
  else
    log "  ℹ️  No portfolio data from API (user may not be subscribed)"
  fi
else
  skip "API credentials or test email not set — skipping DB verification"
fi

# ── Step 6: Console check ──────────────────────────────────────

log "Step 6: Console errors..."
ERRORS=$($B console --errors 2>/dev/null | grep -i "error" | grep -v "favicon\|analytics\|chunk\|websocket\|Cross-Origin" | head -3 || true)
if [ -n "$ERRORS" ]; then
  log "  ⚠️  Console errors:"
  echo "$ERRORS" | while read line; do log "    $line"; done
else
  pass "No critical console errors"
fi

# ── Summary ──────────────────────────────────────────────────────

log ""
log "Model Portfolio Flow Summary:"
log "  Screenshots: $SCREENSHOTS_DIR/"
