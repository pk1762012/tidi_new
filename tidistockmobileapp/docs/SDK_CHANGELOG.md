# Mobile SDK Consumer Changelog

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
