#!/bin/bash
# ──────────────────────────────────────────────────────────────────
#  TidiStock — Profile Flow Test
#
#  Tests: Profile tab → view profile → subscription plans → settings
#
#  Prereq: Must be logged in
# ──────────────────────────────────────────────────────────────────

SCREENSHOTS_DIR="$RESULTS_DIR/screenshots/profile-$TIMESTAMP"
mkdir -p "$SCREENSHOTS_DIR"

log "── Profile Flow Test ──"

# ── Step 1: Navigate to Profile tab ─────────────────────────────

log "Step 1: Profile tab..."
tidi_ensure_logged_in

SNAPSHOT=$($B snapshot -i 2>/dev/null || true)
PROF_REF=$(echo "$SNAPSHOT" | grep -i '"Profile"' | head -1 | awk '{print $1}')
if [ -n "$PROF_REF" ]; then
  $B click "$PROF_REF" 2>/dev/null
else
  $B js "
    const items = document.querySelectorAll('[role=\"tab\"], [role=\"button\"], button');
    for (const item of items) {
      if (item.textContent.trim().match(/^Profile$/i)) {
        item.click();
        break;
      }
    }
  " 2>/dev/null || true
fi
sleep 3
screenshot "$SCREENSHOTS_DIR/01-profile.png"

PAGE_TEXT=$($B text 2>/dev/null || true)
if echo "$PAGE_TEXT" | grep -qi "Profile\|Name\|Phone\|Email\|Account"; then
  pass "Profile page loaded"
else
  fail "Profile page did not load"
fi

# ── Step 2: Check profile details ──────────────────────────────

log "Step 2: Profile details..."

if echo "$PAGE_TEXT" | grep -qP '\d{10}'; then
  pass "Phone number visible in profile"
fi

if echo "$PAGE_TEXT" | grep -qi "subscription\|plan\|premium"; then
  pass "Subscription info visible in profile"
fi

# ── Step 3: Subscription plans ─────────────────────────────────

log "Step 3: Subscription plans..."

SNAPSHOT=$($B snapshot -i 2>/dev/null || true)
PLAN_REF=$(echo "$SNAPSHOT" | grep -i '"Subscription\|"Plans\|"Premium' | head -1 | awk '{print $1}')
if [ -n "$PLAN_REF" ]; then
  $B click "$PLAN_REF" 2>/dev/null
  sleep 3
  screenshot "$SCREENSHOTS_DIR/02-plans.png"

  PAGE_TEXT=$($B text 2>/dev/null || true)
  if echo "$PAGE_TEXT" | grep -qi "₹\|plan\|monthly\|yearly\|subscribe"; then
    pass "Subscription plans loaded with pricing"
  fi

  $B js "history.back()" 2>/dev/null || true
  sleep 2
else
  skip "Subscription plans link not found"
fi

# ── Step 4: Support links ──────────────────────────────────────

log "Step 4: Support links..."
PAGE_TEXT=$($B text 2>/dev/null || true)

if echo "$PAGE_TEXT" | grep -qi "support@tidiwealth.in"; then
  pass "Support email visible"
fi

if echo "$PAGE_TEXT" | grep -qi "tidiwealth.in\|website"; then
  pass "Website link visible"
fi

# ── Step 5: Logout presence ────────────────────────────────────

log "Step 5: Logout button..."
SNAPSHOT=$($B snapshot -i 2>/dev/null || true)
LOGOUT_REF=$(echo "$SNAPSHOT" | grep -i '"Logout\|"Sign Out\|"Log Out' | head -1 | awk '{print $1}')
if [ -n "$LOGOUT_REF" ]; then
  pass "Logout button present"
  # Don't actually logout — we need the session for other tests
else
  log "  Logout button not found in current view (may need scroll)"
fi

# ── Summary ──────────────────────────────────────────────────────

log ""
log "Profile Flow Summary:"
log "  Screenshots: $SCREENSHOTS_DIR/"
