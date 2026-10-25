#!/usr/bin/env bash
# Refuses a release build whose .env.production still carries a full-access
# static key pair. Everything in .env.production ships inside the binary, so
# the only AlphaQuark pair allowed there is the route-limited PUBLIC pre-login
# pair, declared with AQ_KEYS_PUBLIC=true. Signed-in calls use server-issued
# tokens (lib/service/AppSessionTokenService.dart). Prints key NAMES only,
# never values.
set -euo pipefail

ENV_FILE="${1:-.env.production}"
fail() { echo "ERROR: $ENV_FILE: $1" >&2; exit 1; }

[ -f "$ENV_FILE" ] || fail "file not found"

value_of() {
  # Last assignment wins, as in flutter_dotenv; strip optional quotes.
  sed -n "s/^$1=//p" "$ENV_FILE" | tail -n 1 | sed -e 's/^"\(.*\)"$/\1/' -e "s/^'\(.*\)'$/\1/" | tr -d '\r'
}

[ "$(value_of AQ_KEYS_PUBLIC | tr 'A-Z' 'a-z')" = "true" ] \
  || fail "AQ_KEYS_PUBLIC=true is missing. Put the PUBLIC pre-login pair in AQ_API_KEY/AQ_API_SECRET, then set AQ_KEYS_PUBLIC=true."
[ -n "$(value_of AQ_API_KEY)" ] || fail "AQ_API_KEY is empty"
[ -n "$(value_of AQ_API_SECRET)" ] || fail "AQ_API_SECRET is empty"
[ "$(value_of AQ_APP_SESSION_TOKENS | tr 'A-Z' 'a-z')" != "false" ] \
  || fail "AQ_APP_SESSION_TOKENS=false would make signed-in calls fail with the public pair"

echo "release env OK: public key pair declared, app-session tokens on"
