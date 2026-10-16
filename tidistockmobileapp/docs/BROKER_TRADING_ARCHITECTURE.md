# Broker Setup & Trading Architecture

## 2026-10-16 — Second whitelisted IP (OVH Mumbai) on connect + Manage Brokers

Brokers accept a **primary + secondary** static IP. Route64's Frankfurt PoP
stopped forwarding for ~2 h on 2026-10-16 and every whitelisted-IP broker call
timed out, so the backend now gives each claimed IPv6 customer a second address
(OVH Mumbai, via Docker1). With both whitelisted, either network carries their
orders. Backend: ccxt-india `docs/EGRESS_OVH_PRIMARY_DESIGN.md`. Same behaviour
as web (`BackupStaticIp.js`) and Alphab2bapp (`SecondStaticIp`). Incident record:
prod-alphaquark-github `docs/server_issues/2026-10-16-route64-transit-down-and-arihant-etf-tokens.md`.

- `egress/me` adds `ovh_address`, `ovh_role` (`secondary` = existing customer,
  keep the current IP as primary and add this as the backup; `primary` = newer
  customer) and `ovh_state` (`not_added`/`requested`/`confirmed`/`rejected`).
  `address` (Route64) is unchanged, so older builds keep working.
- `lib/widgets/SecondStaticIp.dart` — `SecondIpEntry` (parsing + role order),
  `SecondStaticIpPanel` (both IPs with copy, state note, "I've added it" →
  `AqApiService.egressOvhAdded` → `POST egress/ovh/added`),
  `BackupStaticIpCard` (Manage Brokers; renders nothing without a second IP).
- `EgressIpCallout` (connect, informational) shows both IPs when present; the
  checkbox reads "both IPs" and ticking it marks the second IP added (never
  blocks the connect). `EgressIpCallout.brokerKeyFor` / `requiresWhitelist`
  are shared with the card.
- `ManageBrokersPage` renders `BackupStaticIpCard` under each connected broker.
- Confirmation is server-side: the next order placement for a `requested`
  broker goes from the OVH address; success → `confirmed`, the broker's exact
  IP-rejection text → `rejected` and the order is resent from Route64.
- Tests: `test/second_static_ip_test.dart`.

## 2026-10-08 — Retry visibility: held-back legs, carried fills, Back to Home (QA #16–#19)

Broker truth for Prince's Dhan `test` run (7 Oct, plan `rbp_c57a65f0…` then
repair `rbp_…` attempt 1): attempt 1 placed PCJEWELLER SELL 13, ESSARSHPNG BUY
10, FOODSIN BUY 2; ESSEX BUY 2 failed (DH-905). IDEA-EQ BUY 7 was held back by
the server (`needsFundsBuys`, `insufficient_funds_after_settlement`) and
offered by Check & Retry as a FUNDING_PENDING leg, where it filled. **Nothing
was ordered twice** — the retry plan held exactly ESSEX + IDEA.

- **#18** `lib/models/held_back_legs.dart` parses `needsFundsBuys` /
  `deferredT1Buys` (cash rows excluded). The review low-funds note names them
  and `ExecutionStatusPage(heldBackLegs:)` shows a "Not placed yet: waiting for
  funds" card on Trade Details.
- **#19** `mergeRecoveryDisplayResults` keeps earlier fills beside a retry by
  design; those rows now carry `carriedForward` (kept through `toApiJson`) and
  render "Placed in the earlier attempt · not ordered again".
- **#16/#17** every "Back to Home" goes through `_backToHome()`: pop to the
  shell, then `requestRebalanceStatusRefresh()`. `HomeScreen` switches to tab 0
  (it previously kept the portfolio tab open) and `PortfolioSummaryCard`
  re-reads status immediately, so the card already shows Retry / Repair.

## 2026-10-08 — ICICI timing refusals are not sell authorization; funding card splits cash from holdings

**ICICI.** `shouldRecoverPortalSellAuthorization` (`lib/models/order_result.dart`)
is the compatibility fallback that opens EDIS recovery when every SELL of a
portal broker fails with zero fill. It now also requires the broker's own
message to be empty/generic (`FAILURE`, `Order rejected`, …) or to name the
authorization rail (`mandate`, `eDIS`, `TPIN`, `DDPI`, `POA`, `sell auth`).
A specific reason is positive evidence of a different cause. Prince
(`prikc1333`, model `test`) added the ICICI mandate after a genuine
"Insufficient Mandate Qty" refusal at 15:14 IST, then got "Orders not allowed
between 15:15 and 15:20" (×2) and "IOC Order for this stock is allowed in
Normal Session only" (15:21, ccxt sends ICICI MARKET as IOC-limit) — and the
app re-opened the EDIS screen each time. Those reasons now surface on the
execution screen instead. Operational note: ICICI orders effectively cannot be
placed after 15:15 IST.

**Funding card.** "Available today" showed the calculation budget (shares
already held in the model + cash), which read as ₹104 of buying power while
Fyers cash was ₹0.90. The card now shows "Already invested in this portfolio"
(`verifiedSecuritiesValue`) and "Cash available at broker"
(`rebalanceContract.funding.availableCash` / `liveAvailableCash`), falling back
to "In this calculation" for older responses. The green "Portfolio is aligned"
over "₹832 still needed" was a server classification bug, fixed in ccxt
`ca53369b` (`INSUFFICIENT_BROKER_BALANCE` / `ADD_FUNDS` when targets are
unaffordable under an unmet explicit funding instruction).

## 2026-10-07 — Zerodha reconnect account isolation (`3.0.48+151`)

The Flutter SDK clears the Zerodha WebView cookie jar, cache and local storage
before loading the Kite login URL. This is deliberately broker-scoped: Zerodha
must allow an explicit account switch after Disconnect/Delete, while other
broker OAuth pages may rely on their existing browser session. The cleanup
completes before `loadRequest`, so no prior Kite page can race the reset.

Root cause: Flutter's OAuth WebView (`d872bf9`, 2026-04-26) used the platform's
shared session without the Zerodha isolation already present in React Native
(`b009aeb`, 2026-09-03). Prince's report exposed the parity gap. SDK source
`94b76f28`; regression coverage pins the cleanup ordering. Device QA must
disconnect Zerodha, reconnect, and confirm that Kite asks for credentials and
accepts a different account.

The release also carries a FYERS credential-entry widget test (App ID, secret,
user ID) and the existing release Crashlytics capture for any device-only
failure.

## 2026-10-05 — ICICI hidden login handoff (`3.0.46+149`)

Before reporting `broker_page_blank`, the Flutter SDK allows one recovery of
ICICI's stalled all-hidden `frmLog` form. It runs only on HTTPS
`api.icicidirect.com/apiuser/login`, requires the broker-owned POST target
`/apiuser/tradelogin` and hidden AppKey/time_stamp/checksum fields, and submits
that same form inside the existing WebView. It neither exchanges credentials
nor marks the broker connected. Navigation generation guards cancel stale
probes; concurrent finish callbacks cannot submit twice. A failed handoff still
reports a visible error, with normal persistence validation preserved.
The source of the device's original script stall is unproven; actual customer
login, whitelist and API-secret pairing must still be retested.

| Date | Change | Release |
|---|---|---|
| 2026-10-05 | One bounded ICICI hidden-form recovery before the positive blank-page error; no connection persistence bypass. | Flutter SDK; Tidi 3.0.46+149 |

## 2026-10-05 — Angel One personal-key connect and callback recovery

Tidi `3.0.45+148` follows the owner-approved September 29 personal-key rollout.
Angel One always opens `Phase3SdkConnectScreen` from broker selection and
Manage Brokers, including when the general SDK flag is disabled. The retired
shared-key schema and Angel One reauth autojump are removed: reconnect opens an
editable API Key / Client Code form so an old platform key cannot be replayed.
`BrokerRegistry` owns setup instructions and the copyable exact callback
`https://ccxtprod.alphaquark.in/angelone/callback`; `EgressIpCallout` includes
`angelone` and requires acknowledgement when the server returns an assignment.
The SDK encrypts and stages the personal key before OAuth. Existing canonical
persistence reread and post-connect model-portfolio housekeeping remain in place.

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

RN and Flutter `WebViewBrokerAuthFlow` capture Angel One `auth_token` callbacks
on three exact HTTPS host/path pairs: `ccxtprod.alphaquark.in/angelone/callback`,
`alphaquark.in/api/deploy/broker/callback`, and
`prod.alphaquark.in/stock-recommendation`. Both personal and legacy shared modes
use this rule independently of the tenant landing URL. A non-empty query or
fragment token is required; userinfo, nonstandard ports, lookalike hosts and
other paths do not match. Exchange request/result bodies are not logged.

