# Model Portfolio — Mobile App Architecture

## 2026-10-05 — visible no-action review (`3.0.46+149`)

When Calculate positively returns schema-v1 `customerAction.code=NONE` with
no executable legs, review remains visible and explains the server's result.
The app does not invoke empty `process-trade`, manufacture a DummyBroker
subscriber execution, or pop Current Holdings automatically. Unexpected empty
responses still show a retryable failure; funding decisions retain their own
review flow. This closes the silent loading → Home exit reported with Fyers;
the tester's underlying server reason still needs a fresh connected retest.

| Date | Change | Files |
|---|---|---|
| 2026-10-05 | Preserve no-action review and server explanation without client-owned completion writes. | RebalanceReviewPage.dart; 3.0.46+149 |

## 2026-10-01 — sell-authorization feedback and sheet errors (`3.0.42+145`)

After a post-failure sell authorization, the fresh review
(`RebalanceReviewPage(afterSellAuthorization: true)`) says "Recalculating your
orders…" while loading and then shows `Key('sell-auth-retry-note')`: nothing
new has been placed until the customer taps Execute. `DdpiAuthPage` shows
"Saving authorization..." on both paths and disables Skip while saving. Errors
raised while a bottom sheet stays open (broker selection, broker-record
migration, plan purchase) use `showSheetNotice` so they render above the sheet
instead of behind it. No order, plan or authorization semantics changed.
Details: `BROKER_TRADING_ARCHITECTURE.md` § 2026-10-01.

## 2026-09-30 — Dhan authorization is broker-confirmed (`3.0.39+142`)

Dhan rejected all three SELLs for `prikc1333@gmail.com` with
`DH-906 Validate Qty from CDSL`; the three BUYs were correctly returned as
`DEPENDENT_LEG_NOT_ATTEMPTED` and never reached Dhan. The missing backend
classification left Tidi on a generic result screen, while the in-app CDSL
completion path could proceed from a return URL before Dhan's per-holding
approval had propagated.

ccxt now classifies that exact rejection as `SELL_AUTH_REVOKED`, which opens
the existing Dhan TPIN/eDIS page. Tidi then polls the live Dhan inquiry and
requires every requested SELL to have `edis=true` and sufficient approved
quantity before it persists authorization or submits a fresh protected plan.
The order pipeline is unchanged: the full SELL phase runs first; zero
successful SELLs withhold all BUYs, while any successful SELL permits the
approved BUY phase.

## 2026-09-30 — complete sell-authorization recovery (`3.0.38+141`)

After a portal broker rejects every SELL for missing authorization, the frozen
Repair review retains both the exact failed SELL remainders and the BUY legs
that were never submitted. Backend execution remains SELL-first. If no repaired
SELL call succeeds, every BUY remains withheld. Once at least one repaired SELL
call succeeds, the backend submits the frozen approved BUY phase and lets the
broker's live funds/RMS decision decide each BUY; any failed SELL remainder is
left for a later Repair. It does not wait for every repaired SELL to succeed,
and it does not re-fit or re-price the accepted quantities. This avoids the
ICICI failure mode where a partly successful SELL repair ended without the
customer-approved BUY phase.

Recovery navigation also carries earlier confirmed rows as display-only
evidence. The final Trade Details screen merges those rows with the current
Repair result by symbol and side, so an earlier completed BUY remains visible
beside later repaired SELLs without ever being resubmitted.

## 2026-09-30 — explicit broker recovery and truthful retry routing (`3.0.37+140`)

Manual recovery is now an active verification action, not another passive
status read. **Check & Retry Orders**, **Refresh order status**, and the
post-Publisher status CTA call `POST /rebalance/get-repair` with
`refreshAccount: true` and the 45-second manual budget. The backend verifies
the broker before it returns either an immutable Repair plan or permission to
request a fresh calculation. The app never replays the consumed basket.

The Publisher result no longer says simply “do not place the basket again.” It
explains that buys are paused and that **Check & Retry Orders** verifies Kite
before preparing a fresh Repair basket when no sell exists. The old **View
Portfolio / Repair** button, which only opened holdings, is removed.

Portal-authorized brokers still submit SELLs first. The generic all-zero-fill
fallback now excludes Upstox static-IP failures (`UDAPI1154` and equivalent
allowlist wording), because TPIN cannot fix an egress mismatch. Those failures
remain broker errors and show the broker's static-IP explanation.

## 2026-09-29 — Repair funding and accepted-order truth (`3.0.36+139`)

A `FUNDING_PENDING` leg records why an earlier plan omitted that quantity; it
is not permanent evidence that the broker is still short of cash. Repair now
reads current broker funds when the review opens. If available cash covers the
fixed gap, the amber Add-funds panel and row chip become green **Funds verified
— ready to execute** state; execution still performs its normal fresh safety
checks.

After placement, Flutter SDK rows preserve the broker's raw order status,
order id, exchange, order type and limit price. Tidi uses those fields ahead of
the original request defaults. A single accepted Upstox working order reads
**Order accepted by Upstox — OPEN**, followed by the exact fill count and
price; the row displays `LIMIT | BSE · ₹15.62`. “Awaiting confirmation” remains
only for a submission without a broker order id.

## 2026-09-29 — manual Repair waits for authoritative ICICI verification (`3.0.35+138`)

The explicit **Check & Resume Remaining Orders** action allows 45 seconds for
`POST /rebalance/get-repair`. The backend can spend up to 30 seconds refreshing
the account barrier and another 12 seconds verifying the broker order book; the
old shared 10-second client timeout could therefore report failure immediately
before a successful `200 verified_live` response arrived. Background card
polling keeps the 10-second default so slow automatic reads cannot accumulate.

## 2026-09-29 — zero-fill Repair is not a partial execution (`3.0.34+137`)

