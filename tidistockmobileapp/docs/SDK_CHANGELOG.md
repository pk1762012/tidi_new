# Mobile SDK Consumer Changelog

## 21 December 2026 — 3.0.67 (171): Phase 1–3 Growth, Stock Charts, 10 Live Scans & Engagement

- Ships server-driven Home layout/banners/promo overlays (`AppConfigService`), Morning Voice Note floating mini-player + lock-screen audio (`just_audio`/`audio_service`, 3-day free -> 30s cutoff), 1-tap Shareable Kannada/English insight cards, Android/iOS Morning Pulse home-screen widget, and PiP Course/Chart-of-the-Day video player.
- Adds Interactive Stock Chart & Quarterly XBRL Fundamentals sheet (`StockChartSheet`) across Model Portfolios, Recommendations, Stock Details, Watchlist, and Scans.
- Adds all 10 live Manoj Fundamental Scans (2 Free + 8 Pro locked with real counts), Bank/NBFC-aware per-scan filters, uniform 3x2 metric card layout, 3-stock compare, Watchlist & Smart Alerts, Daily 1-Tap Market Pulse Poll + Streaks, and Ask Manoj Q&A — audited and aligned against live `https://api.growscan.in/tidistock/api/*` payloads.
- App `6e2598f`, SDK `98f0d2fe569ba21987343777b46d78d9657f8076` (`develop`).
- Android: `Tidi-Wealth-3.0.67-171-release.aab` (69.96 MB / 73.4 MB), AAB SHA-256
  `0e222722b22d56fb46da23a4d61531c56ebf7d51a49d8a116d13e3270b1c1bff`.
  Uploaded and committed to Play `production` (`status=completed`, edit `17593631249778125855`) on 2026-12-21 via `scripts/upload_play_store.py` using `ALPHAQUARK/ANDROID/play-publisher.json`.

## 1 November 2026 — 3.0.65 (169): update gate blocks below the floor