Validation: Tidi's form/persistence tests (19), trusted callback tests on
both platforms (2 each), backend personal-key/staging/persistence tests (13),
and RN typecheck pass. Signed APK uses the existing Tidi release certificate.
Real customer login, funds/holdings and controlled-order certification are
pending; mocked checks and an APK build do not establish broker certification.
No customer-data migration or order-placement change is part of this correction.


## 2026-10-01 — visible feedback after sell authorization and inside sheets

Ported from the AlphaPro 3.9.166 field report. Three checks against Tidi:

- **Sell-authorization feedback.** `DdpiAuthPage` already stays open while it
  saves (unlike AlphaPro, which closed first). The confirm button now reads
  "Saving authorization..." on the pre-trade path too, and "Skip for now" is
  disabled while saving. The fresh review opened after a post-failure
  authorization (`RebalanceReviewPage(afterSellAuthorization: true)`) shows
  "Recalculating your orders…" while loading and then a blue note
  (`Key('sell-auth-retry-note')`): nothing new has been placed, review and tap
  Execute.
- **Errors hidden behind sheets.** A page `SnackBar` is painted underneath an
  open modal bottom sheet. Error paths that leave a sheet open now use
  `showSheetNotice` (`lib/widgets/sheet_notice.dart`, a root-overlay card):
  `ReviewBrokerRecordsSheet` migration failures, `BrokerSelectionPage`
  "saved connection could not be confirmed" and "continue without broker"
  failures, and `InvestInPlanSheet` lead-submit and payment-start failures.
  Messages shown after a sheet pops keep using the page SnackBar. The SDK
  execute path was already correct: the Flutter SDK dismisses its overlay on
  every refusal before the page shows its SnackBar, and Tidi mounts no
  `SellAuthGate`, so `sell_auth_declined` cannot occur there.
- **Quick reconnect.** Not applicable — Tidi has no device-unlock reconnect
  screen.

Pinned by `test/sheet_notice_test.dart`.

## 2026-09-30 — Dhan DH-906 recovery and broker-confirmed retry

Dhan's `DH-906 Validate Qty from CDSL` is an explicit sell-authorization
rejection, not a terminal generic failure. ccxt now returns
`SELL_AUTH_REVOKED`, so Tidi opens its in-app Dhan TPIN/eDIS flow with the
failed quantities. A CDSL return URL or user tap is not enough: Tidi polls
`/dhan/edis-status` and requires `edis=true` plus sufficient `aprvdQty` for
every requested SELL before persisting authorization or dispatching again.

The shared order rule is unchanged: all SELL legs are submitted before any
BUY. Zero successful SELLs withhold every BUY as
`DEPENDENT_LEG_NOT_ATTEMPTED`; at least one successful SELL permits the frozen
BUY phase to proceed.

## 2026-09-30 — complete portal-authorization Repair

The immutable Repair plan now includes every still-unfilled leg from the
customer's frozen approval: failed SELL remainders and BUYs previously marked
`DEPENDENT_LEG_NOT_ATTEMPTED`. The shared broker orchestrator still dispatches
SELLs first; zero successful SELLs withhold the BUY phase. Tidi carries
earlier completed rows as display-only context and merges them into the final
Trade Details screen; no completed row is sent again.

## 2026-09-30 — manual reconciliation and Upstox error routing

Customer-triggered model-portfolio recovery sends `refreshAccount: true` to
the shared Repair endpoint. That is the same explicit account reconciliation
used by AlphaB2B: broker evidence must first prove the old attempt terminal;
only then may Tidi open the exact residual Repair plan or return to a fresh
calculation. Passive card polling omits the flag and remains read-only.

Portal brokers continue to submit SELLs before asking for TPIN. The legacy
all-zero-fill compatibility fallback now refuses Upstox `UDAPI1154` and other
unambiguous static-IP/allowlist messages. An egress mismatch is shown as the
broker error it is; the manual EDIS screen is reserved for actual or otherwise
generic sell-authorization failures.

## 2026-09-29 — accepted Upstox orders retain broker truth

Flutter SDK execution rows preserve the broker order id and raw response fields
instead of reducing them to the original request. Tidi therefore renders an
Upstox `OPEN` order as accepted and working, displays the broker-confirmed
`LIMIT | BSE` route and ₹ limit price, and reserves “awaiting confirmation” for
rows that genuinely lack broker acceptance evidence. Repair also refreshes
current broker cash when the review opens; a covered historical funding gap is
shown as **Funds verified — ready to execute**, without the stale Add-funds
button.

## 2026-09-29 — broker-verified Repair request budget

Customer-triggered model-portfolio Repair uses a 45-second HTTP timeout because
`/rebalance/get-repair` may run the bounded account refresh and live broker
order-book verification in one request. Automatic home-card polling retains
the 10-second default. A slow but successful ICICI verification therefore
opens the exact frozen residual orders instead of becoming a client timeout.

## 2026-09-28 — funds and status parity with AlphaB2B

Mobile funds verification calls the same broker-specific ccxt routes and body
shapes as AlphaB2B (`/{broker}/funds`). The nonexistent
`/rebalance/fetch-funds` call, which returned HTTP 405, is removed. Flutter SDK
polling uses the shared evidence-aware status classifier and sends each leg's
exchange; COMPLETE/EXECUTED/TRADED fills settle, while a zero-filled/all-
pending ICICI row remains live.

> **Last updated**: 2026-09-30
> **Covers**: Broker authentication, connection, trading execution across mobile (Flutter), web (React), and backends (aq_backend_github, ccxt-india)
> **Related**: `docs/ARCHITECTURE.md`, `docs/MODEL_PORTFOLIO_MOBILE_ARCHITECTURE.md`

---

## Change Log