The canonical Repair response is both an action decision and a source of fill
evidence. Tidi now reads each returned leg's explicit `filledQty` (or the
additive backend `hasConfirmedFills` field). When every leg is explicitly
zero-filled, the portfolio cards, detail banner, review warning, CTA and latest
history row say **Orders Not Placed — Retry** / **not placed**. A positive fill
continues to say **Partially Executed**. Missing fill evidence stays unknown
and keeps the conservative partial wording; the app never infers zero fills
from an absent field. In both cases the frozen broker-verified Repair workflow
remains the only retry route.

## 2026-09-28 — Dhan reservation-conflict recovery

The review page consumes `rebalanceContract` on non-2xx Calculate responses as
well as 2xx responses. `REVIEW_OTHER_PORTFOLIO` is blocking but actionable:
the bottom button returns to the portfolio surface so the named owner can be
reviewed. It never becomes generic Retry Calculation; retry remains for
transient, non-blocking failures. SDK hydration also recognizes broker fill
synonyms, while `OrderResult` quantity evidence keeps ICICI zero-fill rows
pending.

> **Last updated**: 2026-09-30
> **Covers**: Flutter mobile app (`tidistockmobileapp`), backend integration with `ccxt-india` and `aq_backend_github`
> **Consistent with**: `prod-alphaquark-github/docs/MODEL_PORTFOLIO_ARCHITECTURE.md`

---

## Change Log

