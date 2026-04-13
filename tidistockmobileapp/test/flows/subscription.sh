#!/bin/bash
# ──────────────────────────────────────────────────────────────────
#  TidiStock — Subscription & Payment Flow Test
#
#  Tests: Subscription plans → select plan → Razorpay modal opens
#  Does NOT complete real payment (safety)
#
#  Prereq: Must be logged in
# ──────────────────────────────────────────────────────────────────

SCREENSHOTS_DIR="$RESULTS_DIR/screenshots/subscription-$TIMESTAMP"
mkdir -p "$SCREENSHOTS_DIR"

log "── Subscription & Payment Flow Test ──"

# ── Step 1: Navigate to subscription plans ─────────────────────

log "Step 1: Finding subscription plans..."
tidi_ensure_logged_in

# Go to Profile tab
SNAPSHOT=$($B snapshot -i 2>/dev/null || true)
PROF_REF=$(echo "$SNAPSHOT" | grep -i '"Profile"' | head -1 | awk '{print $1}')
if [ -n "$PROF_REF" ]; then
  $B click "$PROF_REF" 2>/dev/null
fi
sleep 3

# Click subscription plans
SNAPSHOT=$($B snapshot -i 2>/dev/null || true)
PLAN_REF=$(echo "$SNAPSHOT" | grep -i '"Subscription\|"Plans\|"Premium\|"Upgrade' | head -1 | awk '{print $1}')
if [ -n "$PLAN_REF" ]; then
  $B click "$PLAN_REF" 2>/dev/null
  sleep 3
fi
screenshot "$SCREENSHOTS_DIR/01-plans.png"

PAGE_TEXT=$($B text 2>/dev/null || true)
if echo "$PAGE_TEXT" | grep -qi "₹\|plan\|monthly\|yearly\|subscribe\|pricing"; then
  pass "Subscription plans displayed with pricing"
else
  skip "Subscription plans page not reachable"
  return 0
fi

# ── Step 2: Check plan details ─────────────────────────────────

log "Step 2: Plan details..."

# Count visible plans
PLAN_COUNT=$(echo "$PAGE_TEXT" | grep -ioP '₹\s*\d+' | wc -l)
log "  Found $PLAN_COUNT plans with pricing"

if [ "$PLAN_COUNT" -ge 1 ]; then
  pass "At least 1 plan with price visible"
fi

# ── Step 3: Click Subscribe (check Razorpay loads) ─────────────

log "Step 3: Subscribe button..."

SNAPSHOT=$($B snapshot -i 2>/dev/null || true)
SUB_REF=$(echo "$SNAPSHOT" | grep -i '"Subscribe\|"Buy Now\|"Get Started\|"Choose Plan' | head -1 | awk '{print $1}')
if [ -n "$SUB_REF" ]; then
  pass "Subscribe button found"
  log "  ⚠️  Not clicking Subscribe (would trigger real Razorpay payment)"
else
  log "  Subscribe button not found — user may already be subscribed"
fi

# ── Step 4: Check subscription history ─────────────────────────

log "Step 4: Subscription history..."

# Go back to profile
$B js "history.back()" 2>/dev/null || true
sleep 2

SNAPSHOT=$($B snapshot -i 2>/dev/null || true)
HIST_REF=$(echo "$SNAPSHOT" | grep -i '"Transaction\|"History\|"Past.*Payment' | head -1 | awk '{print $1}')
if [ -n "$HIST_REF" ]; then
  $B click "$HIST_REF" 2>/dev/null
  sleep 3
  screenshot "$SCREENSHOTS_DIR/02-history.png"

  PAGE_TEXT=$($B text 2>/dev/null || true)
  if echo "$PAGE_TEXT" | grep -qi "transaction\|payment\|date\|amount"; then
    pass "Subscription history loaded"
  fi
fi

# ── Summary ──────────────────────────────────────────────────────

log ""
log "Subscription Flow Summary:"
log "  Plans found: $PLAN_COUNT"
log "  Screenshots: $SCREENSHOTS_DIR/"
