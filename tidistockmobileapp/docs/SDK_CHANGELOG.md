# Mobile SDK Consumer Changelog

## 2026-10-07 — Prince broker-tab closure (`3.0.48+151`)

SDK source: `94b76f28`. The shared Flutter broker WebView now clears cookies,
cache and local storage before a Zerodha login. Disconnecting/deleting Zerodha
therefore cannot silently reuse the previous Kite account; the next Connect
starts at Kite login and permits a different account. This closes a Flutter
parity gap present since the OAuth WebView was introduced on 2026-04-26
(`d872bf9`); React Native already isolated Zerodha from 2026-09-03
(`b009aeb`). Other brokers keep their shared sessions.

The same SDK train adds a widget regression that fills FYERS App ID, secret
and user ID without a Flutter exception. The original FYERS crash report had no
stack trace; release Crashlytics/lifecycle capture has been active since Tidi
3.0.25+128, so any recurrence is now diagnosable instead of speculative.

Validation: Flutter SDK 211/211 and Tidi 149/149. The SDK analyzer has 15 pre-existing
warnings in untouched files and no new diagnostics from this change. Real Kite
account-switch and FYERS keyboard/OAuth tests remain mandatory before tester
sign-off. Full nine-item history and retest matrix:
`alphaquark-mobile-sdk/docs/PRINCE_BROKER_BUGS_2026-09-21.md`.

Signed Android QA artifact:
`Tidi-Wealth-3.0.48-151-Prince-Broker-QA.apk`, package
`com.tidi.tidistockmobileapp`, version `3.0.48` / code `151`, APK Signature
Scheme v2 verified, SHA-256
`9c25e6f93368e58838a2f54073bbe9ae1680900cfd8899b70a8a87f9615f4c66`.

## 2026-10-05 — ICICI hidden handoff recovery (`3.0.46+149`)

SDK source: `0e569fb`. Validation: Flutter SDK 209/209, ICICI script 14/14, Tidi 147/147.

The Flutter SDK re-submits ICICI's exact broker-owned all-hidden frmLog login form once before the positive blank-page error. It preserves the existing WebView, POST body and cookies; no form values leave the page. Exact HTTPS host/path, same-origin POST target, required hidden fields, a document sentinel and navigation guards prevent other forms or duplicate recovery from being submitted. Exchange/persistence and whitelist gates remain authoritative. The phone's original stall and successful customer login still need live retesting. RN has no matching Flutter blank-page detector and is unchanged in this follow-up.

## 2026-10-05 — Angel One callback capture (`3.0.45+148`)

Source commits: SDK `856499d`; backend `54609585`; Tidi `aca4b98`.

RN and Flutter `WebViewBrokerAuthFlow` capture Angel One `auth_token` callbacks
on three exact HTTPS host/path pairs: `ccxtprod.alphaquark.in/angelone/callback`,
`alphaquark.in/api/deploy/broker/callback`, and
`prod.alphaquark.in/stock-recommendation`. Both personal and legacy shared modes
use this rule independently of the tenant landing URL. A non-empty query or
fragment token is required; userinfo, nonstandard ports, lookalike hosts and
other paths do not match. Exchange request/result bodies are not logged.

Personal SmartAPI publisher login collects only encrypted `apiKey` and plain
`clientCode`; no API Secret is required. `PUT /update-credentials` stages the
registration without primary promotion. `POST /login-url` selects personal
mode when `apiKey` is present and proxies `/api/angel-one/update-key`.
`POST /exchange-token` persists the returned final `auth_token` directly through
`/api/user/connect-broker`, then promotes primary only after persistence succeeds.
It never calls `/angelone/generate-session` for a publisher callback. The legacy
connect handler resolves personal credentials from the staged user record under
the tenant mode, mirrors `connected_brokers[]`, and preserves same-day sell auth.
Empty-body shared-key clients retain the compatibility lane.