| Date | Change | Files |
|------|--------|-------|
| 2026-10-01 | **Repair continuation wording corrected.** The frozen BUY phase is withheld only when zero repaired SELL calls succeed; at least one successful repaired SELL call permits the approved BUY phase to reach broker RMS, while failed SELL remainders stay Repairable. No client-side re-fit or replay was added. | Architecture contract only |
| 2026-10-01 | **DDPI question after connecting (`3.0.44+147`).** `BrokerSelectionPage` asks once (Yes/No/Not sure) after a successful connect; saved to `connected_brokers[].ddpi_self_declared`; Zerodha/DummyBroker skipped; display hint only. | `BrokerSelectionPage.dart`, `widgets/ddpi_declaration_sheet.dart`, `AqApiService.dart`, `test/ddpi_declaration_test.dart`, `pubspec.yaml` |
| 2026-10-01 | **Shared sell-auth guide (`3.0.43+146`).** `DdpiAuthPage` manual screen renders the server guide (`/api/sell-auth/guides/:broker`): title, summary, steps, broker link; built-in copy is the fallback. | `DdpiAuthPage.dart`, `AqApiService.dart`, `test/sell_auth_guide_test.dart`, `pubspec.yaml` |
| 2026-10-01 | **Visible feedback (`3.0.42+145`).** Post-authorization review explains that nothing was placed; saving state on `DdpiAuthPage`; sheet-open errors render above the sheet via `showSheetNotice`. | `RebalanceReviewPage.dart`, `ExecutionStatusPage.dart`, `DdpiAuthPage.dart`, `BrokerSelectionPage.dart`, `ReviewBrokerRecordsSheet.dart`, `InvestInPlanSheet.dart`, `widgets/sheet_notice.dart`, `test/sheet_notice_test.dart`, `pubspec.yaml` |
| 2026-09-30 | **Dhan broker-confirmed retry (`3.0.39+142`).** Dhan `DH-906` is routed to sell authorization; the CDSL callback is followed by bounded, exact-quantity live verification before persistence or dispatch. Existing SELL-first and zero-success BUY withholding remain unchanged. | `DdpiAuthPage.dart`, `RebalanceReviewPage.dart`, `dhan_edis_authorization.dart`, focused tests, `pubspec.yaml`, ccxt rejection classifier |
| 2026-09-30 | **Complete sell-authorization recovery (`3.0.38+141`).** Repair reviews retain guarded BUYs with failed SELL remainders; execution remains SELL-first; final Trade Details merges earlier confirmed legs with the current recovery batch. | `RebalanceReviewPage.dart`, `ExecutionStatusPage.dart`, `order_result.dart`, focused tests, `pubspec.yaml`, ccxt frozen Repair contract |
| 2026-09-30 | **Explicit broker recovery and static-IP truth (`3.0.37+140`).** Manual Repair sends `refreshAccount: true`; Calculate recovery renders the backend's **Refresh order status** action; the execution CTA opens broker-verified Repair directly; sell-pending copy describes the safe retry path; Upstox `UDAPI1154` stays a static-IP error instead of becoming TPIN recovery. | `AqApiService.dart`, `repair_resume_plan.dart`, `ExecutionStatusPage.dart`, `RebalanceReviewPage.dart`, `order_result.dart`, focused tests, `pubspec.yaml` |
| 2026-09-29 | **Repair funding and accepted-order truth (`3.0.36+139`).** Live broker cash can clear the historical funding warning before execution. SDK/Tidi preserve and render the broker order id, raw OPEN state, LIMIT/BSE conversion, price and exact 0-of-7 fill state rather than the requested MARKET/NSE defaults. | `RebalanceReviewPage.dart`, `ExecutionStatusPage.dart`, `order_result.dart`, aq_mobile_sdk Flutter client, focused tests, `pubspec.yaml` |
| 2026-09-29 | **Manual Repair timeout aligned with the server (`3.0.35+138`).** Customer-triggered Check & Resume waits 45 seconds for the backend's bounded account + broker verification; background status polling stays at 10 seconds. This fixes ICICI returning `verified_live` shortly after the client had already shown “Could not verify”. | `AqApiService.dart`, `repair_resume_plan.dart`, `repair_resume_plan_test.dart`, `pubspec.yaml` |
| 2026-09-29 | **Zero-fill Repair display truth (`3.0.34+137`).** Repair actionability no longer implies a broker fill. Explicit zero-fill legs render as **Orders Not Placed — Retry** and `not placed` throughout the active portfolio/review surfaces; positive/unknown fill evidence preserves the conservative partial state. | `RebalanceStatusService.dart`, `RebalanceReviewPage.dart`, portfolio card/list/detail surfaces, `rebalance_status_fill_truth_test.dart`, `pubspec.yaml` |
| 2026-09-28 | **Funding-attempt state transition fixed (`3.0.33+136`).** The initial zero-funds response intentionally has no legs and must not set `_calculationFailed`. A successful `attempt_broker` recalculation clears stale failure/error state, displays the returned frozen rows, and restores the separate Accept action. Production evidence: the server minted a real ₹831.57 plan while the stale client flag hid it behind **Retry Calculation**. | `RebalanceReviewPage.dart`, `rebalance_funding_visibility_test.dart` |
| 2026-09-28 | **Funding continuation parity (`3.0.32+135`).** Tidi no longer converts the saved investment target to today's funded cash. Positive cash uses `continueWithAvailableFunds`; zero cash uses `attemptWithInsufficientFunds`. Each choice recalculates only, preserves the target, requires a non-blocking `EXECUTE` contract with real legs, and returns to review for a separate Accept. | `RebalanceReviewPage.dart`, `rebalance_funding_review.dart`, `AqApiService.dart`, funding contract tests |
| 2026-09-28 | **Portal eDIS recovery parity (`3.0.32+135`).** The named portal brokers no longer stop before placement. SELLs run first; an all-zero-fill generic refusal becomes `SELL_AUTH_REQUIRED`, dependent BUYs remain visible as `NOT_ATTEMPTED`, and Tidi opens broker-specific instructions plus a DDPI banner immediately. After the user confirms authorization, Tidi opens a fresh protected review instead of replaying the consumed plan. | `RebalanceReviewPage.dart`, `ExecutionStatusPage.dart`, `DdpiAuthPage.dart`, `order_result.dart`, aq_mobile_sdk result normalization, ccxt sell-first dispatch |
| 2026-09-28 | **Dhan reservation recovery and broker-status parity (`3.0.31+134`).** A protected-cash conflict names the other model and returns to the portfolio surface; it cannot loop through Retry Calculation. Broker status hydration recognizes COMPLETE/EXECUTED/TRADED while retaining quantity evidence for ICICI zero-fill rows. | `RebalanceReviewPage.dart`, `ExecutionStatusPage.dart`, `AqApiService.dart`, aq_mobile_sdk classifier |
| 2026-09-28 | **Tab 4 partial-fill/status closure (`3.0.30+133`).** Tidi preserves requested/filled/unfilled quantities, merges polls only by exact execution identity, derives the waiting symbol and completion from actual rows, aligns `-EQ`/`-BE` quote aliases for aggregate totals, and retries only a classified sell-auth remainder. | `publisher_order_result.dart`, `ExecutionStatusPage.dart`, `CurrentHoldingsPreviewPage.dart`, `market_symbol.dart`, aq_mobile_sdk status UI |
| 2026-09-22 | **Groww sell-auth preflight (`3.0.27+130`).** The Flutter SDK consults canonical broker authorization before model-portfolio placement. Server-authorized sells are no longer stopped by a redundant local gate; unresolved authorization remains fail-safe behind the visible gate. | aq_mobile_sdk `AqSdkClient`; Tidi release pin |
| 2026-09-21 | **Repair shows FUNDING_PENDING legs + "Add ₹X to complete this allocation" (Phase 2 parity with Alphab2bapp `604e4c8` / `eceb43c`).** A BUY quantity the last frozen plan could not fund even after settlement arrives from `/rebalance/get-repair` as an exact Repair leg (`isFundingPending`, `fundingRequired`, `frozenPrice`) instead of a "Review allocation" recompute. Repair rows now carry those fields, render an amber **Waiting for funds · ₹X** chip, and an amber panel above the basket sums the gap with an **Add ₹X to complete this allocation** button that records a `fund_pending` capital instruction (`AqApiService.recordFundPendingInstruction`: `/rebalance/investment-preview` → `fundPendingEntry` → `/rebalance/insert-user-doc`; a preview that is not `status:0` with a numeric base throws — never a guessed base). The backend deploys that cash buy-only into the recorded gaps; nothing else is recalculated. Repair itself still needs only the cash in the broker. See §2.2. | `RebalanceReviewPage.dart`, `fund_pending_gap.dart` (new), `AqApiService.dart`, `test/fund_pending_gap_test.dart` |
| 2026-09-18 | **The funding block was right; what it said was not (`015e232`).** Three presentation defects on a Dhan rebalance (₹2,80,000 intent / ₹630.49 funded / ₹81,877.75 model minimum / 3 legs fitted to ₹598.62). (1) "Buying Power Available" read **₹0** — the chain fell through to `verifiedModelCash` (*cash already verified as belonging to this model*, 0 on a first deployment) because `marginProjection` was null and `calculationCashAvailable` absent; `cashAllocatedToModel` / `activeBudget` now precede it, whole-account totals still excluded. The modal one tap later already said ₹630, so the screen contradicted itself. (2) **"Update total investment" is withheld when `reduceTo < minInvestmentValue`** — writing ₹630 against an ₹81,878 minimum permanently redefines the plan into 3 of 26 names, and it was the emphasised primary button; "Add funds" is promoted and the copy reframes on the gap to the minimum (₹81,247) not the gap to the intent (₹2,79,370). "Not now" unchanged. (3) `_lowAllowedBalanceCard` now stands down while a decision is pending; its numbers moved into the consent card. The block itself stays: a 99.8% shortfall must ask for consent. | `RebalanceReviewPage.dart`, `test/rebalance_funding_visibility_test.dart` |
| 2026-09-18 | **A funding shortfall explains the basket; it no longer erases it (`3.0.17+120`).** Step 3 used to discard the whole calculation whenever the contract said `blocking` — including `NEEDS_TOP_UP`, where the basket has already been fitted to the funded amount — so a low Zerodha balance rendered an orange card with no numbers, `0 BUY / 0 SELL` and "No rebalance actions available". Now: the funding case keeps its legs and gains the two-choice `fundingConsent` panel (**Update total investment to ₹R** → `POST /rebalance/reduce-to-funded`, or **Add funds instead** → retry), Execute routes to that decision, a low-allowed-balance NOTE on a *successful* calculation is informational rather than a block (`status` is the discriminator, not the message), a market-value shortfall never blocks at all, the warning card always carries numbers, and a non-blocking disclosure quotes model-admitted buying power. Alphab2bapp parity (`RebalanceReviewScreen`, `LowFundsRebalanceWarning`, `b0c36ff`). | `RebalanceReviewPage.dart`, `AqApiService.dart` (`reduceToFunded`), `test/rebalance_funding_visibility_test.dart` |
| 2026-09-17 | **Canonical broker gate after connection.** `change_broker_model_pf` and every other post-connect step now run only AFTER the connect lane has verified the saved record (SDK: `/sdk/v1/user/status`; legacy: `getUser`) — a contradicting record keeps the connect sheet open and never reaches this flow. Rebalance broker discovery (`_prefetchBroker`, `_checkBrokerConnection`) treats an unreadable canonical record as "retry, selection preserved" instead of opening the all-broker picker (`AqApiService.readUserDetails` → `UserDetailsRead.failed`). The Step-3 funds probe retries once with fresh canonical credentials when the same broker's token rotated before showing "Session Expired". Port of Alphab2bapp 1d5a943 / feafe73 / 6035f9f. Canonical detail: `BROKER_TRADING_ARCHITECTURE.md` §4 / §15 / §19. | `RebalanceReviewPage.dart`, `BrokerSelectionPage.dart`, `Phase3SdkConnectScreen.dart`, `BrokerAuthPage.dart`, `BrokerCredentialPage.dart`, `AqApiService.dart`, `utils/broker_persistence_check.dart`, `test/broker_connection_verification_test.dart` |
| 2026-09-14 | **Release B ownership-verification UX (`2.9.13+99`).** `get-repair` HTTP 409 `BOOK_VERIFICATION_REQUIRED` is an action gate, not an empty repair result. The list records each returned `model_name` and shows a Verify badge; detail clears repair legs and shows the server-owned explanation. Neither surface offers an execution action until the canonical server writer resolves the fingerprinted quarantine. | `ModelPortfolioListPage.dart`, `ModelPortfolioDetailPage.dart` |
| 2026-09-14 | **Release A safety parity (`2.9.12+98`)** — Zerodha always uses the guarded SDK lane; every SELL/BUY batch needs a fresh customer tap and exact server dispatch grant. Canonical calculate legs are never replaced by client calculation or filtered by cached holdings. Cards consume the canonical deployment/Repair decision, DummyBroker cannot mask a real account, legacy Zerodha handoffs fail closed into a fresh review, and the obsolete execution flag is no longer a CI requirement. | RebalanceReviewPage, ExecutionStatusPage, RebalanceStatusService, model portfolio cards, aq_mobile_sdk, iOS workflow |
| 2026-08-12 | **Guarded Flutter Zerodha Publisher execution** — current calculated legs and frozen identity flow into AqSdkClient.executeAdvice; the SDK records an exact-tag intent, runs sells first, confirms fills, refreshes buying power, presents the settlement-risk decision, submits buys, and finalizes server reconciliation. SDK results cannot use legacy direct Retry/Confirm buttons; remaining quantities go through Repair. Production remains flag-off pending TestFlight validation. | RebalanceReviewPage, ExecutionStatusPage, main, AqSdkService, aq_mobile_sdk |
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
| 2026-07-24 | **Rebalance Plan Freeze wired up (§10, NEW)** — the app previously ignored the additive `plan_id`/`plan_version` fields ccxt's `/rebalance/calculate` has been returning since the freeze pilot (tidi has `advisor_config.rebalance_freeze_plan=true` + `repair_freeze_plan=true`), so every Accept went through the legacy client-trades path. Added `AdvisorConfigService` (new: fetches `GET /api/admin/frontend-config` + `GET /api/app-advisor/get`, fail-open, cached via `CacheService`); `RebalanceReviewPage` now captures `plan_id`/`plan_version` off both the initial (DummyBroker-probe) and real-broker-retry calculate calls and threads them + the calculate-returned `uniqueId` into `ExecutionStatusPage`; `AqApiService.processTrade` forwards `plan_id`/`plan_version` ONLY when `AdvisorConfigService.rebalanceFreezePlan == true` AND a plan_id is present (flag off ⇒ byte-identical body); `OrderExecutionService.executeOrders` reuses the calculate-minted `uniqueId` instead of self-generating one WHENEVER a frozen plan is attached (required — ccxt's ownership guard 409s as `PLAN_MISMATCH` if the request's `unique_id` doesn't match the plan's stored one); a new `RecomputeRequiredException` is thrown on HTTP 409 + `recompute:true` and propagated up to `ExecutionStatusPage`, which shows a distinct "Review Needed" / "Review Again" state (pops back to the previous screen so a fresh `/rebalance/calculate` mints a new plan) instead of marking orders failed-terminal or letting `_retryFailed` blind-resubmit the dead plan_id. DummyBroker is unaffected (ccxt excludes it from minting server-side, so `plan_id` is always absent on that path). **Repair-path forwarding was investigated and intentionally NOT implemented** — see §9.4. | `lib/service/AdvisorConfigService.dart` (new), `lib/service/AqApiService.dart`, `lib/service/OrderExecutionService.dart`, `lib/service/CacheService.dart`, `lib/components/home/portfolio/RebalanceReviewPage.dart`, `lib/components/home/portfolio/ExecutionStatusPage.dart`, `lib/main.dart` |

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
    │  Shows buy/sell orders with prices — INCLUDING when funding is short
    │    (see §2.1: a fitted basket is always rendered; only a failed
    │     calculation or a non-funding blocking contract hides the legs)
    │  DummyBroker → editable quantities, manual confirmation
    │  Non-Zerodha → existing process-trade flow
    │  Zerodha → guarded Publisher using this frozen calculation
