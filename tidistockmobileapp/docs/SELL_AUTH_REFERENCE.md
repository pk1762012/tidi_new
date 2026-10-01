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

### Dhan quantity confirmation

Dhan's CDSL form callback is not authorization evidence by itself. After the
form returns, Tidi polls `/dhan/edis-status` across the short propagation
window and requires every requested SELL symbol to have `edis=true` and
`aprvdQty >= requested quantity`. Only then does it persist today's
`is_authorized_for_sell` flag and allow dispatch. A missing, false, short or
unreadable row leaves the flow blocked and confirms that no order was sent.

If Dhan nevertheless rejects placement with `DH-906 Validate Qty from CDSL`,
ccxt classifies the SELL as `SELL_AUTH_REVOKED`. Tidi immediately reopens the
same in-app Dhan TPIN/eDIS flow with the exact unfilled quantities. The frozen
plan is consumed; completion returns through a fresh protected review rather
than replaying it.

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
7. The page stays open while it saves ("Saving authorization...", Skip
   disabled). The fresh review (`afterSellAuthorization: true`) shows
   "Recalculating your orders…" and then a note that nothing new has been
   placed until the customer taps Execute.

Across every broker, ccxt submits the complete SELL phase before the BUY phase.
If zero SELLs succeed, every BUY is withheld as
`DEPENDENT_LEG_NOT_ATTEMPTED`; if at least one SELL succeeds, the approved BUY
phase may proceed. The Dhan recovery change does not alter that orchestration.

## Instruction source (2026-10-01, `3.0.43+146`)

`DdpiAuthPage` fetches `GET /api/sell-auth/guides/:broker`
(`AqApiService.getSellAuthGuide`), the single instruction source shared with
web and AlphaPro (aq_backend_github `utilities/sellAuthGuides.js`).

The manual-authorization screen uses the guide's:
- title ("Approve today's sell with your CDSL TPIN");
- summary;
- ordered steps;
- broker link.

The built-in `_manualAuthorizationSteps` / `_brokerPortalUrl` are the offline
fallback only. Pinned by `test/sell_auth_guide_test.dart`.

## DDPI question after connecting (2026-10-01, `3.0.44+147`)

`BrokerSelectionPage` calls `maybeAskDdpiDeclaration`
(`lib/widgets/ddpi_declaration_sheet.dart`) right after a successful connect,
before returning the connection. It asks "Do you have DDPI?" (Yes / No / Not
sure / Ask me later) unless the broker is Zerodha or DummyBroker or the
account already has `connected_brokers[].ddpi_self_declared`.

The answer is saved via `AqApiService.saveDdpiDeclaration`
(`PUT /api/sell-auth/ddpi-declaration`). It is a display hint only: never
blocking, never an authorization flag. Pinned by
`test/ddpi_declaration_test.dart`.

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
