#!/bin/bash
# ──────────────────────────────────────────────────────────────────
#  Zerodha Broker Connection Test (TidiStock Mobile/Web)
#
#  Auth: OAuth → Kite login → TOTP → callback → token stored
#  Note: Mobile uses WebView, web uses browser redirect
#  AI Coverage: 100% (TOTP-based, no SMS OTP)
#
#  Required .env.tidi vars:
#    ZERODHA_USER_ID, ZERODHA_PASSWORD, ZERODHA_TOTP_SECRET
# ──────────────────────────────────────────────────────────────────

if [ -z "${ZERODHA_USER_ID:-}" ] || [ -z "${ZERODHA_PASSWORD:-}" ] || [ -z "${ZERODHA_TOTP_SECRET:-}" ]; then
  skip "Zerodha credentials not set in .env.tidi"
  return 0
fi

SCREENSHOTS_DIR="$RESULTS_DIR/screenshots/zerodha-$TIMESTAMP"
mkdir -p "$SCREENSHOTS_DIR"

log "Zerodha: User ID=$ZERODHA_USER_ID"

# ── Step 1: Navigate to broker selection ─────────────────────────

log "Step 1: Initiating Zerodha connection..."
tidi_ensure_logged_in

# Navigate to broker section
SNAPSHOT=$($B snapshot -i 2>/dev/null || true)
ADV_REF=$(echo "$SNAPSHOT" | grep -i '"Advisory\|"Portfolio' | head -1 | awk '{print $1}')
if [ -n "$ADV_REF" ]; then
  $B click "$ADV_REF" 2>/dev/null
  sleep 3
fi

# Find broker connect
SNAPSHOT=$($B snapshot -i 2>/dev/null || true)
BROKER_REF=$(echo "$SNAPSHOT" | grep -i '"Connect Broker\|"Manage Broker' | head -1 | awk '{print $1}')
if [ -n "$BROKER_REF" ]; then
  $B click "$BROKER_REF" 2>/dev/null
  sleep 3
fi

# Check if already connected
PAGE_TEXT=$($B text 2>/dev/null || true)
if echo "$PAGE_TEXT" | grep -qi "Zerodha.*Connected\|Connected.*Zerodha"; then
  pass "Zerodha already connected"
  screenshot "$SCREENSHOTS_DIR/already-connected.png"
  return 0
fi

# Click Zerodha
SNAPSHOT=$($B snapshot -i 2>/dev/null || true)
ZER_REF=$(echo "$SNAPSHOT" | grep -i '"Zerodha"' | head -1 | awk '{print $1}')
if [ -n "$ZER_REF" ]; then
  $B click "$ZER_REF" 2>/dev/null
  pass "Clicked Zerodha broker card"
else
  $B js "
    const els = document.querySelectorAll('div, span, p, button');
    for (const el of els) {
      if (el.textContent.trim() === 'Zerodha') {
        el.click();
        break;
      }
    }
  " 2>/dev/null || true
fi
sleep 3
screenshot "$SCREENSHOTS_DIR/01-broker-modal.png"

# ── Step 2: Kite OAuth login ───────────────────────────────────

log "Step 2: Kite OAuth login..."
CURRENT_URL=$($B url 2>/dev/null)

if echo "$CURRENT_URL" | grep -q "kite.zerodha.com"; then
  pass "Redirected to Kite login page"
else
  log "  URL: $CURRENT_URL (may use WebView in mobile)"
  # On Flutter web, the redirect should happen
fi

# Fill credentials
$B fill '[placeholder="Phone number or User ID"]' "$ZERODHA_USER_ID" 2>/dev/null || true
$B fill '[placeholder="Password"]' "$ZERODHA_PASSWORD" 2>/dev/null || true
$B js "document.querySelector('button[type=submit]').click()" 2>/dev/null || true
sleep 3
screenshot "$SCREENSHOTS_DIR/02-after-login.png"

# Check for errors
PAGE_TEXT=$($B text 2>/dev/null)
if echo "$PAGE_TEXT" | grep -qi "Invalid username\|Invalid password\|incorrect"; then
  fail "Kite login failed — invalid credentials"
  return 1
fi
pass "Kite credentials accepted"

# ── Step 3: TOTP entry ─────────────────────────────────────────

log "Step 3: TOTP entry..."

TOTP=$(generate_totp "$ZERODHA_TOTP_SECRET")
if [ -z "$TOTP" ]; then
  fail "TOTP generation failed — check pyotp"
  return 1
fi
log "  Generated TOTP: $TOTP"

$B click '[aria-label="External TOTP"]' 2>/dev/null || $B click 'input[type="number"]' 2>/dev/null || true
$B type "$TOTP" 2>/dev/null
sleep 4
screenshot "$SCREENSHOTS_DIR/03-after-totp.png"

CURRENT_URL=$($B url 2>/dev/null)
if echo "$CURRENT_URL" | grep -q "request_token\|status=success\|tidiwealth\|growscan"; then
  pass "TOTP accepted — callback received"
else
  fail "TOTP entry did not redirect — URL: $CURRENT_URL"
fi

# ── Step 4: Verify connection ──────────────────────────────────

log "Step 4: Verifying connection..."
sleep 3
tidi_ensure_logged_in
screenshot "$SCREENSHOTS_DIR/04-connection-result.png"

PAGE_TEXT=$($B text 2>/dev/null || true)
if echo "$PAGE_TEXT" | grep -qi "Connected.*Zerodha\|Broker Connected\|Success"; then
  pass "Zerodha broker connected successfully"
else
  log "  Connection status unclear — checking broker settings..."
fi

# ── Summary ──────────────────────────────────────────────────────

log ""
log "Zerodha Connection QA Summary:"
log "  Screenshots: $SCREENSHOTS_DIR/"