```

### 2.1 Funding shortfalls (updated 2026-09-28)

**Rule: a funding shortfall explains the basket, it does not erase it.** The
backend fits the plan to the money that is actually available, so the legs it
returns are real and placeable. Hiding them leaves the customer with a warning,
no numbers, and nothing to act on — which is what Step 3 did until this change.

Four distinct signals, four different behaviours:

| Signal (from `POST /rebalance/calculate`) | Behaviour |
|---|---|
| `rebalanceContract.customerAction.blocking` **and** `fundingConsent.required` (classification `NEEDS_TOP_UP`) | **Legs render.** The funding panel appears above them. Positive admitted cash offers `keep_intent`; zero cash offers `attempt_broker`. Execute routes to the same decision. |
| `rebalanceContract.customerAction.blocking` **without** `fundingConsent` (verification / attribution / broker / amount-missing) | Dead end, as before — legs are withheld and `_canonicalBlockingCard` explains why. |
| `message` contains *"low allowed balance"* with `status: 0` | Informational. Some names could not be funded; the rest of the basket renders and stays executable. `status` is the discriminator — matching on the message alone is what discarded fitted baskets. |
| `message` contains *"low allowed balance"* with `status: 1`, or *"less than required minimum"* (any status) | `status: 1` + no legs is a dead end; `status: 1` **with** legs shows them read-only (`_lowAllowedBalanceBlocking` keeps execution closed — display is not permission). A market-value shortfall is **never** a blocker: share counts still match the model. |

**The funding decision** (`fundingConsent` + `fundingContinuation`, mirrors
AlphaB2B). It is rendered **once** — `_lowAllowedBalanceCard` stands down while
the decision is visible, and its numbers appear inside this card instead.

```
Investment target: ₹<desiredAmount>. This calculation: ₹<fundedAmount>.
Add ₹<shortfall> to include everything, or choose the available continuation.
The investment target stays unchanged.

  Available today                              ₹<fundedAmount>
  Amount still needed                          ₹<shortfall>

  fundedAmount > 0:
    [ Continue with available funds ]           → POST /rebalance/calculate
                                                 continueWithAvailableFunds=true
  fundedAmount == 0:
    [ Review stocks and attempt buy ]            → POST /rebalance/calculate
                                                 attemptWithInsufficientFunds=true
  [ Add funds instead ]                          → target unchanged; retry after top-up