| Date | Change | Section(s) |
|------|--------|------------|
| 2026-10-05 | Angel One personal-key form, static-IP setup, fixed callback capture and signed 3.0.45+148 release. | Selection/Manage/Phase3; BrokerRegistry; EgressIpCallout; SDK WebView; `aca4b98` |
| 2026-09-30 | **Dhan broker-confirmed authorization (`3.0.39+142`).** `DH-906 Validate Qty from CDSL` reopens Dhan TPIN/eDIS recovery; callback completion is verified against every SELL's broker-approved quantity before a new dispatch. SELL-first/zero-success BUY withholding is unchanged. | §11, §16, §19, §20 |
| 2026-09-30 | **Complete portal-authorization Repair (`3.0.38+141`).** Frozen Repair retains guarded BUYs with the failed SELL remainder, executes SELL-first, and final status merges prior confirmed legs without resubmission. | §11, §16, §19, §20 |
| 2026-09-30 | **Explicit Repair + Upstox classification (`3.0.37+140`).** Manual recovery invokes account reconciliation, direct status CTAs open verified Repair, and static-IP mismatch responses cannot be relabelled as TPIN failures. | §11, §16, §19, §20 |
| 2026-09-29 | **Broker-confirmed execution and funding presentation (`3.0.36+139`).** Preserve OPEN/order-id/LIMIT/BSE/price response fields and replace stale Repair funding guidance after a successful live cash check. | §11, §19, §20 |
| 2026-09-29 | **Repair timeout parity (`3.0.35+138`).** Explicit Check & Resume waits through the server's live broker verification budget; background polling remains bounded at 10 seconds. | §11, §19, §20 |
| 2026-09-28 | **Investment-preserving funding continuation (`3.0.32+135`).** Tidi removed the client-side reduce-to-funded action. Positive cash requests an affordable fresh calculation; zero cash requests a target-basket attempt. The saved target is unchanged and placement still waits for a separate Accept. | §11, §19, §20 |
| 2026-09-28 | **Portal sell-auth recovery and explicit deferred BUYs (`3.0.32+135`).** Upstox, ICICI Direct, Kotak, HDFC Securities, IIFL Securities, Motilal Oswal, Groww, Axis Securities and AliceBlue now follow AlphaB2B's optimistic pattern: submit SELLs first; when every expected SELL has zero fill and no stronger failure classification, open broker-specific manual eDIS/DDPI recovery. BUY legs withheld behind that phase render as `NOT_ATTEMPTED`, not broker failures. Manual confirmation persists today's flag and opens a fresh protected review; it never replays a consumed frozen plan. | §11, §16, §18 |
| 2026-09-28 | **Cross-broker funds and status parity (`3.0.31+134`).** Every supported broker now uses its real `/{broker}/funds` request shape, and shared status hydration accepts broker fill synonyms while keeping quantity-contradictory ICICI rows pending. Dhan protected-cash ownership is surfaced as portfolio recovery, not a calculation retry. | §11, §19, §20 |
| 2026-09-28 | **Quantity-safe partial-fill and sell-auth recovery (`3.0.30+133`, subsequently narrowed by the portal row above).** Order rows retain requested, filled and unfilled quantities; polling can update a submitted row only by exact broker order id or Publisher tag and cannot replace it with cumulative holdings. Explicit classification remains the default; the later portal-only all-zero-fill compatibility rule is the sole generic-failure exception. | §11, §16 |
| 2026-09-22 | **Server-authoritative sell-auth preflight (`3.0.27+130`).** Flutter `executeAdvice` checks `/sdk/v1/connections/:broker/sell-auth` for equity-delivery sells before placement. A positive Groww/DDPI verdict proceeds; negative or unreadable status retains the visible local gate. | §10, §16 |
| 2026-09-21 | **The SDK OAuth WebView no longer fails silently (Flutter SDK `develop`, `webview_auth_flow.dart`).** Two blank-screen classes from the 2026-09-19 tidi report: (1) Upstox answered the authorization dialog with a raw JSON document (`UDAPI100016 Invalid Credentials`) that the WebView rendered verbatim, Chrome "Pretty print" checkbox included — `_checkForJsonErrorPage` (port of legacy `BrokerAuthPage._checkForJsonErrorPage`) reads `document.body.innerText` on `onPageFinished`, `parseBrokerJsonErrorPage` turns `{status:"error", errors:[…]}` / `{status, message}` into a sentence, and the flow raises `SdkRequestError('broker_page_error', 0, detail)` so `Phase3SdkConnectScreen._onError` drops back to the form with the reason + a broker hint (Upstox: check client_id / Redirect URL; a just-created app can take minutes to propagate — the same key worked 22 min later). (2) ICICI Direct's login is a 370-byte trampoline that JS-POSTs to `tradelogin`; a slow or failed load showed a white page with no message — the WebView phase now draws a `LinearProgressIndicator` + "Loading … login…" from `onProgress`, and a main-frame `onWebResourceError` raises `broker_page_load_failed` with the host + description (sub-resource errors ignored; an error on a callback URL still exchanges). Pinned by SDK `test/broker_page_error_test.dart` (SDK commit `7d151df`; tidi `4fcd8b2`). Server-side findings from the same report are in `prod-alphaquark-github/docs/server_issues/2026-09-21-tidi-sdk-connect-502-icici-checksum-upstox-udapi100016.md`. | §4 Mobile Flow |
| 2026-09-19 | **Upstox token exchange preserves the exact tenant Redirect URL (SDK `develop`).** The Tidi authorize request used `https://tidi.alphaquark.in/stock-recommendation`, but the Flutter SDK omitted `redirectUrl` from `/exchange-token`; the backend therefore redeemed the valid code with its legacy `prod.alphaquark.in` fallback. Upstox requires an exact redirect match and returned HTTP 401, surfaced to the app as `non_json_response (HTTP 502)`. The Flutter and RN WebView flows now carry the original redirect through token exchange; aq_backend `9b3ab6c` also derives the tenant URL when older APKs omit it, so installed builds recover without waiting for an APK update. Release bumped to `3.0.21+124`. | Connect lane; `WebViewBrokerAuthFlow` |
| 2026-09-18 | **A broker rejection now names the cause instead of our error code (`015e232`).** The connect screen rendered `broker_login_url_missing (HTTP 400)` (Upstox) and `broker_persist_failed (HTTP 400)` (ICICI) and nothing else, while the reasons sat in the response body under `upstream`: Upstox `UDAPI100068` *"Check your 'client_id' and 'redirect_uri'; one or both are incorrect."* and Breeze *"Authentication Fail :: Invalid Checksum."* — both self-service fixes in the broker's own developer portal. `_reasonFrom()` mines `detail` first, then `raw['upstream']` (incl. `errors[]` / `data`), so it works against backends that predate the paired `detail` change (aq_backend `439532f`). The human sentence leads; the code moved to a small secondary line. The "Dedicated IP required" panel is KEPT — it is pre-connect setup guidance already scoped to the eight whitelist brokers by `EgressIpCallout._whitelistBrokers`, and hiding it on error would break genuine IP cases. | Connect lane; file reference |
| 2026-09-18 | **A low broker balance no longer hides the rebalance basket (`3.0.17+120`).** Step 3 discarded every leg whenever the calculate contract said `blocking`, including the funding case where the basket was already fitted to available money. It now renders the legs plus the two-choice funding decision (`reduce-to-funded` / add funds), treats a low-allowed-balance note on a successful calculation as informational, never blocks on a market-value shortfall, and always shows the amount still needed. Canonical detail: `MODEL_PORTFOLIO_MOBILE_ARCHITECTURE.md` §2.1. | §11, §19, §20, §21 |
| 2026-09-17 | **Verified persistence before connect success (`3.0.16+119`) + unreadable ≠ brokerless + same-broker token-rotation retry** (port of Alphab2bapp 1d5a943 / feafe73 / 7558458 / 6035f9f, Flutter SDK `verifyPersistedBrokerConnection`). A broker WebView/credential login is no longer treated as a saved connection: the SDK lane (`Phase3SdkConnectScreen`) re-reads `GET /sdk/v1/user/status` and the legacy lane (`BrokerAuthPage` / `BrokerCredentialPage`) re-reads `api/user/getUser` before any success housekeeping; a contradicting record keeps the sheet open with a retry, an unreadable record fails OPEN. `BrokerSelectionPage` no longer fabricates a credential-less "connected" stub after auth. Rebalance broker discovery distinguishes an unreadable canonical record (retry, selection preserved) from a brokerless account (picker). The pre-trade funds probe retries once with fresh canonical credentials when the token rotated under the same broker before declaring "Session Expired". | §4 (Mobile Flow — persistence verification), §9, §15, §19, §21 |
| 2026-09-14 | **Release A Publisher safety parity (`2.9.12+98`)** — Zerodha MP execution always uses the pinned SDK, with prepare-only intent, fresh customer authorization and atomic exact-leg dispatch grant for every SELL/BUY batch; backend reconciliation owns completion and legacy handoffs fail closed. The obsolete execution flag is not a runtime or CI prerequisite. | §10–11, §17, §19 |
| 2026-08-12 | **Flutter SDK broker + guarded Zerodha Publisher port** — connection and reconnection can now use the common Flutter SDK; the SDK scope is bound to the canonical AQ email through the mint service; broker-specific help, OAuth redirects, credential prefill, and dedicated-IP claims were ported. A separately gated model-portfolio lane uses exact-tag Kite Publisher reconciliation and never falls into the legacy direct-retry path. | §3–5, §10–11, §17–18 |
| 2026-07-24 | **Corrected stale "EDIS/DDPI is Web Only" claim** — `DdpiAuthPage.dart` (905 lines, pre-existing) actually implements a unified EDIS/DDPI/TPIN flow for Zerodha (OAuth WebView), Dhan/Fyers (TPIN HTML-form WebViews), Angel One (CDSL form WebView), and a manual fallback for other brokers. No code change; corrected the section heading, ToC entry, and "### Mobile" content to match reality. | §16 |

---

## Table of Contents