Validation: Tidi's form/persistence tests (19), trusted callback tests on
both platforms (2 each), backend personal-key/staging/persistence tests (13),
and RN typecheck pass. Signed APK uses the existing Tidi release certificate.
Real customer login, funds/holdings and controlled-order certification are
pending; mocked checks and an APK build do not establish broker certification.
No customer-data migration or order-placement change is part of this correction.


## 2026-10-01 — SDK 94a3895: Flutter ModifyInvestmentSheet, recommendation statuses, scope fix (`3.0.41+144`)

- Flutter SDK adds a `ModifyInvestmentSheet` widget (with the
  `modifyInvestmentSheet` / `rebalancePnlChoice` overrides). Tidi does not
  mount it; its own investment flow is unchanged.
- `SdkRecommendation.statusRaw` reads the backend `status_raw`; `unknown`
  means an unrecognised source status (never a working order).
- Includes SDK `d05d541` (`portfolio:read` wire value) and the mint-scope
  cleanup `f02b0ec`. No user-visible change expected; QA APK `3.0.41+144`.

## 2026-10-01 — SDK 7dc0fda: recommendations client, live component slots (`3.0.40+143`)

- Flutter SDK adds `AqSdkClient.getRecommendations()` (stable v1
  recommendation shape, `SdkRecommendation`) and the opt-in scopes
  `SdkScope.recommendationsRead` / `SdkScope.userWrite`. Tidi does not call
  them yet.
- `AqSdkComponentOverrides.brokerCredentialForm`, `brokerWebViewHeader` and
  `kitePublisherHeader` are now consumed as presentation-only overrides
  (`sellAuthGate` already was). Tidi registers no overrides, so broker
  connect, sell authorization and Kite Publisher render exactly as before.
- SDK `d05d541`: `SdkScope.portfoliosRead` now serialises `portfolio:read`
  (the backend scope); previously the scope was dropped when the SDK parsed a
  session. Tidi's mint request no longer sends the unused `portfolios:read`
  spelling (it always also sent `portfolio:read`, so granted scopes are
  unchanged). Not in APK `3.0.40+143`; ships with the next tidi build.
- Built into APK `3.0.40+143` for device QA; no app code changed.

## 2026-09-28 — deferred BUY status and portal sell-auth recovery

- Flutter SDK recognizes `NOT_ATTEMPTED` / `NOT_SUBMITTED` as terminal rows,
  preserves the exact status, and carries backend classifications through to
  Tidi.
- Flutter SDK bypasses its generic pre-dispatch gate for the nine
  portal/manual brokers, so the app's SELL-first policy cannot be intercepted
  by a stale or unavailable authorization flag.
- Tidi renders `DEPENDENT_LEG_NOT_ATTEMPTED` BUY rows separately from broker
  rejections.
- Portal-authorized broker SELL failures use the canonical backend
  `SELL_AUTH_REQUIRED` classification. Tidi retains a narrow compatibility
  fallback for older generic-`FAILURE` responses when every expected SELL has
  zero fill and no stronger classification exists.
- Manual authorization returns to a fresh frozen-plan review; the app never
  directly resubmits the consumed plan.

## 5 October 2026 — 3.0.47 (150): Angel One static-IP mode

Includes all 3.0.46 (149) Tab4 fixes. The server now respects a disabled/missing
advisor IPv4 add-on mode even when the global pool is available: shared static
IP, no subscription required. Explicit payer/sponsor modes and existing grants
keep precedence. Tidi shows shared-IP wording with the same copy/whitelist
acknowledgement gate. Claim responses no longer print full bodies in logs.
Real SmartAPI login and whitelist acceptance remain pending device verification.

| Date | Change | Source |
|---|---|---|
| 2026-10-05 | 3.0.47+150 shared static-IP copy; includes prior ICICI/Fyers/password fixes; server removes unintended disabled-mode 402. | this commit; ccxt disabled-mode fix |