```

Both continuation buttons are **calculation-only**. Tidi sends `userFund: "0"`
and `forceRefresh: true`, accepts the replacement only when the server returns
a non-blocking `EXECUTE` action and at least one positive-quantity leg, and
then returns to review with terms unchecked. The user must inspect the fresh
frozen basket and tap Accept separately. No order is placed from the funding
choice. `attempt_broker` warns that the broker may reject buys above current
buying power.

The former **Update total investment to ₹R** action and its
`/rebalance/reduce-to-funded` call are deliberately absent from Tidi. In the
₹0 report that action wrote zero, cleared the usable subscription state and
turned the next screen into **Set your investment amount**. A transient broker
balance must never mutate long-lived investment intent.

**"Buying Power Available" must be the model-ADMITTED figure.**
`_applyFundingDisclosure` resolves `marginProjection.estBuyingPowerToday →
estBuyingPowerAfterSettlement → calculationCashAvailable →
cashAllocatedToModel → activeBudget → verifiedModelCash`. `verifiedModelCash`
is LAST and is a poor proxy: it means *cash already verified as belonging to
this model*, which is 0 on every first deployment — reaching it first rendered
"₹0" on a calculation that had admitted ₹630.49, contradicting the modal one
tap later. Whole-account broker cash totals are never used: that money can
belong to another portfolio.

**The non-blocking disclosure** (`_lowFundsNoteCard`, Alphab2bapp
`LowFundsRebalanceWarning` parity) appears when `additionalFundsRequired` /
`fundingGapToday` / `fundingAdjusted` indicate a fitted basket, and leads with
*"You can continue with the orders shown."* The buying power it quotes is the
**model-admitted** figure — `marginProjection.estBuyingPowerToday` →
`estBuyingPowerAfterSettlement` → `calculationCashAvailable` →
`verifiedModelCash` — never `liveAvailableCash`, which is whole-account broker
cash that may belong to another portfolio and makes a correctly-fitted basket
look broken (Alphab2bapp `b0c36ff`).

### 2.2 FUNDING_PENDING Repair legs (2026-09-21)

Phase 2 of the allocation rules (ccxt `fade4998`, canonical
`prod-alphaquark-github/docs/MODEL_PORTFOLIO_ARCHITECTURE.md` §5.2.0.6(e)–(f)).
A residual BUY that survives settlement is a genuine shortfall; the backend
carries it as an **exact** Repair leg rather than sending the customer back to
a whole-basket recalculation. Mobile contract:

- `resolveRepairResumePlan` → `normalizeRepairTrade` keeps the backend fields
  verbatim; `RebalanceReviewPage` (repair mode) maps them onto
  `_RebalanceAction.isFundingPending / fundingRequired / frozenPrice`.
- Row chip: **Waiting for funds · ₹fundingRequired** (amber). The leg stays in
  the basket; released builds already rank it optional in fit-to-cash, so an
  unaffordable funding leg is omitted, never rejected.
- Panel (`_fundingPendingCard`, above `_summary()` only when
  `widget.repairMode`): `summarizeFundingPendingLegs` sums `fundingRequired`
  (fallback `quantity × (live price ?? frozenPrice)`) across FUNDING_PENDING
  BUY legs → *"₹X across N buy legs is waiting for funds"* + **Add ₹X to
  complete this allocation**.
- The button records a `fund_pending` instruction
  (`AqApiService.recordFundPendingInstruction`): read
  `POST /rebalance/investment-preview` → `fundPendingEntry` builds the
  intent-v2 row (`changeMode: fund_pending`, `changeAmount: ⌈gap⌉`,
  `amount: base + ⌈gap⌉`, `reason: complete_allocation_gap`) →
  `POST /rebalance/insert-user-doc`. A preview that is not `status: 0` with a
  numeric `baseInvestmentAmount` throws with a readable message — the client
  never writes a guessed base. Success flips the panel to *"Recorded ✓ —
  transfer the funds, then refresh Repair."*
- `fund_pending` never routes to a full reallocation (`_allocation_amount_changed`
  ignores it); ordinary Top up / Full amount from Modify Investment are
  unchanged.

**Parity note (updated 2026-09-28):** the 2026-09-21 reduce-to-funded parity
was superseded after the ₹0 path cleared the usable subscription state. Tidi
now matches AlphaB2B's calculation-only continuation contract for both
positive and zero available cash; neither app changes the saved target from
the rebalance funding decision.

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
| `partial` + positive/unknown fill evidence | `.partiallyExecuted` | "Partially Executed — Retry" |
| Repair required + explicit zero-fill evidence | `.partiallyExecuted` (action routing retained) | "Orders Not Placed — Retry" |
| `pending` | `.pendingVerification` | "Verifying Order Status..." |
| `failed` | `.failed` | "Action Required" |
| `toExecute` / empty | `.pending` | "Rebalance Pending — Review" |

---

## 4. Broker Change Flow

```
User connects new broker (e.g., Dhan)
    │
    ├── Persistence verification FIRST (2026-09-17):
    │   │  SDK lane   → AqSdkClient.verifyPersistedBrokerConnection (/sdk/v1/user/status)
    │   │  legacy lane → verifyLegacyPersistedBrokerConnection (api/user/getUser)
    │   │  contradicted → sheet stays open, NOTHING below runs
    │   │  unreadable   → fail open, continue
    │   │
    ├── BrokerAuthPage / BrokerCredentialPage / Phase3SdkConnectScreen ._onConnectionSuccess()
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

