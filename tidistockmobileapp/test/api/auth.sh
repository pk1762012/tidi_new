#!/bin/bash
# ──────────────────────────────────────────────────────────────────
#  TidiStock API Tests — Authentication Endpoints
#
#  Tests: user create, login, OTP verify, social auth, admin login,
#         protected route access without auth, expired JWT
# ──────────────────────────────────────────────────────────────────

log "── Auth API Tests ──"

# ── User Validate ───────────────────────────────────────────────

if [ -n "${TIDI_TEST_PHONE:-}" ]; then
  log "Test: GET /api/user/validate/:phone"
  STATUS=$(curl -s -o /tmp/tidi_response.json -w "%{http_code}" "$API_BASE/user/validate/${TIDI_TEST_PHONE}")
  assert_http_status "User validate" "200" "$STATUS"

  RESPONSE=$(cat /tmp/tidi_response.json)
  log "  Response: $(echo "$RESPONSE" | head -c 200)"
fi

# ── Protected route without auth ────────────────────────────────

log "Test: GET /api/user (no auth)"
STATUS=$(curl -s -o /tmp/tidi_response.json -w "%{http_code}" "$API_BASE/user" \
  -H "Content-Type: application/json")
if [ "$STATUS" = "401" ] || [ "$STATUS" = "403" ]; then
  pass "Protected route rejects unauthenticated request (HTTP $STATUS)"
else
  fail "Protected route should return 401/403, got HTTP $STATUS"
fi

# ── Admin route without admin JWT ───────────────────────────────

log "Test: POST /api/admin/get_users (no auth)"
STATUS=$(curl -s -o /tmp/tidi_response.json -w "%{http_code}" "$API_BASE/admin/get_users" \
  -X POST \
  -H "Content-Type: application/json" \
  -d '{}')
if [ "$STATUS" = "401" ] || [ "$STATUS" = "403" ]; then
  pass "Admin route rejects unauthenticated request (HTTP $STATUS)"
else
  fail "Admin route should return 401/403, got HTTP $STATUS"
fi

# ── Admin route with user JWT (not admin) ──────────────────────

# This requires a valid user JWT, skip if not available
if [ -n "${TIDI_USER_JWT:-}" ]; then
  log "Test: POST /api/admin/get_users (user JWT, not admin)"
  STATUS=$(curl -s -o /tmp/tidi_response.json -w "%{http_code}" "$API_BASE/admin/get_users" \
    -X POST \
    -H "Content-Type: application/json" \
    -H "Authorization: Bearer $TIDI_USER_JWT" \
    -d '{}')
  if [ "$STATUS" = "403" ]; then
    pass "Admin route rejects non-admin user (HTTP 403)"
  else
    fail "Admin route should return 403 for non-admin, got HTTP $STATUS"
  fi
fi

# ── Expired JWT ────────────────────────────────────────────────

log "Test: GET /api/user (expired JWT)"
EXPIRED_JWT="eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJ1c2VyX2lkIjoxLCJleHAiOjE2MDAwMDAwMDB9.invalid"
STATUS=$(curl -s -o /tmp/tidi_response.json -w "%{http_code}" "$API_BASE/user" \
  -H "Content-Type: application/json" \
  -H "Authorization: Bearer $EXPIRED_JWT")
if [ "$STATUS" = "401" ] || [ "$STATUS" = "403" ]; then
  pass "Expired JWT rejected (HTTP $STATUS)"
else
  fail "Expired JWT should return 401/403, got HTTP $STATUS"
fi

# ── Invalid body validation ────────────────────────────────────

log "Test: POST /api/user/create (empty body)"
STATUS=$(curl -s -o /tmp/tidi_response.json -w "%{http_code}" "$API_BASE/user/create" \
  -X POST \
  -H "Content-Type: application/json" \
  -d '{}')
if [ "$STATUS" = "400" ] || [ "$STATUS" = "422" ]; then
  pass "Validation rejects empty body (HTTP $STATUS)"
else
  log "  Got HTTP $STATUS — may accept partial data"
fi

# ── Social auth lookup ──────────────────────────────────────────

log "Test: POST /api/auth/social/lookup (empty body)"
STATUS=$(curl -s -o /tmp/tidi_response.json -w "%{http_code}" "$API_BASE/auth/social/lookup" \
  -X POST \
  -H "Content-Type: application/json" \
  -d '{}')
if [ "$STATUS" = "400" ] || [ "$STATUS" = "401" ] || [ "$STATUS" = "422" ]; then
  pass "Social lookup validates input (HTTP $STATUS)"
else
  log "  Got HTTP $STATUS"
fi

# ── Admin login ────────────────────────────────────────────────

if [ -n "${TIDI_ADMIN_USER:-}" ] && [ -n "${TIDI_ADMIN_PASSWORD:-}" ]; then
  log "Test: POST /api/admin/login (valid)"
  STATUS=$(curl -s -o /tmp/tidi_response.json -w "%{http_code}" "$API_BASE/admin/login" \
    -X POST \
    -H "Content-Type: application/json" \
    -d "{\"username\":\"$TIDI_ADMIN_USER\",\"password\":\"$TIDI_ADMIN_PASSWORD\"}")
  assert_http_status "Admin login (valid)" "200" "$STATUS"

  RESPONSE=$(cat /tmp/tidi_response.json)
  if echo "$RESPONSE" | python3 -c "import sys,json; d=json.load(sys.stdin); assert d.get('token') or d.get('data',{}).get('token')" 2>/dev/null; then
    pass "Admin login returns JWT"
    ADMIN_JWT=$(echo "$RESPONSE" | python3 -c "import sys,json; d=json.load(sys.stdin); print(d.get('token') or d.get('data',{}).get('token',''))" 2>/dev/null)
    export ADMIN_JWT
  fi

  log "Test: POST /api/admin/login (wrong password)"
  STATUS=$(curl -s -o /tmp/tidi_response.json -w "%{http_code}" "$API_BASE/admin/login" \
    -X POST \
    -H "Content-Type: application/json" \
    -d '{"username":"admin","password":"wrongpassword"}')
  if [ "$STATUS" = "401" ] || [ "$STATUS" = "403" ]; then
    pass "Admin login rejects wrong password (HTTP $STATUS)"
  else
    fail "Admin login should reject wrong password, got HTTP $STATUS"
  fi
fi

# ── Demat enquiry (public, with validation) ────────────────────

log "Test: POST /api/demat/addEnquiry (empty body)"
STATUS=$(curl -s -o /tmp/tidi_response.json -w "%{http_code}" "$API_BASE/demat/addEnquiry" \
  -X POST \
  -H "Content-Type: application/json" \
  -d '{}')
if [ "$STATUS" = "400" ] || [ "$STATUS" = "422" ]; then
  pass "Demat enquiry validates body (HTTP $STATUS)"
else
  log "  Got HTTP $STATUS"
fi

log ""
log "Auth API Tests Complete"
