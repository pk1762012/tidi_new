#!/bin/bash
# ──────────────────────────────────────────────────────────────────
#  TidiStock Backend API Test Runner
#
#  Tests API endpoints directly via curl — no browser needed.
#  Validates response codes, JSON structure, auth, caching.
#
#  Usage:
#    bash test/api-qa.sh all          # full suite
#    bash test/api-qa.sh auth         # auth endpoints only
#    bash test/api-qa.sh market       # market data endpoints
#    bash test/api-qa.sh admin        # admin endpoints
#    bash test/api-qa.sh cache        # cache header validation
#    bash test/api-qa.sh --list       # list available
#
#  Prerequisites:
#    - .env.tidi filled with API credentials
# ──────────────────────────────────────────────────────────────────

set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
PROJECT_DIR="$(dirname "$SCRIPT_DIR")"
ENV_FILE="$SCRIPT_DIR/.env.tidi"
RESULTS_DIR="$PROJECT_DIR/test-reports/api-qa"
LIB_DIR="$SCRIPT_DIR/lib"
API_DIR="$SCRIPT_DIR/api"

# Load .env.tidi
if [ ! -f "$ENV_FILE" ]; then
  echo "ERROR: $ENV_FILE not found."
  exit 1
fi
set -a
source "$ENV_FILE"
set +a

# Results
mkdir -p "$RESULTS_DIR"
TIMESTAMP=$(date +%Y-%m-%dT%H-%M-%S)
RESULT_FILE="$RESULTS_DIR/api-$TIMESTAMP.log"
export RESULT_FILE TIMESTAMP

# Load helpers
source "$LIB_DIR/helpers.sh"
source "$LIB_DIR/tidi-api.sh"

API_BASE="${TIDI_API_URL:-https://api.growscan.in/tidistock}/api"

# ── Run single API test suite ──────────────────────────────────

run_api_test() {
  local suite_name="$1"
  local test_script="$API_DIR/$suite_name.sh"

  if [ ! -f "$test_script" ]; then
    fail "No test script: $test_script"
    return 1
  fi

  log ""
  log "═══════════════════════════════════════════════"
  log "API TESTS: $suite_name"
  log "═══════════════════════════════════════════════"

  source "$test_script"
}

available_suites() {
  for f in "$API_DIR"/*.sh; do
    [ -f "$f" ] && basename "$f" .sh
  done 2>/dev/null
}

# ── Main ─────────────────────────────────────────────────────────

case "${1:-}" in
  --list|-l)
    echo "Available API test suites:"
    available_suites | while read s; do echo "  - $s"; done
    ;;
  all)
    log "TidiStock API Tests — Full Suite"
    log "Started: $(date)"
    log "API Base: $API_BASE"
    log "Results: $RESULT_FILE"

    for s in $(available_suites); do
      run_api_test "$s" || true
    done

    print_summary
    log "Results saved to $RESULT_FILE"
    ;;
  "")
    echo "Usage: $0 <suite|all>"
    echo ""
    echo "  $0 all        # all suites"
    echo "  $0 auth       # auth endpoints"
    echo "  $0 market     # market data"
    echo "  $0 admin      # admin endpoints"
    echo "  $0 cache      # cache headers"
    echo "  $0 --list     # list available"
    exit 1
    ;;
  *)
    SUITE="$1"
    log "TidiStock API Tests — $SUITE"
    log "Started: $(date)"
    log "API Base: $API_BASE"
    log "Results: $RESULT_FILE"
    run_api_test "$SUITE"
    print_summary
    log "Results saved to $RESULT_FILE"
    ;;
esac