**Broker discovery on the review page (Step 3) — unreadable ≠ brokerless
(2026-09-17).** `_prefetchBroker` (page load) and `_checkBrokerConnection`
(Execute tap) read the canonical user via `AqApiService.readUserDetails`. A
`UserDetailsRead.failed` result (network / 5xx / bad body) shows "Unable to
verify broker connection. Please retry. Your broker selection was not
changed." and returns without opening `BrokerSelectionPage` — a transient read
failure must not silently discard the saved selection. Only a record that was
READ and is brokerless / DummyBroker / not connected opens the picker. The
funds probe that follows retries once with fresh canonical credentials when the
same broker's `jwtToken` rotated (see `BROKER_TRADING_ARCHITECTURE.md` §15).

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
| `plan_id` (optional, additive) | `plan_id` | POST /rebalance/process-trade — only sent when `AdvisorConfigService.rebalanceFreezePlan == true` AND a plan was minted (§9) |
| `plan_version` (optional, additive) | `plan_version` | POST /rebalance/process-trade — same gating as `plan_id` |
| — (response only) | `rebalanceFreezePlan` / `repairFreezePlan` (booleans) | GET /api/admin/frontend-config (§9.1) |
| — (response only) | `latestAppVersion*` / `minAppVersion*` / `forceUpdate` / `iosAppStoreId` | GET /api/app-advisor/get?appSubdomain=tidi (§9.1, shared with `docs/ARCHITECTURE.md` update gate) |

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

## 9. Rebalance Plan Freeze (Mobile)

**Consistent with**: `prod-alphaquark-github/docs/REBALANCE_PLAN_FREEZE_PLAN.md` §4.4/§4.5.
Server-side pilot: `ccxt-india rebalancing/utils/plan_freeze.py` — freeze-mints a versioned
plan on `/rebalance/calculate` and executes it (instead of trusting client-held legs) on
`/rebalance/process-trade` when the client forwards `plan_id`/`plan_version`. Live for `tidi`
(`ccxt_common_db.advisor_config.rebalance_freeze_plan=true` AND `repair_freeze_plan=true`,
verified 2026-07-24). Gated client-side on `AdvisorConfigService.rebalanceFreezePlan` — flag
off (fetch failed / advisor not enrolled) reproduces today's legacy behavior exactly.

### 9.1 AdvisorConfigService (new)

`lib/service/AdvisorConfigService.dart` is a small fail-open remote flag/config cache:
- `GET /api/admin/frontend-config` (via `AqApiService.getFrontendConfig()`) → `rebalanceFreezePlan`
  / `repairFreezePlan` booleans, both gated `== true` (missing/failed fetch ⇒ `false`).
