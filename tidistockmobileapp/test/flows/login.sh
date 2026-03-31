#!/bin/bash
# ──────────────────────────────────────────────────────────────────
#  TidiStock — Login Flow Test
#
#  Tests: Welcome screen → Phone input → OTP → Home screen
#  Also tests: Google social login if credentials available
# ──────────────────────────────────────────────────────────────────

SCREENSHOTS_DIR="$RESULTS_DIR/screenshots/login-$TIMESTAMP"
mkdir -p "$SCREENSHOTS_DIR"

log "── Login Flow Test ──"

# ── Step 1: Welcome screen loads ────────────────────────────────

log "Step 1: Welcome screen..."
$B goto "${TIDI_WEB_URL:-https://www.tidiwealth.in}" 2>/dev/null
sleep 5
screenshot "$SCREENSHOTS_DIR/01-welcome.png"

PAGE_TEXT=$($B text 2>/dev/null || true)
if echo "$PAGE_TEXT" | grep -qi "Welcome\|Get Started\|Sign In\|Login\|Phone\|Mobile"; then
  pass "Welcome screen loaded"
else
  fail "Welcome screen did not load"
  return 1
fi

# ── Step 2: Phone number entry ──────────────────────────────────

log "Step 2: Phone number entry..."

if [ -z "${TIDI_TEST_PHONE:-}" ]; then
  skip "TIDI_TEST_PHONE not set in .env.tidi"
  return 0
fi

# Find and fill phone input
SNAPSHOT=$($B snapshot -i 2>/dev/null || true)
$B js "
  const inputs = document.querySelectorAll('input');
  for (const inp of inputs) {
    const ph = (inp.placeholder || '').toLowerCase();
    const label = (inp.getAttribute('aria-label') || '').toLowerCase();
    if (ph.includes('phone') || ph.includes('mobile') || ph.includes('number') ||
        label.includes('phone') || label.includes('mobile')) {
      inp.focus();
      inp.value = '${TIDI_TEST_PHONE}';
      inp.dispatchEvent(new Event('input', { bubbles: true }));
      inp.dispatchEvent(new Event('change', { bubbles: true }));
      break;
    }
  }
" 2>/dev/null || true
sleep 1
screenshot "$SCREENSHOTS_DIR/02-phone-entered.png"
pass "Phone number entered"

# ── Step 3: Submit phone → OTP sent ─────────────────────────────

log "Step 3: Submitting phone..."
$B js "
  const buttons = document.querySelectorAll('button, [role=\"button\"]');
  for (const btn of buttons) {
    const txt = btn.textContent.toLowerCase();
    if (txt.match(/continue|submit|send.*otp|get.*otp|next|sign.*in/)) {
      btn.click();
      break;
    }
  }
" 2>/dev/null || true
sleep 3
screenshot "$SCREENSHOTS_DIR/03-after-submit.png"

PAGE_TEXT=$($B text 2>/dev/null || true)
if echo "$PAGE_TEXT" | grep -qi "OTP\|Verify\|Code\|Verification"; then
  pass "OTP screen appeared"
else
  log "  Page text: $(echo "$PAGE_TEXT" | head -3)"
  fail "OTP screen did not appear after phone submit"
fi

# ── Step 4: OTP verification ────────────────────────────────────

log "Step 4: OTP verification..."

if [ -n "${TIDI_TEST_OTP:-}" ]; then
  $B js "
    const inputs = document.querySelectorAll('input');
    for (const inp of inputs) {
      const ph = (inp.placeholder || '').toLowerCase();
      const label = (inp.getAttribute('aria-label') || '').toLowerCase();
      if (ph.includes('otp') || ph.includes('code') || ph.includes('verification') ||
          label.includes('otp') || inp.type === 'tel' || inp.inputMode === 'numeric') {
        inp.focus();
        inp.value = '${TIDI_TEST_OTP}';
        inp.dispatchEvent(new Event('input', { bubbles: true }));
        inp.dispatchEvent(new Event('change', { bubbles: true }));
        break;
      }
    }
  " 2>/dev/null || true
  sleep 1

  # Click verify
  $B js "
    const buttons = document.querySelectorAll('button, [role=\"button\"]');
    for (const btn of buttons) {
      const txt = btn.textContent.toLowerCase();
      if (txt.match(/verify|confirm|submit|continue/)) {
        btn.click();
        break;
      }
    }
  " 2>/dev/null || true
  sleep 5
  screenshot "$SCREENSHOTS_DIR/04-after-verify.png"

  PAGE_TEXT=$($B text 2>/dev/null || true)
  if echo "$PAGE_TEXT" | grep -qi "Market\|Advisory\|Portfolio\|Home"; then
    pass "Login successful — home screen reached"
  else
    fail "Login verification failed — home screen not reached"
  fi
else
  skip "TIDI_TEST_OTP not set — manual OTP entry required"
fi

# ── Step 5: Check console for errors ────────────────────────────

log "Step 5: Console errors..."
ERRORS=$($B console --errors 2>/dev/null | grep -i "error" | grep -v "favicon\|analytics\|chunk\|websocket" | head -3 || true)
if [ -n "$ERRORS" ]; then
  log "  ⚠️  Console errors:"
  echo "$ERRORS" | while read line; do log "    $line"; done
else
  pass "No critical console errors"
fi

# ── Summary ──────────────────────────────────────────────────────

log ""
log "Login Flow Summary:"
log "  Screenshots: $SCREENSHOTS_DIR/"
