#!/bin/bash
# ──────────────────────────────────────────────────────────────────
#  TidiStock QA Test Runner (gstack-based)
#
#  Tests the Flutter web app via headless browser (gstack browse).
#  Mirrors the broker-qa pattern from prod-alphaquark-github.
#
#  Usage:
#    bash test/tidi-qa.sh all                   # full suite
#    bash test/tidi-qa.sh login                 # single flow
#    bash test/tidi-qa.sh market-data           # market tests
#    bash test/tidi-qa.sh broker zerodha        # broker-specific
#    bash test/tidi-qa.sh broker all            # all brokers
#    bash test/tidi-qa.sh --list                # list available
#
#  Prerequisites:
#    - gstack browse binary (~/.claude/skills/gstack/browse/dist/browse)
#    - .env.tidi filled with credentials
#    - pyotp installed (pip install pyotp) for TOTP brokers
# ──────────────────────────────────────────────────────────────────

set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
PROJECT_DIR="$(dirname "$SCRIPT_DIR")"
ENV_FILE="$SCRIPT_DIR/.env.tidi"
RESULTS_DIR="$PROJECT_DIR/test-reports/tidi-qa"
FLOWS_DIR="$SCRIPT_DIR/flows"
BROKER_DIR="$SCRIPT_DIR/broker"
LIB_DIR="$SCRIPT_DIR/lib"

export PATH="$HOME/.bun/bin:$PATH"

# Find gstack browse binary
B=""
[ -x "$HOME/.claude/skills/gstack/browse/dist/browse" ] && B="$HOME/.claude/skills/gstack/browse/dist/browse"
if [ -z "$B" ]; then
  echo "ERROR: gstack browse binary not found. Run gstack setup first."
  exit 1
fi
export B

# Load .env.tidi
if [ ! -f "$ENV_FILE" ]; then
  echo "ERROR: $ENV_FILE not found. Copy .env.tidi.example and fill in credentials."
  exit 1
fi
set -a
source "$ENV_FILE"
set +a

# Results
mkdir -p "$RESULTS_DIR"
TIMESTAMP=$(date +%Y-%m-%dT%H-%M-%S)
RESULT_FILE="$RESULTS_DIR/qa-$TIMESTAMP.log"
export RESULT_FILE TIMESTAMP RESULTS_DIR

# Load helpers
source "$LIB_DIR/helpers.sh"
source "$LIB_DIR/tidi-api.sh"

# ── Login to TidiStock Web ──────────────────────────────────────

tidi_login() {
  log "Logging into TidiStock Web..."
  $B goto "${TIDI_WEB_URL:-https://www.tidiwealth.in}" 2>/dev/null
  sleep 5

  # Check if already logged in (home screen visible)
  local text=$($B text 2>/dev/null || true)
  if echo "$text" | grep -qi "Market\|Advisory\|Portfolio\|Profile"; then
    if ! echo "$text" | grep -qi "Sign In\|Login\|Welcome\|Get Started"; then
      pass "Already logged in"
      return 0
    fi
  fi

  # Wait for Flutter web to render
  sleep 3
  text=$($B text 2>/dev/null || true)

  # Phone login flow
  if [ -n "${TIDI_TEST_PHONE:-}" ]; then
    log "  Entering phone number: ${TIDI_TEST_PHONE}"
    # Find phone input and fill
    $B js "
      const inputs = document.querySelectorAll('input');
      for (const inp of inputs) {
        if (inp.placeholder && inp.placeholder.toLowerCase().includes('phone')) {
          inp.value = '${TIDI_TEST_PHONE}';
          inp.dispatchEvent(new Event('input', { bubbles: true }));
          break;
        }
      }
    " 2>/dev/null || true
    sleep 2

    # Click submit/continue button
    $B js "
      const buttons = document.querySelectorAll('button, [role=\"button\"]');
      for (const btn of buttons) {
        if (btn.textContent.match(/continue|submit|send.*otp|get.*otp/i)) {
          btn.click();
          break;
        }
      }
    " 2>/dev/null || true
    sleep 3

    # OTP entry
    if [ -n "${TIDI_TEST_OTP:-}" ]; then
      log "  Entering OTP: ${TIDI_TEST_OTP}"
      $B js "
        const inputs = document.querySelectorAll('input');
        for (const inp of inputs) {
          if (inp.placeholder && inp.placeholder.toLowerCase().includes('otp')) {
            inp.value = '${TIDI_TEST_OTP}';
            inp.dispatchEvent(new Event('input', { bubbles: true }));
            break;
          }
        }
      " 2>/dev/null || true
      sleep 1

      # Click verify
      $B js "
        const buttons = document.querySelectorAll('button, [role=\"button\"]');
        for (const btn of buttons) {
          if (btn.textContent.match(/verify|confirm|submit/i)) {
            btn.click();
            break;
          }
        }
      " 2>/dev/null || true
      sleep 5
    else
      log "  ⚠️  No TIDI_TEST_OTP set — waiting for manual OTP entry..."
      log "  Enter the OTP in the app within 60 seconds"
      sleep 60
    fi
  fi

  # Verify login success
  text=$($B text 2>/dev/null || true)
  if echo "$text" | grep -qi "Market\|Advisory\|Portfolio\|Home"; then
    pass "Logged into TidiStock"
    return 0
  else
    fail "Login failed — could not reach home screen"
    return 1
  fi
}