- Below the server's `minAppVersion*` the splash is replaced by a screen with
  no way forward but the store (PR #21). Before, Android back closed the
  "mandatory" sheet and the app went on to Home.
- App `c8faee3`, SDK `580b383` (develop, unchanged from 3.0.64).
- Android: `Tidi-Wealth-3.0.65-169-release.aab`, upload key
  99:5E:53:A9…0F:1A:D0:28, AAB SHA-256
  `c33a995a5e38da46511208e274869676019c7ed04d11332d801d6a00953493ef`.
  Uploaded to Play production 2026-11-01 with `play_release.py`.
- iOS: 3.0.65 (103) on TestFlight (`ios-build.yml` run 41277586285, success);
  App Store submission pending the age-rating "social media" answer.

## 26 October 2026 — 3.0.64 (168): phone login drops stale Google sessions

- A phone (OTP) login signs out of Google/Firebase first, and on start an
  install whose Firebase email is not the app account's email drops that
  session (`FirebaseSessionGuard.dart`, PR #19). A leftover Google session had
  been speaking for phone users, so AlphaQuark refused their portfolio calls.
- App `dbb3dcb`, SDK `580b383` (develop). Android only.
- `Tidi-Wealth-3.0.64-168-release.aab`, upload key 99:5E:53:A9…0F:1A:D0:28,
  AAB SHA-256
  `f171cc47f996c0f50232ffccf012bfaa3f637625d96b867ba019c304a834b1b6`.
  Uploaded to Play production 2026-10-26 with `play_release.py`.

## 16 October 2026 — 3.0.59 (162): second whitelisted IP (iOS TestFlight)

- Connect and Manage Brokers show the customer's second whitelisted IP (OVH
  Mumbai) beside the existing one, with "I've added it"; the server confirms it
  on the next order. See `BROKER_TRADING_ARCHITECTURE.md` (2026-10-16).
- App-only change; SDK `17d0657` (same as 3.0.58). Built and uploaded to
  TestFlight by GitHub Actions (`ios-build.yml`, `sdk_ref=17d0657…`, run
  38898158987, success).
- Android Play Store bundle (default build, screenshot protection ON):
  `Tidi-Wealth-3.0.59-162-release.aab`, package `com.tidi.tidistockmobileapp`,
  version `3.0.59` / code `162`, upload-key certificate SHA-256
  `10aceaccabdfcd710d6e7c22778bd33e0a7771e480417dd77bb08a5cbfcc5958`
  (CN=TIDI WEALTH), AAB SHA-256
  `588b4e8b76bdd479fb620a98432fe95b740fcc57318dc08c5e1fc5b729c8af43`.

## 12 October 2026 — 3.0.58 (161): Play Store release bundle

Store build of the 3.0.55–3.0.57 changes:
- Held buys show "WAITING FOR SELL", and the open-sell banner names the sell
  and its price.
- Fyers eDIS failures show a clear message.
- The Fyers DDPI check runs before eDIS, so DDPI accounts are no longer forced
  into it.

Tidi `6ba0c2e` + version bump; SDK `17d0657`. **Screenshot protection ON**
(default build, no dart-define).

Signed artifact: `Tidi-Wealth-3.0.58-161-release.aab`, package
`com.tidi.tidistockmobileapp`, version `3.0.58` / code `161`, upload-key
certificate SHA-256
`10aceaccabdfcd710d6e7c22778bd33e0a7771e480417dd77bb08a5cbfcc5958`
(CN=TIDI WEALTH), AAB SHA-256
`7509fad6ad2b2698a7224840c0b068625031fc166836eb353d20a00f785c05fb`.

## 12 October 2026 — 3.0.57 (160): Fyers DDPI accounts are no longer forced into eDIS

Tidi `89f94f9` + ccxt `d5cf45b3` (deployed). The real cause of "No EDIS form
received from Fyers": Fyers reported `ddpi_enabled: true` while our stored
flag was false. The Fyers gate in `RebalanceReviewPage` forced eDIS, and
Fyers refuses eDIS for a DDPI account (`-99`).

- The gate now asks `POST /fyers/ddpi-status` before opening eDIS. A live
  `true` places the SELL directly.
- `false` or unknown keeps the existing eDIS flow (DDPI doc §7 rule).

Includes 3.0.55–3.0.56. SDK `17d0657`. Tests: Tidi 184/184.

QA build, screenshot protection off. Signed artifact:
`Tidi-Wealth-3.0.57-160-Fyers-DDPI-QA.apk`, version `3.0.57` / code `160`,
signing-certificate SHA-256
`10aceaccabdfcd710d6e7c22778bd33e0a7771e480417dd77bb08a5cbfcc5958`, APK SHA-256
`fc53680f7da249b5d41db59cb8fe2bfc0dcc232cbd08a971ab52766d919a1637`.

## 12 October 2026 — 3.0.56 (159): Fyers eDIS failures explain themselves

Tidi `6047bb3` + ccxt `914e508a` (deployed). Fyers' eDIS host returned 502,
then HTTP 400 `code -99` with an empty message, so the app said only "No EDIS
form received from Fyers".

- ccxt now keeps the broker code and returns retryable guidance: "Fyers'
  eDIS service returned an error (code -99)… authorize the sell in the Fyers
  app or try again later".
- `DdpiAuthPage` shows that server message.
- T1 shares are no longer sent for CDSL authorization.

Includes 3.0.55. SDK `17d0657`. Tests: Tidi 180/180.

QA build, screenshot protection off. Signed artifact:
`Tidi-Wealth-3.0.56-159-Fyers-eDIS-Message-QA.apk`, version `3.0.56` / code
`159`, signing-certificate SHA-256
`10aceaccabdfcd710d6e7c22778bd33e0a7771e480417dd77bb08a5cbfcc5958`, APK SHA-256
`0e7a5d7b0c15b3a8dc0b946167be4bfdba0d064086a59a4be6580f099c38cb02`.

## 12 October 2026 — 3.0.55 (158): a slow sell no longer looks like failed buys

Tidi `12c8a91` + SDK `17d0657`. Trigger: on a Zerodha rebalance, a thinly
traded ESSARSHPNG LIMIT sell stayed OPEN for 17 minutes, and the two held
buys read "FAILED".

- **Held buys:** BUY legs held by the Publisher's sell-first gate now show
  grey **WAITING FOR SELL** (`AWAITING_SELL_COMPLETION`), not red FAILED. A
  repeated not-submitted snapshot can no longer repaint them red.
- **Banner:** on `sell_pending` it names each open sell, its quantity and the
  Kite limit (from the SDK's new `recovery.openSells`). It is rebuilt on
  every poll, and flips to "Your sell orders are complete. Tap Check & Retry
  Orders…" once the fill is seen.
- **Server side** (already deployed): aq_backend `8ae22545` relabels the held
  legs. ccxt `a443746a` plus tidi_Front_back `13c0bbc` send one push when a
  late sell fill leaves the buys waiting.

Tests: Tidi 180/180, SDK 213/213.

QA build, screenshot protection off. Signed artifact:
`Tidi-Wealth-3.0.55-158-Sell-Pending-Waiting-QA.apk`, version `3.0.55` / code
`158`, signing-certificate SHA-256
`10aceaccabdfcd710d6e7c22778bd33e0a7771e480417dd77bb08a5cbfcc5958`, APK SHA-256
`168261c5366e8e7de409e424f6e4cd91cca9d80e71855c8dfa467f2586895b7a`.

## 9 October 2026 — 3.0.54 (157): client-side SELL filter removed

Tidi `7781c15`. `RebalanceReviewPage` no longer reads
`/api/user/holdings/:broker` to drop SELL legs the phone thinks are not held.
The server caps every SELL at the live broker holding at order time; a client
copy could only disagree and silently remove an approved exit. It never ran
in production (the route 500'd on every call until aq_backend `a73d20a8`,
deployed 2026-10-09 08:13 UTC, fixed it), so customer behaviour is unchanged.
Pinned by `test/no_client_sell_holdings_filter_test.dart`. Includes 3.0.51–3.0.53.
Tests: Tidi 174/174.

QA build, screenshot protection off. Signed artifact:
`Tidi-Wealth-3.0.54-157-No-Client-Sell-Filter-QA.apk`, version `3.0.54` / code
`157`, signing-certificate SHA-256
`10aceaccabdfcd710d6e7c22778bd33e0a7771e480417dd77bb08a5cbfcc5958`, APK SHA-256
`73db75a8bdca146233020d4900b553d86ef454502a77894f56b1fe55cd4949e5`.

## 9 October 2026 — 3.0.53 (156): Fyers and Angel One eDIS requests fixed

Tidi QA: a Fyers customer with eDIS enabled got "Authorization Failed — Failed
to get holdings form (401)". `fyersGenerateTpin` / `fyersSubmitHoldings`
posted to ccxt with only `Content-Type`; ccxt guards `/fyers/tpin` and
`/fyers/submit-holdings` with `@validate_token`, so every call was a 401 (nginx
07:52:12/13 UTC). They now send `_headers()` (signed `aq-encrypted-key` +
`X-Advisor-Subdomain`). Same class: `angelOneVerifyDis` called the
non-existent `/angelone/verify-dis`, unsigned and without `userEmail`; it now
calls `/angelone/verify-edis` (response shape unchanged: `edis`,
`data.DPId/ReqId/TransDtls`). Pinned by `test/edis_ccxt_auth_headers_test.dart`
(also asserts no ccxt call uses a bare Content-Type header). Tests: Tidi 173/173.

Not changed (follow-up): Node `GET /api/user/holdings/:broker` has 500'd on
every call since 2026-01-01 (`res.json` of an axios response — circular JSON).
Its only caller is the pre-trade SELL filter in `RebalanceReviewPage`, which is
fail-open on non-200; fixing the route would activate an untested filter that
removes SELL legs, so it needs its own tested change.

QA build, screenshot protection off. Signed artifact:
`Tidi-Wealth-3.0.53-156-eDIS-Auth-QA.apk`, version `3.0.53` / code `156`,
signing-certificate SHA-256
`10aceaccabdfcd710d6e7c22778bd33e0a7771e480417dd77bb08a5cbfcc5958`, APK SHA-256
`5f1d4c57a3e4ae62bb00cba9a59b3505bc7101acffea46c934bdf0f554422a4b`.

## 9 October 2026 — 3.0.52 (155): Dhan reconnect dead end fixed

SDK `fec0929`. After backing out of Dhan's login page (or after a failed
connect), the Connect screen's button sent `PUT /sdk/v1/connections/Dhan/
update-credentials`, which the backend refuses (`update_credentials_not_applicable`,
HTTP 400) — every retry failed. The Dhan/AliceBlue/Zerodha/Axis schemas
inherited the `updateCredentials` default; they now use `connect`, so the
button goes straight to the broker's login page (React Native already did).
Includes everything in 3.0.51. Tests: Tidi 170/170, Flutter SDK 212/212.

QA build, screenshot protection off. Signed artifact:
`Tidi-Wealth-3.0.52-155-Dhan-Reconnect-QA.apk`, version `3.0.52` / code `155`,
signing-certificate SHA-256
`10aceaccabdfcd710d6e7c22778bd33e0a7771e480417dd77bb08a5cbfcc5958`, APK SHA-256
`5c1a68b0e946812e509bb2fde9604869ae36438d4b9cf10611d24b529e1eda26`.

## 8 October 2026 — 3.0.51 (154): Prince QA retest build (ICICI, Fyers, #16–#19)

Tidi `6bee333` + `0dd5250`; SDK unchanged at `94b76f2`; ccxt `ca53369b`
deployed 13:29 UTC. ICICI timing/IOC refusals no longer open the EDIS screen;
funding card splits held shares from broker cash; held-back (waiting-for-funds)
legs are named on review and Trade Details; earlier fills beside a retry are
labelled "not ordered again"; Back to Home opens the Home tab with a freshly
read rebalance card. Server: unaffordable targets under an unmet funding ask
return `ADD_FUNDS` instead of "Portfolio is aligned". Details:
`BROKER_TRADING_ARCHITECTURE.md` 2026-10-08 sections. Tests: Tidi 170/170.

QA build with screenshot protection off (`--dart-define=SCREEN_PROTECTION_ENABLED=false`,
same as 3.0.50). Signed artifact:
`Tidi-Wealth-3.0.51-154-Prince-Retry-Visibility-QA.apk`, package
`com.tidi.tidistockmobileapp`, version `3.0.51` / code `154`, signing-certificate
SHA-256 `10aceaccabdfcd710d6e7c22778bd33e0a7771e480417dd77bb08a5cbfcc5958`
(same as 3.0.50), APK SHA-256
`fa4bf8dbc27b4744553216abb3221304d274a0eb377d170750779f9fba6e0e0a`.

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

## 7 October 2026 — 3.0.49 (152): Angel One cautionary-listing parity with AlphaB2B

Includes 3.0.48 (151) Prince broker fixes (SDK `94b76f2`, Zerodha session isolation).

Angel One refuses orders over its API for stocks on the exchange's cautionary
listing ("token is categorised under cautionary listings by the exchange"); the
same order is accepted in the Angel One app. Before this release Tidi showed the
banner but left the customer stuck: no way to record the manual order, and
Check & Retry re-sent the leg to Angel One, which rejected it again.

- **Pre-connect warning.** `showAngelOneCautionaryWarning` (BrokerSelectionPage)
  runs on a first Angel One connect from the broker picker and from
  ManageBrokersPage "connect new". Reconnects and broker switches skip it.
  Originally `2e4885e`, which was never merged to `main`.
- **Trade Details (ExecutionStatusPage).** Each failed cautionary row has a
  **Mark as placed** button. A sheet (`manual_placement_sheet.dart`) asks for the
  shares actually filled (capped at the leg's remaining qty) and the average
  price, then calls `PUT /api/model-portfolio-db-update/manual-placement` with the
  REBALANCE `model_Id`. The server marks the leg executed and books the holding,
  so the next broker-verified Repair no longer offers it. Recorded legs are also
  excluded from the in-screen retry. The banner names the broker, adds step 4
  (mark as placed), and no longer claims "only the above stock(s) require manual
  placement" when other rows failed for another reason (e.g. insufficient funds).
- **Repair review (RebalanceReviewPage).** Repair legs carry ccxt's
  `orderStatusMessage` (db_manager.repair already sends it). A cautionary leg gets
  a "will be rejected again, place it in the broker app" chip plus Mark as placed.
  After recording, the page re-fetches `/rebalance/get-repair`; a leg change
  supersedes the frozen repair plan (version+1), so Execute never sends it again.
  The leg is deliberately NOT dropped client-side: omitting it would not match the
  frozen plan, and a qty-0 reduction is recorded by ccxt as the customer declining
  the stock (`plan_freeze.clamp_frozen_repair_legs`), which would stop it being
  offered even though the customer still needs it.
- No ccxt change was needed: repair rows already carry the rejection reason.

Signed Android artifact: `Tidi-Wealth-3.0.49-152-AngelOne-Cautionary.apk`,
package `com.tidi.tidistockmobileapp`, version `3.0.49` / code `152`, same
signing certificate as 3.0.48 (`10aceacc…5958`), SHA-256
`c47d22263a452aa6fe018cf51d3b80c8a9dd62641e3c0ea04863194cbe083eeb`.
Validation: Tidi 152/152 tests. Real Angel One rejection → manual placement →
Repair re-fetch remains to be verified on a device.

| Date | Change | Source |
|---|---|---|
| 2026-10-07 | 3.0.49+152 Angel One cautionary listing: pre-connect warning, Mark as placed on Trade Details + Repair, plan re-fetch after recording, banner copy fixes. | this commit; ports 2e4885e + 7c73a31 (rewritten for the current manual-placement contract) |
