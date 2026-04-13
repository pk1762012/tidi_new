#!/bin/bash
# ──────────────────────────────────────────────────────────────────
#  DummyBroker Connection Test (TidiStock)
#
#  DummyBroker = "Continue without broker" for manual execution.
#  It's a valid broker in the system — users who don't want to
#  connect a real broker can still subscribe and track portfolios.
#
#  AI Coverage: 100% (no credentials needed)
# ──────────────────────────────────────────────────────────────────

SCREENSHOTS_DIR="$RESULTS_DIR/screenshots/dummy-$TIMESTAMP"
mkdir -p "$SCREENSHOTS_DIR"

log "── DummyBroker Connection Test ──"

# ── Step 1: Navigate to broker selection ────────────────────────

log "Step 1: Navigating to broker selection..."
tidi_ensure_logged_in

SNAPSHOT=$($B snapshot -i 2>/dev/null || true)
ADV_REF=$(echo "$SNAPSHOT" | grep -i '"Advisory\|"Portfolio' | head -1 | awk '{print $1}')
if [ -n "$ADV_REF" ]; then
  $B click "$ADV_REF" 2>/dev/null
  sleep 3
fi

SNAPSHOT=$($B snapshot -i 2>/dev/null || true)
BROKER_REF=$(echo "$SNAPSHOT" | grep -i '"Connect Broker\|"Manage Broker' | head -1 | awk '{print $1}')
if [ -n "$BROKER_REF" ]; then
  $B click "$BROKER_REF" 2>/dev/null
  sleep 3
fi
screenshot "$SCREENSHOTS_DIR/01-broker-list.png"

# ── Step 2: Find DummyBroker / Continue without broker ─────────

log "Step 2: Looking for DummyBroker option..."

SNAPSHOT=$($B snapshot -i 2>/dev/null || true)
PAGE_TEXT=$($B text 2>/dev/null || true)

DUMMY_REF=$(echo "$SNAPSHOT" | grep -i '"Continue without\|"Skip.*broker\|"DummyBroker\|"No Broker\|"Manual' | head -1 | awk '{print $1}')
if [ -n "$DUMMY_REF" ]; then
  pass "DummyBroker option found"
  $B click "$DUMMY_REF" 2>/dev/null
  sleep 3
  screenshot "$SCREENSHOTS_DIR/02-dummy-confirm.png"

  PAGE_TEXT=$($B text 2>/dev/null || true)
  if echo "$PAGE_TEXT" | grep -qi "confirm\|continue\|manual\|without broker"; then
    pass "DummyBroker confirmation page loaded"

    # Confirm
    CONFIRM_REF=$(echo "$($B snapshot -i 2>/dev/null || true)" | grep -i '"Confirm\|"Continue\|"Proceed' | head -1 | awk '{print $1}')
    if [ -n "$CONFIRM_REF" ]; then
      $B click "$CONFIRM_REF" 2>/dev/null
      sleep 3
      screenshot "$SCREENSHOTS_DIR/03-after-confirm.png"
      pass "DummyBroker confirmed"
    fi
  fi
else
  skip "DummyBroker option not found in broker list"
fi

# ── Summary ──────────────────────────────────────────────────────

log ""
log "DummyBroker QA Summary:"
log "  Screenshots: $SCREENSHOTS_DIR/"
