#!/bin/bash
# ──────────────────────────────────────────────────────────────────
#  TidiStock QA Test Helpers
#
#  Logging, screenshots, assertions, TOTP generation.
#  Sourced by tidi-qa.sh and individual test scripts.
# ──────────────────────────────────────────────────────────────────

log() { echo "[$(date +%H:%M:%S)] $*" | tee -a "$RESULT_FILE"; }
pass() { log "  ✅ PASS: $*"; PASS_COUNT=$((PASS_COUNT + 1)); }
fail() { log "  ❌ FAIL: $*"; FAIL_COUNT=$((FAIL_COUNT + 1)); }
skip() { log "  ⏭️  SKIP: $*"; SKIP_COUNT=$((SKIP_COUNT + 1)); }
screenshot() { $B screenshot "$1" 2>/dev/null; log "  📸 $1"; }

# Counters
PASS_COUNT=0
FAIL_COUNT=0
SKIP_COUNT=0

generate_totp() {
  local secret="$1"
  python3 -c "import pyotp; print(pyotp.TOTP('$secret').now())" 2>/dev/null
}

wait_for_url_change() {
  local old_url="$1"
  local timeout="${2:-10}"
  local elapsed=0
  while [ $elapsed -lt $timeout ]; do
    local current=$($B url 2>/dev/null)
    if [ "$current" != "$old_url" ]; then
      echo "$current"
      return 0
    fi
    sleep 1
    elapsed=$((elapsed + 1))
  done
  echo "$old_url"
  return 1
}

# Assert page text contains a pattern (case-insensitive)
assert_text_contains() {
  local label="$1"
  local pattern="$2"
  local page_text=$($B text 2>/dev/null || true)
  if echo "$page_text" | grep -qi "$pattern"; then
    pass "$label"
    return 0
  else
    fail "$label — pattern not found: $pattern"
    return 1
  fi
}

# Assert URL contains a pattern
assert_url_contains() {
  local label="$1"
  local pattern="$2"
  local url=$($B url 2>/dev/null)
  if echo "$url" | grep -q "$pattern"; then
    pass "$label"
    return 0
  else
    fail "$label — URL: $url (expected: $pattern)"
    return 1
  fi
}

# Assert HTTP status code
assert_http_status() {
  local label="$1"
  local expected="$2"
  local actual="$3"
  if [ "$actual" = "$expected" ]; then
    pass "$label (HTTP $actual)"
    return 0
  else
    fail "$label — got HTTP $actual, expected $expected"
    return 1
  fi
}

# Assert JSON field exists and is non-empty
assert_json_field() {
  local label="$1"
  local json="$2"
  local field="$3"
  local value=$(echo "$json" | python3 -c "
import sys, json
try:
    d = json.load(sys.stdin)
    v = d
    for k in '$field'.split('.'):
        v = v[k] if isinstance(v, dict) else v[int(k)]
    print(v if v else '')
except: print('')
" 2>/dev/null)
  if [ -n "$value" ]; then
    pass "$label ($field=$value)"
    return 0
  else
    fail "$label — field '$field' missing or empty"
    return 1
  fi
}

print_summary() {
  log ""
  log "═══════════════════════════════════════════════"
  log "TEST SUMMARY"
  log "  ✅ Passed: $PASS_COUNT"
  log "  ❌ Failed: $FAIL_COUNT"
  log "  ⏭️  Skipped: $SKIP_COUNT"
  log "  Total: $((PASS_COUNT + FAIL_COUNT + SKIP_COUNT))"
  log "═══════════════════════════════════════════════"
}