1. [Overview](#1-overview)
2. [Supported Brokers](#2-supported-brokers)
3. [Broker Connection Architecture](#3-broker-connection-architecture)
4. [OAuth-Based Broker Flow](#4-oauth-based-broker-flow)
5. [Credential-Based Broker Flow](#5-credential-based-broker-flow)
6. [DummyBroker (Manual Execution)](#6-dummybroker-manual-execution)
7. [Broker Data Storage](#7-broker-data-storage)
8. [Broker Resolution Priority](#8-broker-resolution-priority)
9. [Broker Change Flow](#9-broker-change-flow)
10. [Trading Execution Pipeline](#10-trading-execution-pipeline)
11. [Model Portfolio Rebalance Trading](#11-model-portfolio-rebalance-trading)
12. [Stock Recommendation Trading](#12-stock-recommendation-trading)
13. [GTT (Good Till Triggered) Orders](#13-gtt-good-till-triggered-orders)
14. [Holdings & Portfolio Fetching](#14-holdings--portfolio-fetching)
15. [Token Lifecycle & Expiry](#15-token-lifecycle--expiry)
16. [EDIS / DDPI / TPIN](#16-edis--ddpi--tpin)
17. [Publisher SDK](#17-publisher-sdk)
18. [Mobile vs Web Broker Differences](#18-mobile-vs-web-broker-differences)
19. [Error Handling & Edge Cases](#19-error-handling--edge-cases)
20. [API Endpoint Reference](#20-api-endpoint-reference)
21. [File Reference](#21-file-reference)

---

## 1. Overview

The broker system enables users to connect their brokerage accounts (Zerodha, Angel One, Upstox, etc.) to execute trades programmatically. The architecture follows a layered pattern:

```
Mobile/Web App
    │
    ├── Broker Selection (UI)
    ├── Broker Auth (OAuth / Credentials)
    │
    ▼
AQ Backend (Node.js - server.alphaquark.in)
    │
    ├── Stores broker credentials (encrypted in MongoDB)
    ├── Manages connection status
    ├── Routes trade requests
    │
    ▼
ccxt-india (Python - ccxtprod.alphaquark.in)
    │
    ├── Unified order placement API
    ├── Broker-specific adapters (12+ brokers)
    ├── Holdings/positions/funds fetching
    ├── Rebalance calculation & execution
    └── GTT order management
```

---

## 2. Supported Brokers

### Full Integration (Order + Holdings + Auth)

| Broker | Auth Type | GTT Support | Mobile | Web |
|--------|-----------|-------------|--------|-----|
| Zerodha | OAuth | Full (single + OCO) | Yes | Yes + Publisher SDK |
| Angel One | OAuth | Partial | Yes | Yes |
| Upstox | OAuth | Full (single + OCO) | Yes | Yes |
| Dhan | Partner OAuth | Partial | Yes | Yes |
| Fyers | OAuth | Single-leg only | Yes | Yes + Publisher SDK |
| ICICI Direct | OAuth + app keys | No | Yes | Yes |
| Kotak | Credential | No | Yes | Yes |
| HDFC Securities | OAuth + app keys | No | Yes | Yes |
| IIFL Securities | Credential | No | Yes | Yes |
| AliceBlue | Partner OAuth | No | Yes | Yes |
| Motilal Oswal | OAuth + app key | No | Yes | Yes |
| Groww | API token + TOTP seed | No | Yes | Yes |
| Axis Securities | OAuth | No | Yes | Yes |
| DummyBroker | None | N/A | Yes | Yes |

### Token Expiry by Broker

| Broker | Token Lifetime | Refresh Method |
|--------|---------------|----------------|
| Zerodha | ~24 hours | Re-OAuth daily |
| Angel One | ~24 hours | Re-OAuth daily |
| Upstox | ~26 hours (3:45 AM next day) | Re-OAuth |
| IIFL | 8 hours | Re-auth with credentials |
| Dhan | Long-lived | Credential-based |
| Others | ~24 hours | Varies |

---

## 3. Broker Connection Architecture

### System Flow

```
┌──────────────────────────────────────────────────────────────────────┐
│                        CLIENT (Mobile / Web)                          │
│                                                                       │
│  BrokerSelectionPage / AllBrokerList.js                               │
│    │  Shows grid of broker logos                                      │
│    │  User taps broker → routes to auth                               │
│    │                                                                  │
│    ▼                                                                  │
│  BrokerAuthPage (Mobile) / Per-Broker Connection Components (Web)    │
│    │  OAuth: Opens broker login URL in WebView/browser                │
│    │  Credential: Shows form for API key + secret                     │
│    │                                                                  │
│    ▼                                                                  │
│  Auth callback → Extract token/code → Send to backend                 │
└──────────────────────────────┬────────────────────────────────────────┘
                               │
                               ▼
┌──────────────────────────────────────────────────────────────────────┐
│                    AQ BACKEND (server.alphaquark.in)                   │
│                                                                       │
│  PUT /api/user/connect-broker                                         │
│    │  Stores credentials in MongoDB user document                     │
│    │  Updates user_broker, connect_broker_status                      │
│    │  Encrypts sensitive fields (AES)                                 │
│    │                                                                  │
│    ▼                                                                  │
│  POST /rebalance/change_broker_model_pf (if model PF subscriber)     │
│    │  Creates new model_portfolio_user record for new broker          │
│    │  Old broker records preserved                                    │
│    │  New subscriberExecution entry: { user_broker, status: toExecute}│
└──────────────────────────────────────────────────────────────────────┘
                               │
                               ▼
┌──────────────────────────────────────────────────────────────────────┐
│                    ccxt-india (ccxtprod.alphaquark.in)                 │
│                                                                       │
│  Token generation / validation endpoints                              │
│    POST /{broker}/gen-access-token                                    │
│    POST /{broker}/login-url                                           │
└──────────────────────────────────────────────────────────────────────┘
```

---

## 4. OAuth-Based Broker Flow

**Brokers**: Zerodha, Angel One, Upstox, Fyers, Groww, Axis, AliceBlue

### Mobile Flow

```
1. User selects broker on BrokerSelectionPage
2. BrokerAuthPage constructs OAuth URL:
   - Zerodha: https://kite.zerodha.com/connect/login?v=3&api_key={key}
   - Angel One: SmartAPI OAuth URL
   - Upstox: https://api.upstox.com/v2/login/authorization/dialog
3. Opens URL in WebView (webview_flutter)
4. User logs into broker, authorizes app
5. Broker redirects to callback URL with auth code
6. WebView detects redirect, extracts code from URL
7. Mobile sends code to backend:
   POST /{broker}/gen-access-token { request_token: code }
8. ccxt-india exchanges code for access_token with broker API
9. Access token stored in MongoDB user document
10. Mobile VERIFIES the save (below), THEN shows success and navigates back

Redirect URL for mobile:
  Configured per broker (e.g., https://server.alphaquark.in/api/trading/angelone/callback)
```

#### Persistence verification before success (2026-09-17)

Step 5 landing (the broker callback) proves the **broker** accepted the login,
not that AlphaQuark **saved** the session. Kite can re-authenticate from
still-valid cookies, so an exchange that never persisted looks identical to one
that did; a production account advanced into rebalance with Zerodha in local
state while the database still named Groww with an expired token (Alphab2bapp
`1d5a943`, same day). Both mobile lanes now re-read the canonical record before
ANY post-success housekeeping (cache invalidation, `saveSessionTime`,
`changeBrokerModelPortfolio`, the success splash, `ReviewBrokerRecordsSheet`,
`Navigator.pop(true)`):

| Lane | Reader | Where |
|---|---|---|
| SDK (`USE_SDK_BROKER_FLOW=true`, production) | `AqSdkClient.verifyPersistedBrokerConnection(broker)` → `GET /sdk/v1/user/status` (session-bound, tenant resolved server-side) | `Phase3SdkConnectScreen._verifyPersisted` |
| Legacy (`USE_SDK_BROKER_FLOW=false`) | `verifyLegacyPersistedBrokerConnection` → `AqApiService.readUserDetails` (`api/user/getUser`, cache bypassed) | `lib/utils/broker_persistence_check.dart`, called from `BrokerAuthPage._onConnectionSuccess` + `BrokerCredentialPage._onConnectionSuccess` |

Policy (identical in both lanes, pinned by `test/broker_connection_verification_test.dart`
and the SDK's `test/connection_verification_test.dart`):

- **Verified** — `connect_broker_status == "connected"`, canonical broker
  (`primary_broker || user_broker`) matches (alias-aware: `angelone`, `Hdfc`,
  `Kotak Neo`), and when `connected_brokers[]` exists the slot for this broker
  is not `expired`/`disconnected` → proceed.
- **Contradicted** (record READ, names another broker / not connected) →
  **fail CLOSED**: error banner "Connection could not be verified … retry now
  or reconnect later", OAuth phase cleared, sheet stays open, **no
  `pop(true)`**. Unlike the RN legacy lane (whose modals dismiss before the
  callback), tidi's legacy pages own their route, so both lanes are fully
  blocking.
- **Unreadable** (network / 404 / 5xx / bad body) → **fail OPEN**: proceed and
  log. Unreadability is no evidence either way; blocking on it converts any
  read-path defect into a fleet-wide inability to connect (what happened to
  the first RN cut). The rebalance-entry gate re-reads canonical state before
  any order path and remains the backstop.
- The one retry (450 ms) covers only the idempotent read — never the
  single-use OAuth request token.
- `noBrokerRequired` is NOT consulted (it is a preference, not connection
  state; the backend clears it on connect — `aq_backend_github 8273ee4`).

`BrokerSelectionPage._onBrokerTap` then re-reads `/api/user/brokers` (cache
invalidated, one bounded retry) and returns the connected slot. It **no longer
fabricates** a credential-less `status: 'connected'` `BrokerConnection` when
the slot is missing — it stays in the modal with "could not be confirmed yet,
tap again to retry". That stub was exactly the "login ≠ saved" path.

#### WebView page failures are surfaced, not blank (2026-09-21)

Between steps 3 and 5 the SDK lane (`aq_mobile_sdk` `WebViewBrokerAuthFlow`)
used to render only the raw WebView. Two things a broker page does instead of a
login form now produce a message on the connect screen (via
`Phase3SdkConnectScreen._onError`, which drops back to the credential form with
the reason on top):

| What the broker did | Detection | Error raised |
|---|---|---|
| Answered the OAuth dialog with a JSON error document (Upstox `{"status":"error","errors":[{"errorCode":"UDAPI100016","message":"Invalid Credentials"}]}`; Zerodha `{"status":"error","message":"Invalid or expired …"}`) — the WebView showed the JSON verbatim with Chrome's "Pretty print" checkbox | `onPageFinished` → `document.body.innerText` → `parseBrokerJsonErrorPage` (first `{` … last `}`, ≤ 4 KB, `status:"error"` / `errors[]`); never on a callback URL | `broker_page_error` — *"Invalid Credentials (UDAPI100016). Check that the API key belongs to your Upstox app and that the Redirect URL … If you just created or edited the app, wait a few minutes and try again."* |
| Main-frame load failed (DNS / TLS / timeout / offline) — ICICI Direct's `apiuser/login` is a 370-byte trampoline that JS-POSTs to `tradelogin`, so a stalled second hop was a white page | `onWebResourceError` with `isForMainFrame != false`; sub-resource errors ignored; an error ON a callback URL still exchanges | `broker_page_load_failed` — *"The ICICI Direct login page could not be loaded (api.icicidirect.com): <description>. Check your internet connection and try again."* |
| Still loading | `onProgress` → thin `LinearProgressIndicator` + "Loading ICICI Direct login…" over the WebView until 100 % | — |

Both errors fire at most once per attempt (`_pageErrorRaised`) and never after
the exchange started (`_exchanged`). Pinned by the SDK's
`test/broker_page_error_test.dart`. The legacy lane (`BrokerAuthPage`) already
had `_checkForJsonErrorPage`; this brings the SDK lane to the same behaviour.

### Web Flow

```
1. User clicks broker in AllBrokerList.js
2. Frontend generates nonce/state:
   POST /api/user/registerCallback { nonce, broker }
3. Opens broker OAuth URL in new window/popup
4. User authorizes
5. Broker redirects to callback URL with code
6. Backend callback handler exchanges code for token
7. Stores token in MongoDB, writes to Firebase (for nonce match)
8. Frontend polls Firebase for nonce resolution
9. On match, shows connected state
```

---

## 5. Credential-Based Broker Flow

**Brokers**: ICICI Direct, Kotak, HDFC, IIFL, Motilal Oswal, Dhan

```
1. User selects broker → shows credential form
2. User enters: API Key, Secret Key, Client Code (varies by broker)
3. Mobile/Web sends credentials:
   PUT /api/user/connect-broker {
     broker: "icici",
     apiKey: "...",
     secretKey: "...",
     clientCode: "..."
   }
4. Backend encrypts credentials (CryptoJS AES, key: "ApiKeySecret")
5. Stores in MongoDB user document
6. Backend validates credentials by calling broker API
7. Returns success/failure
```

---

## 6. DummyBroker (Manual Execution)

DummyBroker represents "continue without connecting a real broker". It allows users to:
- View model portfolio allocations
- See rebalance calculations
- Manually enter order quantities
- Record orders without broker API execution

### Key Rules

- DummyBroker is treated as a valid broker throughout the system
- Has its own `subscriberExecution` entries (independent from real brokers)
- No cross-reference with live broker holdings (shows DB data as-is)
- User can edit quantities before confirming
- Execution is recorded but not sent to any broker API
- Always pass DummyBroker as `BrokerConnection` through the flow to prevent re-prompting

---

## 7. Broker Data Storage

### MongoDB User Document (AQ Backend)

```javascript
{
  email: "user@example.com",
  user_broker: "Zerodha",              // Currently active broker
  connect_broker_status: true,          // Is any broker connected?
  connected_brokers: [
    {
      broker_name: "Zerodha",
      connected: true,
      token_expire: "2026-03-29T09:15:00Z"
    },
    {
      broker_name: "DummyBroker",
      connected: true
    }
  ],

  // Zerodha-specific
  zerodha_access_token: "encrypted_token",
  zerodha_api_key: "api_key",

  // Angel One-specific
  angelone_access_token: "encrypted_token",

  // Credential-based (ICICI, etc.)
  apiKey: "encrypted_key",
  secretKey: "encrypted_secret",
  clientCode: "encrypted_code",

  // Additional fields
  jwtToken: "session_token",
  token_expire: "ISO_date",
  ddpi_status: "approved/pending",    // For sell authorization
  my2Pin: "encrypted_pin"             // IIFL-specific
}
```

### Mobile Secure Storage

```dart
// Stored after broker connection
user_broker: "Zerodha"
connect_broker_status: "true"
// (broker credentials NOT stored on device — only on server)
```

---

## 8. Broker Resolution Priority

When the system needs to determine which broker a user is connected to:

```
1. user_broker from getUserDetails() API response
   └── This is the single source of truth (matches prod web behavior)

2. primary_broker field (for multi-broker support)
   └── Future-proofing; rarely set currently

3. First "connected: true" entry in connected_brokers[] array
   └── Fallback if user_broker is null

4. DummyBroker
   └── Final fallback if nothing else is connected
```

This priority is implemented in `RebalanceStatusService.dart` (mobile) and `MultiBrokerContext` (web).

---

## 9. Broker Change Flow

When a user connects a new broker while already having a model portfolio subscription:

```
User connects Dhan (was previously on DummyBroker)
    │
    ├── BrokerAuthPage._onConnectionSuccess()
    │
    ├── POST /rebalance/change_broker_model_pf
    │   {
    │     user_email: "user@x.com",
    │     user_broker: "Dhan",
    │     model_name: "Conservative"
    │   }
    │
    ├── Backend creates NEW model_portfolio_user record for Dhan
    │   - Empty holdings (user_net_pf_model starts fresh)
    │   - Subscription amount copied from last record
    │   - Old DummyBroker record preserved (not deleted)
    │
    ├── subscriberExecutions: new entry added
    │   { user_email: "user@x.com", user_broker: "Dhan", status: "toExecute" }
    │   (only_if_not_exists prevents overwriting if entry already exists)
    │
    └── Mobile app refreshes → Card shows "Rebalance Pending" for Dhan
        (DummyBroker card would still show "Already Aligned" if it was)
```

**Critical**: `user_changed_broker` in ccxt-india does NOT push stale subscription amounts to existing broker records. Only new records get the subscription amount.

### Broker Disconnect

When a user disconnects a broker via `ManageBrokersPage`:

```
User taps "Remove" on connected broker
    │
    ├── AqApiService.disconnectBroker(email, broker)
    │   (calls multiple ccxt-india endpoints internally)
    │
    ├── CacheService.invalidateByPrefix('aq/')  ← clears ALL aq-related caches
    │   (ensures no stale broker data across any page)
    │
    ├── Local state updated immediately
    │
    ├── If no brokers remain → setNoBrokerPreference(true)
    │
    └── PopScope returns _brokersChanged=true to calling page
        (triggers refresh in BrokerSelectionPage._fetchConnectedBrokers)
```

### Continue Without Broker — Error Handling

`BrokerSelectionPage._handleContinueWithoutBroker()` now validates HTTP response status codes from both `saveNoBrokerRequired` and `changeBrokerModelPortfolio`. Non-2xx responses throw an exception caught by the error handler, showing a user-friendly message instead of silently failing.

---

## 10. Trading Execution Pipeline

### Unified Order Flow

```
Client (Mobile / Web)
    │
    │  Order payload: { symbol, qty, price, orderType, transactionType }
    │
    ▼
ccxt-india: POST /order/place
    │
    ├── UnifiedOrderRequest validation (dataclass)
    │   - symbol, exchange (NSE/BSE/NFO), transaction_type (BUY/SELL)
    │   - order_type (LIMIT/MARKET/SL/SL_M/GTT/GTT_OCO)
    │   - quantity, price, trigger_price, product_type (CNC/MIS/NRML)
    │
    ├── OrderManager.place_order()
    │   - Resolves broker from user credentials
    │   - Validates margin/funds if needed
    │
    ├── Broker-specific adapter
    │   - Zerodha → kiteconnect API
    │   - Angel One → SmartAPI
    │   - Upstox → /v2/order/place
    │   - (etc.)
    │
    └── Response: { orderId, status, message }
```

### Order Types Supported

| Order Type | Description | Brokers |
|-----------|-------------|---------|
| MARKET | Execute at current price | All |
| LIMIT | Execute at specified price | All |
| SL (Stop-Loss) | Trigger at stop price, execute at limit | All |
| SL_M (Stop-Loss Market) | Trigger at stop price, execute at market | Most |
| GTT (Good Till Triggered) | Conditional: trigger when price hits target | Zerodha, Upstox, Fyers |
| GTT_OCO (One-Cancels-Other) | Two conditions: take-profit + stop-loss | Zerodha, Upstox |

---

## 11. Model Portfolio Rebalance Trading

### Calculation Phase

```
POST /rebalance/calculate
{
  user_email: "user@x.com",
  model_name: "Conservative",
  user_broker: "Dhan",
  rebalance_flag: 0          // 0=full, 1=2% threshold
}

Response:
{
  orders: [
    { symbol: "RELIANCE", action: "BUY", qty: 5, price: 2450.00 },
    { symbol: "TCS", action: "SELL", qty: 3, price: 3800.00 }
  ],
  total_buy_value: 12250.00,
  total_sell_value: 11400.00,
  net_investment: 850.00
}
```

The real response also carries the canonical decision contract
(`rebalanceContract`) and a funding block (`additionalFundsRequired`,
`fundingGapToday`, `fundingAdjusted`, `marginProjection`). **A funding
shortfall never hides the basket**: the legs render and the customer is shown
how much more is needed. The continuation choice asks Calculate for a fresh
server-approved frozen plan while preserving investment intent; it never
writes today's cash as the subscription. The full signal→behaviour table and
the model-admitted buying-power fallback chain are in
`MODEL_PORTFOLIO_MOBILE_ARCHITECTURE.md` §2.1.

### Execution Phase

**Real Broker:**
```
POST /rebalance/process-trade
{
  user_email: "user@x.com",
  model_name: "Conservative",
  user_broker: "Dhan",
  orders: [ ... ]           // From calculate response
}

→ ccxt-india places orders via broker API
→ Updates subscriberExecution status:
   - All succeed → "executed"
   - Some succeed → "partial"
   - All fail → stays "toExecute" (NOT "partial")
   - Processing → "pending"
```

**DummyBroker:**
```
User manually edits quantities on RebalanceReviewPage
→ Confirms orders
→ POST /rebalance/process-trade with user_broker: "DummyBroker"
→ Orders recorded in DB (not sent to any broker API)
→ Status set to "executed"
```

### Execution Status Lifecycle

```
toExecute ──[user triggers rebalance]──► pending
    │                                       │
    │                                  ┌────┴────┐
    │                                  ▼         ▼
    │                              executed    partial
    │                                          │
    │                                          ▼
    │                              [user retries] → pending → executed
    │
    ├──[modify investment]──► toExecute (status reset)
    └──[change broker]──► toExecute (new broker entry)
```

The status screen treats a submitted order batch as immutable execution identity,
not as a holdings snapshot. Each row preserves `quantity`, `filledShares`, and
`unfilledShares`; broker polling may merge status only through an exact broker order
id or Publisher tag. A row such as 4 filled of 6 therefore remains one partially
filled six-share order with two remaining, and cumulative portfolio holdings cannot
inflate or replace it. A terminal-looking broker status with a non-zero pending
quantity remains open. The waiting symbol and overall completion state are derived
from these rows rather than stale counters.

Sell-authorization recovery is normally classification-driven. The named portal
brokers also use the narrow all-SELL-zero-fill fallback described in §16 because
their APIs may return only a generic failure enum. A successful recovery opens
a fresh protected review, whose server calculation accounts for current
holdings and prior fills. Network failures and unrelated broker rejections do
not trigger authorization UI or duplicate an already filled quantity. In
particular, Upstox `UDAPI1154`, “static IP restriction,” whitelist and request-
origin-IP mismatch messages remain egress configuration errors and never open
the TPIN screen.

---

## 12. Stock Recommendation Trading

### Web Flow (AlphaQuark)

```
Advisor creates recommendation
    → Sent to subscribers via email/WhatsApp/push
    → User sees recommendation in StockRecommendation.js
    → Adds to cart (NewStockCard.js)
    → Reviews in ReviewTradeModel.js
    → Executes via broker API or Publisher SDK
    → Status tracked via orderService.js
```

### Mobile Flow (TidiStock)

```
Recommendations appear in Advisory tab (subscription-gated)
    → StockRecommendationPage.dart shows LIVE recommendations
    → User taps recommendation
    → (Currently view-only in mobile — execution is web-only for recommendations)
```

**Key difference**: Stock recommendation trading execution is fully implemented in web, but mobile currently shows recommendations for viewing only. Model portfolio rebalance trading is fully implemented on both.

---

## 13. GTT (Good Till Triggered) Orders

GTT orders are conditional orders that execute when a price condition is met.

### Types

| Type | Description | Conditions |
|------|-------------|------------|
| Single-leg GTT | Execute when price hits trigger | 1 trigger price |
| OCO (One-Cancels-Other) | Take-profit OR stop-loss | 2 trigger prices |

### Support Matrix

| Broker | Single-Leg | OCO |
|--------|-----------|-----|
| Zerodha | Full | Full |
| Upstox | Full | Full (MULTIPLE type) |
| Fyers | Full | No |
| Angel One | Partial | No |
| Dhan | Partial (Forever Orders) | No |
| Others | No | No |

### API

```
POST /gtt/place
{
  userId: 123,
  brokerName: "zerodha",
  symbol: "SBIN",
  exchange: "NSE",
  transactionType: "BUY",
  quantity: 100,
  product: "D",               // Delivery
  entryTriggerPrice: 450.00,
  entryTriggerType: "BELOW",
  targetPrice: 480.00,        // OCO take-profit
  stoplossPrice: 420.00       // OCO stop-loss
}
```

---

## 14. Holdings & Portfolio Fetching

### From Broker (Real-Time) — Production Endpoint

Mobile uses the aq_backend multi-broker holdings endpoint:

```
GET /api/user/holdings/:broker?email={userEmail}

Response:
{
  "success": true,
  "data": {
    "broker": "Zerodha",
    "holdings": [
      { "tradingsymbol": "RELIANCE", "quantity": 10, "averagePrice": 2400, "lastPrice": 2450 },
      { "tradingsymbol": "TCS", "quantity": 5,  "averagePrice": 3700, "lastPrice": 3800 }
    ]
  }
}
```

**Critical parser note** (`RebalanceReviewPage._parseBrokerHoldings`, lines 1594-1619):
The response is nested `data.holdings`, NOT top-level `holdings`. Parser must
handle this shape explicitly — a naive `data['holdings'] ?? data['data']` chain
will short-circuit on the Map and produce an empty holdings map, which then
causes every SELL order to be filtered out in the rebalance flow.

Supported shapes (in order of specificity):
1. `{ data: { holdings: [...] } }` ← real backend response
2. `{ data: [...] }`
3. `{ holdings: [...] }`

Symbol matching uses both original and normalized forms (stripped `-EQ`, `.NS`,
`.BSE` suffixes) to handle broker-specific naming conventions.

**Sell filter safety**: the client-side sell filter ONLY runs when the parsed
holdings map is non-empty. An empty map is treated as "unexpected format" and
the client trusts server-side validation instead of dropping all sells.

### From Model Portfolio DB

```
GET /rebalance/user-portfolio/latest/{email}/{model}?broker={broker}

Response: {
  user_net_pf_model: [
    {
      order_results: [
        { symbol: "RELIANCE", qty: 10, buy_price: 2400 },
        { symbol: "TCS", qty: 5, buy_price: 3700 }
      ]
    }
  ],
  subscription_amount_raw: [
    { amount: 50000, dateTime: "2026-03-01" }
  ]
}
```

### Holdings Cross-Reference (Rebalance Step 2)

For real brokers:
```
DB holdings (from user-portfolio/latest)
    + Broker holdings (from get-holdings)
    → finalQty = min(modelQty, brokerQty) per stock
    → Stocks in model but not in broker → qty=0 → filtered out
```

For DummyBroker:
```
DB holdings shown as-is (no cross-reference)
```

---

## 15. Token Lifecycle & Expiry

### Flow

```
User connects broker → Token stored in MongoDB with expiry timestamp
    │
    ├── On each trade request: check token_expire
    │   ├── Valid → proceed with trade
    │   └── Expired → return error, prompt reconnection
    │
    ├── Web: TokenExpireBrokarModal shows reconnect dialog
    ├── Mobile: BrokerAuthPage prompted
    │
    └── Cron job (AQ backend): scans for expiring tokens
        → Sends push notification to reconnect
```

### Reconnection

Users must re-authenticate with their broker daily (for OAuth brokers). This is a broker-imposed limitation (e.g., Zerodha tokens expire at end of trading day).

### Same-broker OAuth refresh invariant (2026-09-17)

Broker identity equality is not credential freshness proof. After a reconnect
the broker name is unchanged but the token rotated; a funds probe that reuses a
`BrokerConnection` snapshot captured **before** the login (the cached
`_connectedBroker` in `RebalanceReviewPage`, or a sheet result built from a
stale list) fails auth and was classified "Session Expired" seconds after a
successful reconnect (RN `6035f9f`; on RN the trigger was a parallel
`getUser`/funds race, on tidi it is the cached snapshot).

`RebalanceReviewPage._executeRebalance` funds check now: on `status 1|2`,
`_readCanonicalCredentials(broker)` re-reads `api/user/getUser` (cache
bypassed); if the record still names this broker as connected **and**
`jwtToken` differs from the probed one, the probe is repeated with the fresh
credentials and `_connectedBroker` is replaced. Only if that also fails does
`_showTokenExpiredDialog` open. Pinned by the "Same-broker OAuth refresh
invariant" group in `test/broker_connection_verification_test.dart`.

Server-side (deployed same day, reaches every installed build): `/api/user/*`
responses now carry `Cache-Control: no-store` and no ETag
(`aq_backend_github 8941604`), so no client can revalidate `getUser` into an
empty 304 body. Dart `http` never cached, so tidi was not exposed to the RN
OkHttp variant, but the header now protects both.

---

## 16. EDIS / DDPI / TPIN

**Requirement**: SEBI mandates that SELL orders for delivery holdings require explicit authorization via EDIS (Electronic Delivery Instruction Slip) or DDPI (Demat Debit and Pledge Instruction).

### Web Implementation

```
User places SELL order for delivery holdings
    → DdpiModal.js checks ddpi_status
    │
    ├── DDPI approved → Proceed with sell
    ├── DDPI not approved → Show TPIN authorization flow
    │   → Redirect to broker's EDIS/CDSL page
    │   → User enters TPIN (T+1 authorization)
    │   → Return and retry sell
    │
    └── Zerodha: /edis/generate-tpin
        Angel One: SmartAPI EDIS endpoint
        Others: Broker-specific CDSL flow
```

### Mobile

> **Corrected 2026-07-24** — this section previously claimed EDIS/DDPI was "not
> implemented" on mobile ("Web Only"). That was stale: `DdpiAuthPage.dart`
> `DdpiAuthPage.dart` is the unified EDIS/DDPI/TPIN authorization page. It is
> invoked before dispatch for live-check/in-app brokers and immediately after
> an all-zero-fill SELL refusal for portal-authorized brokers.

Per-broker flows implemented in `lib/components/home/portfolio/DdpiAuthPage.dart`:

```
User attempts SELL orders for delivery holdings
    → RebalanceReviewPage checks the broker class
    │
    ├── Zerodha / Angel One / Dhan: live check; authorize in-app if negative
    ├── Fyers: use today's flag; otherwise authorize in its WebView
    └── Portal brokers: do not pre-block; submit SELL phase first
        │
        ├── any SELL succeeds or a stronger rejection exists → normal result UI
        └── every expected SELL has zero fill and only generic/auth failures
            → push DdpiAuthPage(postFailure: true)
        │
        ├── Zerodha:   POST zerodha/auth-sell → returns auth_url
        │              → open in WebViewController → detect OAuth callback
        ├── Dhan:      POST dhan/generate-tpin → POST dhan/enter-tpin (ISIN-aware)
        │              → renders the returned EDIS HTML form in a WebView
        ├── Fyers:     POST fyers/tpin → POST fyers/submit-holdings
        │              → renders the returned HTML form in a WebView
        ├── Angel One: POST angelone/verify-dis → CDSL HTML form (DPId/ReqId/
        │              TransDtls) → rendered in a WebView
        └── Portal:    Broker-specific manual instructions + DDPI standing-
                       authorization banner + confirmation checkbox
```

The portal set is Upstox, ICICI Direct, Kotak, HDFC Securities, IIFL
Securities, Motilal Oswal, Groww, Axis Securities and AliceBlue. ccxt stamps
generic all-SELL failures as `SELL_AUTH_REQUIRED` only when all expected SELLs
are present, every one has zero fill, and no row is already classified as token
expiry, low funds, rate limit, restricted scrip or ambiguous broker outcome.
Tidi additionally excludes explicit static-IP/whitelist wording from its
compatibility fallback so an older backend response cannot misroute Upstox
`UDAPI1154` to EDIS.
Dependent BUYs are returned as terminal `NOT_ATTEMPTED` rows with
`DEPENDENT_LEG_NOT_ATTEMPTED`; the execution screen shows them in grey and does
not imply the broker rejected them. After authorization, broker verification
builds one immutable remaining Repair basket containing those guarded BUYs and
the exact failed SELL remainders. Execution sorts SELLs first; another SELL
failure withholds every BUY again.

EDIS status is persisted via `PUT /api/update-edis-status` only after the user
ticks the confirmation. The app then opens a fresh protected rebalance review,
matching AlphaB2B. The prior plan is consumed even when all sells were rejected,
so directly resubmitting it would correctly fail with `PLAN_ALREADY_CONSUMED`.
The fresh review is opened with `afterSellAuthorization: true`, so it says
"Recalculating your orders…" while loading and then states that nothing new
has been placed until the customer taps Execute.
If an earlier phase already completed a leg, Tidi carries that row only for the
final cumulative display and never adds it to the new execution request.

---

## 17. Publisher SDK

**Brokers**: Zerodha (web and guarded Flutter lane), Fyers (web/native legacy lane)

Publisher SDK opens broker-owned confirmation UI. Flutter mounts AqSdkScope and
ExecuteAdviceOverlay above the Navigator; the SDK session is minted for the canonical
AQ email with a Firebase ID token and tenant header.

```
Frozen /rebalance/calculate result
    → RebalanceReviewPage passes exact legs + uniqueId + planId
    → SDK records a protected exact-tag intent
    → SELL Kite baskets open first
    → backend confirms every expected sell tag and full fill
    → SDK refreshes Zerodha buying power
    → if short: Stop/Retry, or informed Continue for settlement risk
    → BUY Kite baskets open
    → exact tags are reconciled and finalized server-side
    → paused/rejected quantities return to Portfolio / Repair
```

The Publisher lane never recalculates quantities and never uses the legacy direct-retry
button. NOT_SUBMITTED rows are displayed as failed/action-required; the user returns
to the portfolio and uses Repair. As of Release A, Zerodha model-portfolio execution
always uses this guarded SDK lane; there is no production execution flag that can
silently restore the legacy Publisher handoff. `USE_SDK_BROKER_FLOW` remains a
separate connection-UI rollout control.

---

## 18. Mobile vs Web Broker Differences

| Aspect | Mobile (TidiStock) | Web (AlphaQuark) |
|--------|-------------------|-----------------|
| Broker selection UI | Full-screen BrokerSelectionPage | Modal AllBrokerList.js |
| OAuth flow | In-app WebView | New browser window/popup |
| Credential entry | In-app form | In-page form (connectBroker.js) |
| Publisher SDK | Guarded Zerodha Kite Publisher; other brokers retain API/native flow | Zerodha Kite, Fyers |
| EDIS/DDPI for sells | Live-check/in-app brokers authorize before placement; portal brokers submit SELLs first and recover on an all-zero-fill refusal | Same optimistic portal recovery in DdpiModal.js |
| Multi-broker view | Single broker at a time | Aggregated holdings across brokers |
| Token expiry handling | Re-prompt on BrokerAuthPage | TokenExpireBrokarModal |
| Broker change impact | New model_portfolio_user created | Same behavior |
| Holdings cross-ref | min(model, broker) | Same logic |
| DummyBroker | Editable quantities | Same concept |
| Recommendation trades | View-only | Full execution (cart + checkout) |
| Rebalance trades | Full execution (3-step flow) | Full execution (modal flow) |

---

## 19. Error Handling & Edge Cases

### Broker Connection Failures

| Error | Handling |
|-------|---------|
| OAuth token exchange fails | Show error, allow retry |
| Invalid credentials | Show validation error |
| Broker API down | Timeout + error message |
| Token expired mid-trade | Return 401, prompt reconnection |
| Broker login completed but the canonical record contradicts it (2026-09-17) | Fail CLOSED: "Connection could not be verified", sheet stays open, retry; never `pop(true)` (§4 persistence verification) |
| Canonical record unreadable during connect verification | Fail OPEN: proceed + log; rebalance-entry gate backstops |
| Canonical record unreadable at rebalance broker discovery (`_checkBrokerConnection` / `_prefetchBroker`) | Snackbar "Unable to verify broker connection. Please retry. Your broker selection was not changed." — the all-broker picker is NOT opened; `AqApiService.readUserDetails` (`UserDetailsRead.failed`) keeps "could not read" apart from "read and empty" |
| Funds probe says token expired right after a same-broker reconnect | Re-read canonical credentials once; retry probe if the token rotated (§15) |
| Broker cash is below the full plan (contract `NEEDS_TOP_UP` / `fundingConsent.required`) | **Not a dead end.** Existing legs render. Positive cash offers **Continue with available funds**; zero cash offers **Review stocks and attempt buy**. Either requests a fresh calculation, preserves the target, and requires a separate Accept (MP doc §2.1) |
| Calculate returns "Stocks not bought due to low allowed balance: …" with `status: 0` | Informational — the remaining legs render and stay executable. `status` is the discriminator, never the message text |
| Same message with `status: 1` | Legs (if any) render read-only; execution stays closed. No legs → dead-end card with the amount still needed |
| Portfolio market value below the locked subscription ("less than required minimum") | Informational only — share counts still match the model; never blocks |

### Trade Execution Failures

| Scenario | Behavior |
|----------|----------|
| All orders succeed | Status → "executed" |
| Some orders succeed | Status → "partial", user can retry remaining |
| All orders fail | Status stays "toExecute" (NOT "partial") |
| Network timeout | Status → "pending", backend polls for resolution |
| Insufficient funds | Order rejected, error shown |
| Market closed | Order rejected with market-hours error |

## Release A Publisher safety update (2026-09-14)

- Zerodha model-portfolio orders always use the pinned AlphaQuark SDK.
- The SDK first records a prepare-only exact-tag intent. Preparation cannot
  consume the plan or authorize Kite.
- Every immutable SELL/BUY batch has its own customer confirmation and atomic
  server dispatch reservation. Missing/ambiguous acknowledgements stop before
  Kite and cannot fall through to legacy placement.
- SELL tags must be broker-confirmed fully filled before funding is refreshed
  and a BUY batch can be offered.
- Final status and Repair eligibility come from backend reconciliation and the
  canonical deployment projection, not local success callbacks.

### Edge Cases

- **Broker has fewer shares than model**: `finalQty = min(modelQty, brokerQty)` — capped at what user actually owns
- **Stock delisted or suspended**: Skipped in rebalance calculation
- **Corporate action (split/merger)**: Handled by backend, updates model allocations
- **Multiple rebalance attempts**: Only one pending at a time per broker per model
- **"Less than required minimum"**: Treated as error, NOT "already aligned"

---

## 20. API Endpoint Reference

### Broker Connection

| Endpoint | Method | Service | Purpose |
|----------|--------|---------|---------|
| `/api/user/connect-broker` | PUT | AQ Backend | Store broker credentials |
| `/{broker}/login-url` | POST | ccxt-india | Get OAuth login URL |
| `/{broker}/gen-access-token` | POST | ccxt-india | Exchange auth code for token |

### Trading

| Endpoint | Method | Service | Purpose |
|----------|--------|---------|---------|
| `/order/place` | POST | ccxt-india | Place order (unified) |
| `/order/cancel` | POST | ccxt-india | Cancel order |
| `/order/status` | POST | ccxt-india | Check order status |
| `/gtt/place` | POST | ccxt-india | Place GTT order |
| `/gtt/cancel` | POST | ccxt-india | Cancel GTT |

### Portfolio

| Endpoint | Method | Service | Purpose |
|----------|--------|---------|---------|
| `/misc/get-holdings` | POST | ccxt-india | Fetch broker holdings |
| `/misc/get-positions` | POST | ccxt-india | Fetch broker positions |
| `/misc/get-funds` | POST | ccxt-india | Fetch account margins |

### Model Portfolio Rebalance

| Endpoint | Method | Service | Purpose |
|----------|--------|---------|---------|
| `/rebalance/calculate` | POST | ccxt-india | Calculate buy/sell orders |
| `/rebalance/process-trade` | POST | ccxt-india | Execute rebalance trades |
| `/rebalance/get-repair` | POST | ccxt-india | Broker-verify frozen residual legs. Explicit customer refresh: 45-second client budget; automatic card polling: 10-second budget. |
| `/rebalance/user-portfolio/latest/{email}/{model}` | GET | ccxt-india | User portfolio state |
| `/rebalance/change_broker_model_pf` | POST | ccxt-india | Change broker for model PF |
| `/rebalance/insert-user-doc` | POST | ccxt-india | Create/update subscription |
| `/rebalance/update/subscriber-execution` | PUT | ccxt-india | Update execution status |
| `/rebalance/reduce-to-funded` | POST | ccxt-india | Legacy backend capability. Tidi does not call it from the funding-shortfall flow because transient broker cash must not overwrite saved investment intent. |

---

## 21. File Reference

### Mobile (tidistockmobileapp)

| File | Purpose |
|------|---------|
| `lib/components/home/portfolio/BrokerSelectionPage.dart` | Broker selection grid |
| `lib/components/home/portfolio/BrokerAuthPage.dart` | Broker OAuth/credential auth (legacy lane; verifies persistence before success) |
| `lib/components/home/portfolio/BrokerCredentialPage.dart` | Legacy credential-broker page (verifies persistence before success) |
| `lib/components/home/portfolio/Phase3SdkConnectScreen.dart` | SDK lane connect screen (`_verifyPersisted` → `AqSdkClient.verifyPersistedBrokerConnection`; `_reasonFrom` → the broker's own rejection reason, see §"A broker rejection must name the cause") |
| `lib/utils/broker_persistence_check.dart` | Legacy-lane persistence policy on the `getUser` doc (`verifyLegacyPersistedBrokerConnection`, `legacyUserNamesBroker`) |
| `lib/service/AqApiService.dart` | All AQ/ccxt API calls; `readUserDetails` → `UserDetailsRead` (failed vs empty); calculate funding-continuation flags |
| `lib/components/home/portfolio/RebalanceReviewPage.dart` | Step 3 review/execute; funding-consent panel + low-funds disclosure (MP doc §2.1) |
| `lib/service/RebalanceStatusService.dart` | Per-broker status lookup |
| `lib/service/OrderExecutionService.dart` | Trade execution (real + DummyBroker) |
| `lib/components/home/portfolio/RebalanceReviewPage.dart` | Step 3: order review + execution |
| `lib/components/home/portfolio/CurrentHoldingsPreviewPage.dart` | Step 2: holdings with broker cross-ref |

### Web (prod-alphaquark-github)

| File | Purpose |
|------|---------|
| `src/Home/BrokerConnection/AllBrokerList.js` | Broker selection UI |
| `src/Home/LivePortfolioSection/connectBroker.js` | Credential entry form |
| `src/utils/brokerAuth.js` | OAuth state/nonce generation |
| `src/Home/ModelPortfolioSection/UpdateRebalanceModal.js` | Rebalance execution modal |
| `src/Home/ModelPortfolioSection/MPStatusModal.js` | Order status tracking |
| `src/Home/StockRecommendation/DdpiModal.js` | EDIS/DDPI for sells |
| `src/components/BrokerPublisherButton.js` | Publisher SDK popup |

### Backend (aq_backend_github)

| File | Purpose |
|------|---------|
| `Routes/userRoutes.js` | User + broker connection endpoints |
| `Routes/Broker/ProcessTrades.js` | Multi-broker trade processing |
| `Routes/Broker/zerodha.js` | Zerodha-specific routes |
| `Routes/multiBrokerRoutes.js` | Multi-broker management |
| `Models/userModel.js` | User schema with broker fields |

### ccxt-india

| File | Purpose |
|------|---------|
| `apps/app_order.py` | Unified order API |
| `apps/app_gtt.py` | GTT order API |
| `apps/app_model_portfolio.py` | Rebalance endpoints |
| `brokers/zerodha/zerodha.py` | Zerodha implementation |
| `brokers/angelone/angelone.py` | Angel One implementation |
| `algo_execution/services/order_manager.py` | Order execution engine |
| `rebalancing/rebalancing.py` | Rebalance calculation |
| `rebalancing/utils/db_manager.py` | DB operations for rebalance |
| `portfolio/portfolio_all_brokers.py` | Holdings aggregation |
The Trade Details and Order Status screens read broker-order state from the
latest `advice_executed.order_results` ledger returned by
`user-portfolio/latest`. They fall back to `user_net_pf_model` only for legacy
responses. This distinction is required because an accepted OPEN order must be
visible to the customer but must not enter confirmed holdings before a fill.

The blocking `REVIEW_OTHER_PORTFOLIO` contract is an actionable navigation
state even though it deliberately contains no executable trade legs. The
review CTA must therefore remain enabled and unwind the canonical holdings →
review flow back to the portfolio surface.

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
