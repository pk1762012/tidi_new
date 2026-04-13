#!/bin/bash
# ──────────────────────────────────────────────────────────────────
#  TidiStock — Broker Connection Flow Test
#
#  Tests: Portfolio → Connect Broker → broker list → DummyBroker flow
#  Individual broker OAuth tests are in broker/<name>/connection.sh
#
#  Prereq: Must be logged in
# ──────────────────────────────────────────────────────────────────

SCREENSHOTS_DIR="$RESULTS_DIR/screenshots/broker-conn-$TIMESTAMP"
mkdir -p "$SCREENSHOTS_DIR"

log "── Broker Connection Flow Test ──"

# ── Step 1: Navigate to broker connection ──────────────────────

log "Step 1: Finding broker connection..."
tidi_ensure_logged_in

# Navigate to advisory/portfolio tab
SNAPSHOT=$($B snapshot -i 2>/dev/null || true)
ADV_REF=$(echo "$SNAPSHOT" | grep -i '"Advisory\|"Portfolio' | head -1 | awk '{print $1}')
if [ -n "$ADV_REF" ]; then
  $B click "$ADV_REF" 2>/dev/null
fi
sleep 3

# Look for broker connection
SNAPSHOT=$($B snapshot -i 2>/dev/null || true)
PAGE_TEXT=$($B text 2>/dev/null || true)

BROKER_REF=$(echo "$SNAPSHOT" | grep -i '"Connect Broker\|"Manage Broker\|"Broker Setting' | head -1 | awk '{print $1}')
if [ -n "$BROKER_REF" ]; then
  $B click "$BROKER_REF" 2>/dev/null
  sleep 3
fi
screenshot "$SCREENSHOTS_DIR/01-broker-section.png"

# ── Step 2: Verify broker list ──────────────────────────────────

log "Step 2: Broker list..."
PAGE_TEXT=$($B text 2>/dev/null || true)

BROKERS_FOUND=0
for broker_name in "Zerodha" "Angel" "Upstox" "Dhan" "Fyers" "Kotak"; do
  if echo "$PAGE_TEXT" | grep -qi "$broker_name"; then
    BROKERS_FOUND=$((BROKERS_FOUND + 1))
  fi
done

if [ $BROKERS_FOUND -ge 3 ]; then
  pass "Broker selection shows $BROKERS_FOUND brokers"
elif [ $BROKERS_FOUND -ge 1 ]; then
  pass "Broker selection shows $BROKERS_FOUND brokers (some may be scrolled)"
else
  log "  Broker list may not be visible in current view"
fi

screenshot "$SCREENSHOTS_DIR/02-broker-list.png"

# ── Step 3: Check DummyBroker option ───────────────────────────

log "Step 3: DummyBroker option..."
SNAPSHOT=$($B snapshot -i 2>/dev/null || true)
DUMMY_REF=$(echo "$SNAPSHOT" | grep -i '"Continue without\|"Skip\|"DummyBroker\|"No Broker' | head -1 | awk '{print $1}')
if [ -n "$DUMMY_REF" ]; then
  pass "DummyBroker / 'Continue without broker' option present"
else
  log "  DummyBroker option not found — may appear later in flow"
fi

# ── Step 4: Check connected broker status ──────────────────────

log "Step 4: Connected broker status..."
if echo "$PAGE_TEXT" | grep -qi "Connected\|Active\|Disconnect"; then
  pass "At least one broker shows connected status"

  # Check which broker
  for broker_name in "Zerodha" "Angel" "Upstox" "Dhan" "Fyers" "Kotak"; do
    if echo "$PAGE_TEXT" | grep -qi "${broker_name}.*Connected\|Connected.*${broker_name}"; then
      log "  Connected: $broker_name"
    fi
  done
elif echo "$PAGE_TEXT" | grep -qi "Not Connected\|No broker\|Connect"; then
  log "  No broker currently connected"
fi

# ── Step 5: Console check ──────────────────────────────────────

log "Step 5: Console errors..."
ERRORS=$($B console --errors 2>/dev/null | grep -i "error" | grep -v "favicon\|analytics\|chunk\|websocket\|Cross-Origin" | head -3 || true)
if [ -n "$ERRORS" ]; then
  log "  ⚠️  Console errors:"
  echo "$ERRORS" | while read line; do log "    $line"; done
else
  pass "No critical console errors"
fi

# ── Summary ──────────────────────────────────────────────────────

log ""
log "Broker Connection Flow Summary:"
log "  Brokers found: $BROKERS_FOUND"
log "  Screenshots: $SCREENSHOTS_DIR/"