- `GET /api/app-advisor/get?appSubdomain=tidi` (via `AqApiService.getAppAdvisorConfig()`) →
  the backend-driven update-gate fields (see `docs/ARCHITECTURE.md` "Backend-driven update
  gate" — shared by both features).
- Both responses are cached through the existing `CacheService` (Hive-backed) tiers
  `aq/admin/frontend-config` / `aq/app-advisor/get` (15 min memory / 6h disk) — no new
  persistence dependency was added; the app already had Hive for exactly this shape of cache.
- `AdvisorConfigService.instance.ensureLoaded()` fires once at app start (`lib/main.dart`,
  bounded by a 4s timeout, fire-and-forget) so the flags are warm before a rebalance flow or
  the splash update-check needs them; every getter defaults to the safe/legacy value until
  then.

### 9.2 Calculate → capture → process-trade forwarding

`RebalanceReviewPage` captures `plan_id`/`plan_version` (plus the calculate-returned
`uniqueId`) from BOTH calculate call sites:
- `_tryServerSideCalculation()` — the initial call (often with `userBroker='DummyBroker'` as
  a probe; ccxt never mints a plan for DummyBroker, so these fields stay `null` there).
- `_tryServerSideCalculationWithBroker()` — the real-broker retry at execute time; this is
  where a plan actually gets minted for a live broker, and its result OVERWRITES (never
  merges with) whatever the DummyBroker probe set, because a plan is only valid for the
  broker/rebalance it was minted against.

These three values are passed into `ExecutionStatusPage` (`frozenUniqueId`/`frozenPlanId`/
`frozenPlanVersion`, all optional — the two other call sites of `ExecutionStatusPage`,
`RebalanceNotificationScreen.dart` and `OrderReviewPage.dart`, don't have calculate data
available and simply omit them, which is a no-op).

`ExecutionStatusPage._executeOrders()` / `_retryFailed()` thread these into
`OrderExecutionService.executeOrders(frozenUniqueId:, planId:, planVersion:)`, which:
1. Reuses `frozenUniqueId` (instead of self-generating `'${modelId}_${epoch}_$email'`) **only
   when** `planId != null && AdvisorConfigService.rebalanceFreezePlan && frozenUniqueId` is
   non-empty. This is required, not cosmetic: ccxt's ownership guard on `process-trade`
   rejects the call as `PLAN_MISMATCH` if the request's `unique_id` doesn't match the plan's
   stored `unique_id` — since the plan was minted keyed to the calculate response's own
   `uniqueId`, executing it with a locally-generated one would 409 on every attempt.
2. Forwards `planId`/`planVersion` into `AqApiService.processTrade(planId:, planVersion:)`,
   which itself re-checks `AdvisorConfigService.rebalanceFreezePlan` before attaching
   `plan_id`/`plan_version` to the request body — flag off or `planId == null` ⇒ body is
   byte-identical to before this change.

### 9.3 409 recompute handling

`OrderExecutionService.executeOrders` inspects the `process-trade` response BEFORE its usual
200/else branches: HTTP 409 with `{status:3, code, recompute:true, message, results:[]}`
(verified against the live ccxt route, `apps/app_model_portfolio.py`) throws
`RecomputeRequiredException(message, code:)` instead of falling through to the generic
non-200 handling — this matters because a 409-recompute means **no order was placed**, so
treating it as a per-order broker rejection (like every other non-200 path) would be
misleading.

`ExecutionStatusPage` catches `RecomputeRequiredException` in both `_executeOrders()` (initial
attempt) and `_retryFailed()` (retry of previously-failed legs — same handling, since a retry
reusing the same frozen plan is expected to `PLAN_ALREADY_CONSUMED` → 409 if the first attempt
already consumed it, which is the CORRECT outcome, not a bug) and sets a distinct
`_recomputeRequired` state: a "Review Needed" status row + a "Review Again" primary action
that pops `ExecutionStatusPage` off the nav stack (it was pushed via
`Navigator.pushReplacement` from `RebalanceReviewPage`, so popping returns to the previous
portfolio screen) rather than resubmitting the same dead `plan_id`. This mirrors the
web/RN contract: on 409-recompute, drop back to review so the NEXT calculate mints a fresh
plan; never loop-resubmit.

### 9.4 Repair-path forwarding

Server-side, `POST /rebalance/get-repair` (ccxt `apps/app_model_portfolio.py`) DOES stamp
additive `planId`/`planVersion`/`attempt` (or `planStatus: 'attempt_in_flight'`) per model when
`plan_freeze.freeze_plan_enabled()` — this is the P3.0 "frozen REPAIR attempt" design
(`prod-alphaquark-github/docs/REPAIR_IMMUTABLE_ATTEMPTS_DESIGN.md`).

The client now calls that endpoint with `{userEmail, modelName, advisor, userBroker}` and reads
its `models[]` response at both the detail and list surfaces. The detail repair handoff preserves
the model's `uniqueId`, `planId`, and `planVersion`; `RebalanceReviewPage` forwards them to
`ExecutionStatusPage`, and `processTrade` attaches the frozen identity when either plan-freeze
flag is enabled. A `409 {recompute:true}` follows the existing Review Again path — it never
blindly resubmits a dead repair plan.

---

## 10. Guarded Zerodha Publisher

The SDK execution lane is deliberately downstream of calculation and all existing
pre-flight checks. It does not call /rebalance/calculate again.

    calculate
      → capture uniqueId / plan_id / plan_version and exact integer legs
      → holdings validation + broker-class sell authorization
         → live-check brokers authorize before dispatch
         → portal brokers submit SELLs first and recover after all-zero-fill refusal
      → executeAdvice(kind=mpRebalance)
      → prepare protected Publisher intent (no dispatch authority)
      → fresh customer tap + exact atomic grant for each SELL batch
      → open granted SELL basket
      → poll exact Zerodha tags until every sell quantity is filled
      → fetch live Zerodha buying power
         → ready: fresh customer tap + grant, then open BUY basket
         → short: explain settlement risk; Stop/Retry/Continue
         → unverified: stop before opening buys
      → finalize exact-tag reconciliation
      → success/partial/paused result
      → any remainder is handled by Repair, never blind direct retry

The customer may choose to continue when sells are confirmed but settlement buying
power is still short. This can produce broker rejections; the UI states why and sends
the remaining exact quantity to the normal Repair workflow. The system does not claim
that T+1 proceeds are guaranteed immediately.

Rollout controls:

- USE_SDK_BROKER_FLOW=true routes connect/reconnect through SDK widgets.
- Zerodha model-portfolio execution is no longer flag-selectable: Release A
  always uses the SDK and fails closed if its protected identity is missing.
- Store rollout remains staged; backend activation support is deployed before
  the mobile build, and no minimum-version hard block is raised during soak.

## 12. Refusals are shown, not spun (22 September 2026)

QA Tab 4 (21 Sep) reduced to three things the app did with a server refusal.

**Execute after market close.** `/sdk/v1/orders/place-rebalance` relays ccxt's
`409 MARKET_CLOSED` ("The market is closed. No rebalance orders were sent…").
The SDK used to return a zero-row `paused/active_intent` result **without
closing its full-screen overlay**, so "Preparing trades…" stayed above every
route until the process died, and this page pushed a zero-row
`ExecutionStatusPage`. Now (SDK `5641423`) the overlay always closes and the
result carries `notSent: true`, `code`, and `recovery.message` = the server's
sentence (`recovery.reason` ∈ `market_closed` / `broker_session_expired` /
`recalculate_required` / `placement_refused`; `recoveryAction: reconnect_broker`
when the session is dead). `RebalanceReviewPage._executeRebalance` shows that
sentence in a snackbar and **stays on the review page** (`loading=false`); a
`reconnect_broker` refusal also drops `_connectedBroker` so the existing gate
re-runs. Before the tap, `isNseClosedNow()` (`lib/utils/market_hours.dart`,
09:15–15:30 IST Mon–Fri, holidays left to the server) offers *OK / Continue
anyway* — a hint, not a gate.

**Calculate refused (409 `PUBLISHER_RECONCILIATION_PENDING`, 503
`RECONCILIATION_CHECK_UNAVAILABLE`).** `_fetchServerRebalance` dropped every
non-2xx body, so `_initRebalance` fell back to "We could not verify this
rebalance with your broker. Reconnect or refresh" — for a barrier a reconnect
cannot clear (an OPEN circuit-locked order; a rolled-day claim). `_refusalMessage`
now renders the server's `message` (which ccxt `4bccf47d` suffixes with the
concrete blocker: *"Still working at your broker: BUY 3 TAPARIA (open, order
2609…)"* / *"Unverified: BRIDGESE 6 (test, batch rbp_1efc…)"*), plus
`accountRecovery.nextAction.label` and `retryAfterSeconds`.

