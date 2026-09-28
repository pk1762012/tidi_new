# Mobile SDK Consumer Changelog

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