# Re-login helper
tidi_ensure_logged_in() {
  local text=$($B text 2>/dev/null || true)
  if echo "$text" | grep -qi "Sign In\|Login\|Welcome\|Get Started"; then
    log "  Session expired — re-logging in..."
    tidi_login
  fi
}
export -f tidi_ensure_logged_in

# ── Run single flow test ───────────────────────────────────────

run_flow() {
  local flow_name="$1"
  local test_script="$FLOWS_DIR/$flow_name.sh"

  if [ ! -f "$test_script" ]; then
    fail "No test script: $test_script"
    return 1
  fi

  log ""
  log "═══════════════════════════════════════════════"
  log "TESTING: $flow_name"
  log "═══════════════════════════════════════════════"

  source "$test_script"
}

# ── Run broker test ─────────────────────────────────────────────

run_broker_test() {
  local broker="$1"
  local test_name="${2:-}"
  local broker_dir="$BROKER_DIR/$broker"

  if [ ! -d "$broker_dir" ]; then
    fail "Unknown broker: $broker"
    return 1
  fi

  if [ -n "$test_name" ]; then
    local test_script="$broker_dir/$test_name.sh"
    if [ ! -f "$test_script" ]; then
      fail "No test script: $test_script"
      return 1
    fi
    log ""
    log "═══════════════════════════════════════════════"
    log "TESTING: broker/$broker/$test_name"
    log "═══════════════════════════════════════════════"
    source "$test_script"
  else
    # Run all tests for this broker
    for f in "$broker_dir"/*.sh; do
      [ -f "$f" ] || continue
      local t=$(basename "$f" .sh)
      log ""
      log "═══════════════════════════════════════════════"
      log "TESTING: broker/$broker/$t"
      log "═══════════════════════════════════════════════"
      source "$f" || true
    done
  fi
}

# ── Available tests ─────────────────────────────────────────────

available_flows() {
  for f in "$FLOWS_DIR"/*.sh; do
    [ -f "$f" ] && basename "$f" .sh
  done 2>/dev/null
}

available_brokers() {
  for d in "$BROKER_DIR"/*/; do
    [ -d "$d" ] && basename "$d"
  done 2>/dev/null
}

available_broker_tests() {
  local broker="$1"
  for f in "$BROKER_DIR/$broker"/*.sh; do
    [ -f "$f" ] && basename "$f" .sh
  done 2>/dev/null
}

# ── Main ─────────────────────────────────────────────────────────

case "${1:-}" in
  --list|-l)
    echo "Available tests:"
    echo ""
    echo "Flows:"
    available_flows | while read f; do echo "  - $f"; done
    echo ""
    echo "Brokers:"
    for broker in $(available_brokers); do
      echo "  $broker:"
      available_broker_tests "$broker" | while read t; do echo "    - $t"; done
    done
    ;;
  all)
    log "TidiStock QA — Full Suite"
    log "Started: $(date)"
    log "Results: $RESULT_FILE"
    tidi_login || exit 1

    # Run all flows
    for f in $(available_flows); do
      run_flow "$f" || true
    done

    # Run all broker tests
    for broker in $(available_brokers); do
      for t in $(available_broker_tests "$broker"); do
        run_broker_test "$broker" "$t" || true
      done
    done

    print_summary
    log "Results saved to $RESULT_FILE"
    ;;
  broker)
    BROKER="${2:-}"
    BROKER_TEST="${3:-}"

    if [ -z "$BROKER" ]; then
      echo "Usage: $0 broker <name> [test]"
      echo "Available: $(available_brokers | tr '\n' ' ')"
      exit 1
    fi

    log "TidiStock QA — Broker: $BROKER ${BROKER_TEST:+($BROKER_TEST)}"
    log "Started: $(date)"
    log "Results: $RESULT_FILE"
    tidi_login || exit 1

    if [ "$BROKER" = "all" ]; then
      for broker in $(available_brokers); do
        for t in $(available_broker_tests "$broker"); do
          run_broker_test "$broker" "$t" || true
        done
      done
    else
      run_broker_test "$BROKER" "$BROKER_TEST"
    fi

    print_summary
    log "Results saved to $RESULT_FILE"
    ;;
  "")
    echo "Usage: $0 <flow|broker> [args]"
    echo ""
    echo "  $0 all                        # full suite"
    echo "  $0 login                      # login flow"
    echo "  $0 market-data                # market data tests"
    echo "  $0 broker zerodha             # all Zerodha tests"
    echo "  $0 broker zerodha connection  # single broker test"
    echo "  $0 broker all                 # all brokers"
    echo "  $0 --list                     # list available"
    exit 1
    ;;
  *)
    FLOW="$1"
    log "TidiStock QA — $FLOW"
    log "Started: $(date)"
    log "Results: $RESULT_FILE"
    tidi_login || exit 1
    run_flow "$FLOW"
    print_summary
    log "Results saved to $RESULT_FILE"
    ;;
esac
