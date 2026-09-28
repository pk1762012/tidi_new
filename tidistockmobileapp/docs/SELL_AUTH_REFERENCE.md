# Sell-Authorization Reference — Tidi Mobile

The canonical cross-repository contract is
`Alphab2bapp/docs/SELL_AUTH_ARCHITECTURE.md`. This file records Tidi's concrete
ownership and must be updated with it.

## Broker classes

| Class | Brokers | Tidi behavior |
|---|---|---|
| Reliable live check + in-app authorization | Zerodha, Angel One, Dhan | Verify immediately before dispatch. If missing, open `DdpiAuthPage` and complete the broker/CDSL flow in-app. |
| In-app authorization, no reliable live check | Fyers | Trust today's valid authorization flag; otherwise open the Fyers TPIN/holdings WebView before dispatch. |
| External portal authorization | Upstox, ICICI Direct, Kotak, HDFC Securities, IIFL Securities, Motilal Oswal, Groww, Axis Securities, AliceBlue | Do not pre-block from a stale/false local flag. Dispatch SELLs first. An explicit sell-auth classification or guarded all-SELL-zero-fill generic failure opens manual recovery immediately. |

## Portal recovery contract

1. ccxt dispatches every SELL before any dependent BUY.
2. If every expected SELL has zero fill and no stronger classification exists,
   ccxt stamps `SELL_AUTH_REQUIRED`. Token expiry, low funds, rate limiting,
   restricted scrip and ambiguous broker outcome take precedence.
3. BUYs not sent because the SELL phase failed are returned as
   `NOT_ATTEMPTED` / `DEPENDENT_LEG_NOT_ATTEMPTED` and remain visible on the
   execution screen.
4. `ExecutionStatusPage` opens `DdpiAuthPage(postFailure: true)` with only the
   unfilled SELL quantities.
5. The page shows broker-specific instructions, an external broker link, a
   DDPI standing-authorization recommendation and an explicit completion
   checkbox.
6. Confirmation persists today's flag through `PUT /api/update-edis-status`
   and opens a fresh protected rebalance review. It never directly retries the
   consumed frozen plan.

## Code ownership

- Pre-dispatch broker class: `RebalanceReviewPage.dart`
- Post-failure trigger and result display: `ExecutionStatusPage.dart`
- Broker-specific authorization UI: `DdpiAuthPage.dart`
- Compatibility heuristic and row semantics: `order_result.dart`
- SDK status transport: `alphaquark-mobile-sdk/packages/flutter`
- Canonical basket classification: `ccxt-india/trading_logic/buy_sell_all_brokers.py`

## Documentation contract

Any Tidi sell-auth change must update this file, the canonical AlphaB2B sell-
auth architecture, `BROKER_TRADING_ARCHITECTURE.md`, and
`MODEL_PORTFOLIO_MOBILE_ARCHITECTURE.md`. SDK status changes must also update
`docs/SDK_CHANGELOG.md` and the SDK's own references.
