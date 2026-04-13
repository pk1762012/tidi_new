# Model Portfolio — Mobile App Architecture

> **Last updated**: 2026-04-13
> **Covers**: Flutter mobile app (`tidistockmobileapp`), backend integration with `ccxt-india` and `aq_backend_github`
> **Consistent with**: `prod-alphaquark-github/docs/MODEL_PORTFOLIO_ARCHITECTURE.md`

---

## Change Log

| Date | Change | Files |
|------|--------|-------|
| 2026-04-13 | **Modify Investment now unblocks the next rebalance** — `InvestmentModal._confirmModifyAllocation` used to only call `insertUserDoc` (appending the new amount to `subscription_amount_raw`) and explicitly skipped resetting `subscriberExecution.status`, matching web `ModifyInvestmentModal.js` on the assumption that the subsequent `/rebalance/calculate` call would reset the status server-side. That assumption holds on web (web's rebalance card unconditionally re-calculates on open) but not on mobile — `RebalanceReviewPage._initRebalance` fetches status BEFORE calling calculate and bails out early when `_alreadyExecuted == true`, so calculate never runs and modify-investment silently became a no-op (Bugs-Prod #15). Fix: explicitly call `resetExecutionToExecute` right after `insertUserDoc` (per-broker, matching our per-broker execution isolation). Also invalidate `aq/subscription-raw` and `aq/rebalance-status` caches so downstream screens read the fresh values | `InvestmentModal.dart:682-740` |
| 2026-03-27 | Per-broker execution isolation — each broker has independent status in subscriberExecutions | `RebalanceStatusService.dart`, `RebalanceReviewPage.dart` |
| 2026-03-27 | Broker resolution priority: user_broker → primary_broker → connected_brokers[] | `RebalanceStatusService.dart` |
| 2026-03-27 | user-portfolio/latest accepts optional ?broker= query param | `AqApiService.dart`, `CurrentHoldingsPreviewPage.dart`, ccxt-india `app_model_portfolio.py` |
| 2026-03-27 | Modify investment resets execution status to toExecute | `InvestmentModal.dart` |
| 2026-03-27 | DummyBroker passed as BrokerConnection to prevent re-prompting | `CurrentHoldingsPreviewPage.dart`, `RebalanceReviewPage.dart` |
| 2026-03-27 | All-orders-failed no longer marks as "partial" (stays toExecute) | ccxt-india `rebalancing.py`, `executor.py` |
| 2026-03-27 | insert_user_doc uses only_if_not_exists to prevent overwriting executed status | ccxt-india `db_manager.py` |
| 2026-03-27 | user_changed_broker no longer appends stale subscription amounts | ccxt-india `db_manager.py` |
| 2026-03-27 | "less than required minimum" treated as error, not aligned | `RebalanceReviewPage.dart` |
| 2026-03-27 | updateSubscriberExecution sends userEmail (camelCase) matching backend | `AqApiService.dart` |
| 2026-04-08 | Paywall enforcement — non-subscribers see `_paywallCard()` gating performance charts, metrics, rebalance history, strategy, methodology | `ModelPortfolioDetailPage.dart` |
| 2026-04-08 | Broker disconnect invalidates all aq/ prefixed caches, returns `_brokersChanged` flag via PopScope | `ManageBrokersPage.dart` |
| 2026-04-08 | Continue-without-broker checks response status codes, shows user-friendly errors | `BrokerSelectionPage.dart` |
| 2026-04-12 | Manual "Place Order" button replaces auto-execution in ExecutionStatusPage — new `'confirm'` state shows order preview cards with market hours check (9:15–15:30 IST) before executing; matches web master flow | `ExecutionStatusPage.dart` |
| 2026-04-12 | Max net worth validation in InvestmentModal — disables Confirm button when `_effectiveTotal > portfolio.maxNetWorth`, shows max alongside min in info row | `InvestmentModal.dart` |
| 2026-04-12 | Repair flow — ModelPortfolioDetailPage fetches repair trades via `getRepairTrades()`, shows orange "Repair N Failed Trades" button when non-empty, navigates to RebalanceReviewPage with `repairMode: true` which skips `/rebalance/calculate` and uses failed trades directly as `_RebalanceAction` list | `ModelPortfolioDetailPage.dart`, `RebalanceReviewPage.dart`, `AqApiService.getRepairTrades()` |
| 2026-04-13 | **Sell orders broken** — `_parseBrokerHoldings()` didn't handle real backend shape `{success: true, data: {broker, holdings: [...]}}`; parser's `??` chain short-circuited on `data['data']` (a Map) → runtime throw → empty holdings → every SELL filtered out with "No valid trades remaining". Fix: explicit nested parser handles `{data: {holdings: [...]}}`, `{data: [...]}`, `{holdings: [...]}` in order; sell filter only runs when holdings map is non-empty (trust server validation otherwise) | `RebalanceReviewPage.dart:1594-1619` |
| 2026-04-13 | Summary strip de-duped with Distribution metrics — top horizontal strip now shows only Invested / Current / P&L (user-level, live from `_totalInvested` vs `_totalCurrent`); CAGR + Sharpe removed because they duplicated the Distribution tab's gradient cards (CAGR/Sharpe/Volatility, sourced from `portfolio.performanceData` — historical backtest, not user P&L). "Returns" relabelled to "P&L" so it's clearly distinct from CAGR — the two legitimately diverge (e.g. recent investor at −1.3% while strategy's backtested CAGR is +28%) | `ModelPortfolioDetailPage.dart:1100-1121` |
| 2026-04-13 | Portfolio Performance chart tooltip shows date + dark background — `LineTouchTooltipData` now uses `getTooltipColor` → dark navy `#0D1B2A`, rounded 8px, subtle white border; tooltip text colors lightened (`#4FC3F7` portfolio, `orange.300` index) for contrast on dark bg; date (`d MMM yyyy`) appended as a second-line `TextSpan` on the first tooltip item, looked up from `_performancePoints[spot.x.round()]['date']`. Index line is resampled to match portfolio x-length so the same index works for both series | `ModelPortfolioDetailPage.dart:2408-2460` |

---

## 1. Overview

The Flutter mobile app mirrors the prod web app's model portfolio flow. Key components:

| Web (prod-alphaquark-github) | Mobile (tidistockmobileapp) |
|---|---|
| `RebalanceCard.js` | `ModelPortfolioDetailPage.dart` + `PortfolioSummaryCard.dart` |
| `MPStatusModal.js` | `CurrentHoldingsPreviewPage.dart` (Step 2) |
| `UpdateRebalanceModal.js` | `RebalanceReviewPage.dart` (Step 3) |
| `ModifyInvestmentModal.js` | `InvestmentModal.dart` |
| `DummyBrokerHoldingConfirmation.js` | `OrderExecutionService.executeDummyBrokerOrders()` |

---

## 2. Rebalance Flow (3 Steps)

```
User taps "Rebalance" on portfolio card
    │
    ├── Broker Check (PortfolioSummaryCard / ModelPortfolioDetailPage)
    │   │  Calls getUserDetails → checks user_broker / connect_broker_status
    │   │  If not connected → shows BrokerSelectionPage
    │   │  If DummyBroker → proceeds without credentials
    │   │
    ▼
Step 1: Rebalance Preference
    │  Shows preference sheet: Full rebalance (flag=0) vs 2% threshold (flag=1)
    │
    ▼
Step 2: Current Holdings (CurrentHoldingsPreviewPage)
    │  API: GET /rebalance/user-portfolio/latest/{email}/{model}?broker={broker}
    │  Cross-references with live broker holdings: finalQty = min(DB qty, broker qty)
    │  For DummyBroker: shows DB data as-is (no cross-reference)
    │  Passes BrokerConnection (including DummyBroker) to Step 3
    │
    ▼
Step 3: Final Rebalance (RebalanceReviewPage)
    │  Fetches FRESH execution status from API (not stale in-memory)
    │  API: POST /rebalance/calculate
    │  Shows buy/sell orders with prices
    │  DummyBroker → editable quantities, manual confirmation
    │  Real broker → auto-execute via process-trade
```

---

## 3. Per-Broker Execution Isolation

**Key principle**: Each broker has its own execution record in `subscriberExecutions[]`.

### 3.1 Data Structure

```
model_portfolio.model.rebalanceHistory[].subscriberExecutions = [
  { user_email: "user@x.com", user_broker: "DummyBroker", status: "executed" },
  { user_email: "user@x.com", user_broker: "Dhan",        status: "toExecute" }
]
```

### 3.2 Status Lookup (RebalanceStatusService)

```dart
// Priority for determining connected broker:
// 1. user_broker from getUserDetails (single source of truth, matches prod)
// 2. primary_broker (multi-broker support)
// 3. First "connected" entry in connected_brokers[]
// 4. Falls back to DummyBroker if null

// Execution lookup: match by (user_email, user_broker)
// If no entry for current broker → defaults to toExecute
// If rawExec is Map (not List) → checks broker match before using
```

### 3.3 Status → Card State Mapping

| subscriberExecution.status | RebalanceCardState | Card Label |
|---|---|---|
| `executed` | `.executed` | "Already Aligned" |
| `partial` | `.partiallyExecuted` | "Partially Executed — Retry" |
| `pending` | `.pendingVerification` | "Verifying Order Status..." |
| `failed` | `.failed` | "Action Required" |
| `toExecute` / empty | `.pending` | "Rebalance Pending — Review" |

---

## 4. Broker Change Flow

```
User connects new broker (e.g., Dhan)
    │
    ├── BrokerAuthPage._onConnectionSuccess()
    │   │  POST /rebalance/change_broker_model_pf { user_email, user_broker: "Dhan" }
    │   │  Backend creates NEW model_portfolio_user record for Dhan (empty holdings)
    │   │  Old broker records preserved (DummyBroker data untouched)
    │   │  Subscription amount copied, user_net_pf_model starts empty
    │   │
    ▼
    ├── subscriberExecutions: new entry { user_broker: "Dhan", status: "toExecute" }
    │   (only_if_not_exists=True prevents overwriting existing entries)
    │
    ▼
    Market page refreshes → PortfolioSummaryCard shows status for connected broker
```

---

## 5. Modify Investment Flow

```
User taps "Modify Investment" on detail page
    │
    ▼
InvestmentModal (modify mode)
    │  Shows current investment, top-up vs full amount toggle
    │
    ▼
User enters new amount → taps "Confirm Allocation"
    │
    ├── POST /rebalance/insert-user-doc (saves new subscription amount)
    │
    ├── PUT /rebalance/update/subscriber-execution
    │   { userEmail, user_broker, modelName, executionStatus: "toExecute" }
    │   Resets status so user can re-rebalance with new amount
    │
    ▼
Card shows "Rebalance Pending" → user can rebalance with new amount
    │
    ▼
/rebalance/calculate uses LATEST subscription_amount_raw (by $arrayElemAt: -1)
    Backend computes buy/sell based on new target vs current holdings
```

---

## 6. Current Holdings (Step 2) — Data Flow

```
CurrentHoldingsPreviewPage._fetchHoldings()
    │
    ├── Primary: GET /rebalance/user-portfolio/latest/{email}/{model}?broker={broker}
    │   Returns: user_net_pf_model[latest].order_results
    │
    ├── Fallback: GET /api/subscription-raw-amount
    │
    ▼
_capHoldingsAtBrokerQty()
    │  For real brokers: fetchAllHoldings(broker) → build brokerMap
    │  finalQty = min(modelQty, brokerQty) for each stock
    │  Stocks not in broker → qty=0 → filtered out
    │  For DummyBroker: skip cross-reference, show DB data as-is
    │
    ▼
Display holdings with Invested/Current/P&L summary
```

---

## 7. API Key Reference (Mobile ↔ Backend)

| Mobile field name | Backend expected name | Endpoint |
|---|---|---|
| `userEmail` | `userEmail` | PUT /rebalance/update/subscriber-execution |
| `user_email` | `user_email` | POST /rebalance/process-trade |
| `user_broker` | `user_broker` | Both endpoints |
| `modelName` | `modelName` | Both endpoints |
| `executionStatus` | `executionStatus` | PUT /rebalance/update/subscriber-execution |

---

## 8. Backend Fixes (ccxt-india)

### 8.1 user-portfolio/latest accepts ?broker= param
- File: `apps/app_model_portfolio.py`
- `request.args.get('broker') or user_doc.get("user_broker")`
- Frontend passes resolved broker so data is fetched for correct broker record

### 8.2 All-failed execution stays toExecute
- Files: `rebalancing/rebalancing.py`, `rebalancing/safe_execution/executor.py`
- When 0 trades succeed, subscriber execution status is NOT updated to "partial"
- Only "partial" when some succeed and some fail

### 8.3 insert_user_doc preserves existing execution status
- File: `rebalancing/utils/db_manager.py`
- Passes `user_broker` and `only_if_not_exists=True` to prevent overwriting "executed" back to "toExecute"

### 8.4 user_changed_broker no longer appends stale subscription amounts
- File: `rebalancing/utils/db_manager.py`
- Only passes subscription_amount_raw for NEW records (no existing target broker doc)
- Uses `get_latest_amount_oneliner()` for correct amount by dateTime

---

## 9. File Reference

| File | Purpose |
|------|---------|
| `lib/service/RebalanceStatusService.dart` | Per-broker execution status lookup, card state mapping |
| `lib/service/AqApiService.dart` | All API calls (rebalanceCalculate, updateSubscriberExecution, etc.) |
| `lib/components/home/portfolio/ModelPortfolioDetailPage.dart` | Portfolio detail + rebalance entry point + paywall enforcement |
| `lib/components/home/portfolio/ManageBrokersPage.dart` | Broker management, disconnect with aq/ cache invalidation |
| `lib/components/home/portfolio/CurrentHoldingsPreviewPage.dart` | Step 2: current holdings with broker cross-reference |
| `lib/components/home/portfolio/RebalanceReviewPage.dart` | Step 3: buy/sell review and execution |
| `lib/components/home/portfolio/InvestmentModal.dart` | New subscription + modify investment |
| `lib/components/home/portfolio/BrokerSelectionPage.dart` | Broker connection palette |
| `lib/components/home/portfolio/BrokerAuthPage.dart` | Broker OAuth/credential auth |
| `lib/service/OrderExecutionService.dart` | Order execution (real broker + DummyBroker) |
| `lib/widgets/PortfolioSummaryCard.dart` | Market page portfolio cards with status |
| `lib/models/model_portfolio.dart` | Portfolio data model |
| `lib/models/rebalance_entry.dart` | RebalanceHistoryEntry + SubscriberExecution models |
