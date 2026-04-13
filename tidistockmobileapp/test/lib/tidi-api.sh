#!/bin/bash
# ──────────────────────────────────────────────────────────────────
#  TidiStock API helpers for QA tests
#
#  Generates aq-encrypted-key JWT and makes authenticated API calls.
#  Sources credentials from .env.tidi.
# ──────────────────────────────────────────────────────────────────

# Generate aq-encrypted-key JWT (HMAC-SHA256, 60s expiry)
tidi_generate_jwt() {
  local api_key="${AQ_API_KEY}"
  local api_secret="${AQ_API_SECRET}"

  python3 -c "
import json, time, hmac, hashlib, base64

key = '$api_key'
secret = '$api_secret'

# IST = UTC + 5:30
now = int(time.time()) + 19800
exp = now + 60

header = json.dumps({'alg': 'HS256', 'typ': 'JWT'}, separators=(',', ':'))
payload = json.dumps({'apiKey': key, 'exp': exp, 'iat': now}, separators=(',', ':'))

def b64url(data):
    return base64.urlsafe_b64encode(data.encode()).rstrip(b'=').decode()

h = b64url(header)
p = b64url(payload)
signing_input = f'{h}.{p}'
sig = hmac.new(secret.encode(), signing_input.encode(), hashlib.sha256).digest()
sig_b64 = base64.urlsafe_b64encode(sig).rstrip(b'=').decode()
print(f'{h}.{p}.{sig_b64}')
" 2>/dev/null
}

# ── TidiStock Backend API ──────────────────────────────────────────

# Make GET request to TidiStock backend
tidi_get() {
  local path="$1"
  local url="${TIDI_API_URL:-https://api.growscan.in/tidistock}/api/${path}"
  local status_code

  status_code=$(curl -s -o /tmp/tidi_response.json -w "%{http_code}" "$url" \
    -H "Content-Type: application/json")

  echo "$status_code"
}

# Make authenticated GET request to TidiStock backend
tidi_auth_get() {
  local path="$1"
  local token="$2"
  local url="${TIDI_API_URL:-https://api.growscan.in/tidistock}/api/${path}"

  curl -s -o /tmp/tidi_response.json -w "%{http_code}" "$url" \
    -H "Content-Type: application/json" \
    -H "Authorization: Bearer $token"
}

# Make authenticated POST request to TidiStock backend
tidi_auth_post() {
  local path="$1"
  local data="$2"
  local token="$3"
  local url="${TIDI_API_URL:-https://api.growscan.in/tidistock}/api/${path}"

  curl -s -o /tmp/tidi_response.json -w "%{http_code}" "$url" \
    -X POST \
    -H "Content-Type: application/json" \
    -H "Authorization: Bearer $token" \
    -d "$data"
}

# Make POST request (no auth)
tidi_post() {
  local path="$1"
  local data="$2"
  local url="${TIDI_API_URL:-https://api.growscan.in/tidistock}/api/${path}"

  curl -s -o /tmp/tidi_response.json -w "%{http_code}" "$url" \
    -X POST \
    -H "Content-Type: application/json" \
    -d "$data"
}

# Read last API response body
tidi_response() {
  cat /tmp/tidi_response.json 2>/dev/null
}

# ── AQ Backend API (ccxt-india) ─────────────────────────────────────

# Make authenticated GET request to CCXT backend
aq_ccxt_get() {
  local path="$1"
  local jwt=$(tidi_generate_jwt)
  local url="${AQ_CCXT_URL:-https://ccxtprod.alphaquark.in}/${path}"

  curl -s "$url" \
    -H "Content-Type: application/json" \
    -H "X-Advisor-Subdomain: ${AQ_ADVISOR_SUBDOMAIN:-tidi}" \
    -H "aq-encrypted-key: $jwt"
}

# Make authenticated POST request to CCXT backend
aq_ccxt_post() {
  local path="$1"
  local data="$2"
  local jwt=$(tidi_generate_jwt)
  local url="${AQ_CCXT_URL:-https://ccxtprod.alphaquark.in}/${path}"

  curl -s "$url" \
    -X POST \
    -H "Content-Type: application/json" \
    -H "X-Advisor-Subdomain: ${AQ_ADVISOR_SUBDOMAIN:-tidi}" \
    -H "aq-encrypted-key: $jwt" \
    -d "$data"
}

# Make authenticated GET request to AQ Node.js backend
aq_server_get() {
  local path="$1"
  local jwt=$(tidi_generate_jwt)
  local url="${AQ_SERVER_URL:-https://server.alphaquark.in}/${path}"

  curl -s "$url" \
    -H "Content-Type: application/json" \
    -H "X-Advisor-Subdomain: ${AQ_ADVISOR_SUBDOMAIN:-tidi}" \
    -H "aq-encrypted-key: $jwt"
}

# ── Model Portfolio API helpers ──────────────────────────────────

aq_get_user_portfolio() {
  local email="$1"
  local model_name="$2"
  local broker="${3:-}"

  local path="rebalance/user-portfolio/latest/${email}/${model_name}"
  if [ -n "$broker" ]; then
    path="${path}?broker=${broker}"
  fi

  aq_ccxt_get "$path"
}

aq_get_execution_status() {
  local email="$1"
  local model_name="$2"
  local broker="$3"

  local result=$(aq_get_user_portfolio "$email" "$model_name" "$broker")
  echo "$result" | python3 -c "
import sys, json
try:
    raw = json.load(sys.stdin)
    data = raw.get('data', raw)
    execs = data.get('subscriberExecutions', [])
    if isinstance(execs, list):
        for ex in execs:
            if ex.get('user_broker') == '$broker' or ex.get('user_email') == '$email':
                print(json.dumps(ex, indent=2))
                sys.exit(0)
    elif isinstance(execs, dict):
        print(json.dumps(execs, indent=2))
        sys.exit(0)
    print('NO_EXECUTION_FOUND')
except Exception as e:
    print(f'PARSE_ERROR: {e}')
" 2>/dev/null
}

aq_check_holdings() {
  local email="$1"
  local model_name="$2"

  local result=$(aq_get_user_portfolio "$email" "$model_name")
  echo "$result" | python3 -c "
import sys, json
try:
    raw = json.load(sys.stdin)
    data = raw.get('data', raw)
    pf = data.get('user_net_pf_model', [])
    if isinstance(pf, dict):
        orders = pf.get('order_results', [])
    elif isinstance(pf, list) and len(pf) > 0:
        orders = pf[-1].get('order_results', [])
    else:
        orders = []
    if orders:
        print(f'HOLDINGS: {len(orders)} stocks')
        for o in orders[:5]:
            sym = o.get('symbol', o.get('tradingSymbol', '?'))
            qty = o.get('quantity', o.get('qty', '?'))
            print(f'  {sym}: qty={qty}')
    else:
        print('NO_HOLDINGS')
except Exception as e:
    print(f'PARSE_ERROR: {e}')
" 2>/dev/null
}