**Home-card poll.** `PortfolioSummaryCard` refreshes every 60 s through
`RebalanceStatusService._fetchCanonicalDeployments` → `/rebalance/get-repair`,
which is a full broker-verified repair server-side. On a non-2xx the service
now remembers the `accountRecovery` per `(email, broker)` and holds off (10 min
for `broker_auth_required`/`broker_snapshot_unavailable`, 5 min for other 503s,
2 min otherwise); `brokerReconnectNeeded()` drives a *"Reconnect Zerodha to
check your latest orders."* line on each card. Returning from a portfolio page
(`clearAllRepairBackoff`) asks again immediately. Before this, one expired
Zerodha token produced ~70 verified repairs an hour and no hint.

Also in this build: Firebase Crashlytics (`firebase_crashlytics`, release-only
`FlutterError.onError` + `PlatformDispatcher.onError` in `main.dart`) — the
"app exited during the Zerodha OTP" report had no telemetry to chase; and the
Current Holdings summary tiles share one precision (`lib/utils/summary_rupees.dart`:
paise below ₹1,000) with a signed loss, instead of "₹205 / ₹205 / −0.2% (₹1)".

## 13. Partial fills and status truth (25–28 September 2026)

`OrderResult` preserves the broker contract's requested, filled and unfilled
quantities. `ExecutionStatusPage` keeps the current submitted batch separate from the
cumulative holdings snapshot and accepts a poll update only when its broker order id
or Publisher tag exactly identifies that row. It renders partial progress (for example,
**Filled 4 of 6 · 2 remaining**) and continues polling while any non-zero remainder is
live. A broker status string such as `COMPLETE` cannot override a contradictory pending
quantity.

The SDK derives the progress header's waiting symbol and the completed state from the
actual result rows, so a filled IDEA row cannot remain the displayed blocker while a
different order is working. A sell-authorization retry is allowed only when the
backend classified the failed remainder as an authorization failure; the retry sends
only `unfilledShares`. Quote keys are canonicalized across broker suffixes such as
`IDEA-EQ`/`IDEA-BE` before holdings totals are calculated, so one alias cannot blank
Current Value and P&L when row prices are otherwise available.

## 11. File Reference

| File | Purpose |
|------|---------|
| `lib/service/RebalanceStatusService.dart` | Per-broker execution status lookup, card state mapping |
| `lib/service/AqApiService.dart` | All API calls (`rebalanceCalculate` including funding-continuation flags, updateSubscriberExecution, etc.) |
| `lib/components/home/portfolio/ModelPortfolioDetailPage.dart` | Portfolio detail + rebalance entry point + paywall enforcement |
| `lib/components/home/portfolio/ManageBrokersPage.dart` | Broker management, disconnect with aq/ cache invalidation |
| `lib/components/home/portfolio/CurrentHoldingsPreviewPage.dart` | Step 2: current holdings with broker cross-reference |
| `lib/components/home/portfolio/RebalanceReviewPage.dart` | Step 3: buy/sell review and execution; funding-consent panel + low-funds disclosure (§2.1) |
| `lib/components/home/portfolio/InvestmentModal.dart` | New subscription + modify investment |
| `lib/components/home/portfolio/BrokerSelectionPage.dart` | Broker connection palette |
| `lib/components/home/portfolio/BrokerAuthPage.dart` | Broker OAuth/credential auth |
| `lib/components/home/portfolio/Phase3SdkConnectScreen.dart` | SDK broker credential/OAuth connection and reconnection |
| `lib/service/AqSdkService.dart` | Firebase-authenticated tenant session mint and shared SDK client |
| `lib/service/OrderExecutionService.dart` | Order execution (real broker + DummyBroker) |
| `lib/widgets/PortfolioSummaryCard.dart` | Market page portfolio cards with status; reconnect hint (§12) |
| `lib/utils/market_hours.dart` | **(NEW, §12)** NSE clock pre-check before Execute |
| `lib/utils/summary_rupees.dart` | **(NEW, §12)** shared tile precision for Invested/Current/P&L |
| `lib/models/model_portfolio.dart` | Portfolio data model |
| `lib/models/rebalance_entry.dart` | RebalanceHistoryEntry + SubscriberExecution models |
| `lib/service/AdvisorConfigService.dart` | **(NEW, §9.1)** Fail-open `frontend-config` + `app-advisor` fetch — feeds `rebalanceFreezePlan`/`repairFreezePlan` and the update-gate fields |
