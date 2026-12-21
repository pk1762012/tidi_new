# TidiStock System Architecture

## 2026-10-08 — Configurable Android screenshot protection (`3.0.50+153`)

Sensitive advisory and model-portfolio screens continue to opt into the
reference-counted `ScreenProtectionMixin`, which delegates to Android
`FLAG_SECURE` through `ScreenProtectionService` and `MainActivity`. Protection
is enabled by default for every normal build. An explicitly authorized QA or
support build can disable it at compile time with:

```sh
flutter build apk --release \
  --dart-define=SCREEN_PROTECTION_ENABLED=false
```

When disabled, both `enableProtection()` and `disableProtection()` clear the
native secure-window flag and keep the reference count at zero. This makes the
switch deterministic across protected-screen navigation without changing the
screen list or maintaining a source fork. Re-enable it by omitting the define
or setting it to `true`; there is no runtime or remotely mutable privacy toggle.

Signed Android artifact:
`build/app/outputs/flutter-apk/Tidi-Wealth-3.0.50-153-No-Screenshot-Block-release.apk`,
package `com.tidi.tidistockmobileapp`, version `3.0.50` / code `153`, APK
Signature Scheme v2, signing-certificate SHA-256
`10aceaccabdfcd710d6e7c22778bd33e0a7771e480417dd77bb08a5cbfcc5958`, APK
SHA-256 `d78f7d53bd847f1aa020e42ae31afa0a7fe2706de6a03258d8701720ae4cef76`.
Validation: 153/153 Flutter tests pass with protection disabled; APK zip and
ELF alignment checks pass. No Android device was attached for an on-device
screenshot attempt.

| Date | Change | Release |
|---|---|---|
| 2026-10-08 | Added a default-on compile-time screenshot-protection switch and produced an explicitly unprotected QA release. | 3.0.50+153 |

## 2026-10-05 — Tab 4 follow-up (`3.0.46+149`)

The email sign-in/register password field now has an accessible Show/Hide
password button; its default remains obscured. Broker connection includes the
Flutter SDK's bounded ICICI hidden-form handoff recovery. A canonical NONE
rebalance stays on the review page with the server's explanation and never
writes a synthetic DummyBroker execution or returns Home automatically.
Angel One personal-key/callback corrections from 3.0.45 remain included.

| Date | Change | Release |
|---|---|---|
| 2026-10-05 | QA Tab 4 items 12–14 plus Souvik's additional Fyers report audited; password visibility and no-action review presentation corrected; ICICI handoff recovery added. Customer broker retests remain pending. | 3.0.46+149 |

## 2026-10-05 — Angel One mobile authentication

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

Validation: Tidi's form/persistence tests (19), trusted callback tests on
both platforms (2 each), backend personal-key/staging/persistence tests (13),
and RN typecheck pass. Signed APK uses the existing Tidi release certificate.
Real customer login, funds/holdings and controlled-order certification are
pending; mocked checks and an APK build do not establish broker certification.
No customer-data migration or order-placement change is part of this correction.


> **Last updated**: 2026-12-20
> **Covers**: Flutter mobile app (`tidistockmobileapp`), Node.js backend (`tidi_Front_back`), AlphaQuark backend (`aq_backend_github`), Broker gateway (`ccxt-india`), WebSocket server, Production web app (`prod-alphaquark-github`)

---

## Change Log

| Date | Change | Files Affected |
|------|--------|----------------|
| 2026-12-21 | **Android `3.0.67 (171)` Play Production release + live API schema parity + Play Developer API uploader.** Audited Flutter models against live `https://api.growscan.in/tidistock/api/*` payloads and fixed `XbrlQuarter` (`*_pct` fields), `AppConfigService` (`briefing` unwrapping, `homeLayout.hiddenSections`, `sebiCompliance.entityName`, `chartOfTheDay.caption`/`pipVideoUrl`/`courseCta`, `filterSpecs` skipping `kind: select`, `metrics.latestClose` LTP + `minBeta`/`minEarningsYieldPct`/`minDrawdownPct`, `userSelectedOptionId`/`streakDays`/`monthlyFreezeRemaining`, and `/api/qa` `answerText`/`answerAudioUrl`), removed hardcoded `"Core Compounders"` teaser copy from `MarketPage`, and standardized `FundamentalScansScreen` stock rows to a fixed 3×2 tabular metric grid + uniform action bar. Added `scripts/upload_play_store.py` and documented the authorized Play Publisher API key path (`ALPHAQUARK/ANDROID/play-publisher.json`, not `TIDI/ANDROID/play-publisher.json`) in `CLAUDE.md` and shared `codes/CLAUDE.md`. Published signed `3.0.67 (171)` `.aab` to Google Play `production` (`status=completed`, edit `17593631249778125855`). | `pubspec.yaml`, `lib/service/AppConfigService.dart`, `lib/service/StockChartService.dart`, `lib/components/home/MarketPage.dart`, `lib/components/home/market/FundamentalScansScreen.dart`, `test/phase2_phase3_engagement_test.dart`, `scripts/upload_play_store.py`, `CLAUDE.md`, `docs/SDK_CHANGELOG.md`, `docs/ARCHITECTURE.md` |
| 2026-12-20 | **All 10 Live Fundamental Scans + Per-Scan Filters + Phase 3 Engagement Features.** Upgraded `FundamentalScansScreen` and `AppConfigService` to support all 10 live scans (2 Free + 8 Pro with locked teaser counts), rich Filters Bottom Sheet (search, sector group, specific sector dropdown, market cap bucket, dynamic `filterSpecs` numeric sliders, 7 sort modes, active filter badge & reset), 1-tap Watchlist bookmark + Stock Chart (`StockChartSheet.open`), and side-by-side Compare (up to 3 stocks). Extended `AppConfigService` with Phase 3 APIs & Hive persistence (`tidi_app_config_v1`) for Daily Market Pulse Polls + Streaks (`/api/polls/today`, `/api/polls/:id/vote`), Community "Ask Manoj" Q&A (`/api/qa`, `/api/qa/:id/upvote`, Free top-3 answered vs Pro full queue/submit/upvote), Watchlist & Smart Alerts (`/api/watchlist`, `/api/alerts`), and `chartOfTheDay` from `/api/app-config`. Added `MarketPulsePollCard`, `ChartOfTheDayCard`, `WatchlistAlertsScreen`, and `AskManojQaScreen` wired cleanly onto `MarketPage`. | `lib/service/AppConfigService.dart`, `lib/components/home/market/FundamentalScansScreen.dart`, `lib/widgets/MarketPulsePollCard.dart`, `lib/widgets/ChartOfTheDayCard.dart`, `lib/components/home/market/WatchlistAlertsScreen.dart`, `lib/components/home/market/AskManojQaScreen.dart`, `lib/components/home/MarketPage.dart`, `test/phase2_phase3_engagement_test.dart`, `test/app_config_service_test.dart` |
| 2026-12-20 | **Stock Chart Icon & Interactive Stock Chart + XBRL Fundamentals Sheet.** Added zero-secret `StockChartService` calling TIDI backend proxy routes (`GET /api/stock-chart/candles/<symbol>?exchange=NSE\|BSE&interval=day\|week\|15minute`, `GET /api/stock-chart/fundamentals/<symbol>`) with pure-Dart `computeSma`, `computeRsi(14)`, Indian-FY `quarterLabel`, `filingMarkers`, `buildKeyStats`, and `chartableStocks` normalization. Added full-height `StockChartSheet` featuring multi-stock horizontal pill tabs, `15 min` / `Daily` / `Weekly` interval chips, self-contained HTML5 Canvas Candlestick + SMA(50/200) + Volume + RSI(14) + `R` filing markers inside `webview_flutter` (with native `fl_chart` fallback), native Key Fundamental tiles, native `fl_chart` Quarterly Results chart (Revenue bars + PAT trend), Last 8 Quarters XBRL table, and compliance footer (`For information only, not a recommendation.`). Wired chart icon buttons onto Stock Recommendations cards, Model Portfolio list cards, Model Portfolio detail header/constituents/holdings, unlocked Fundamental Scans stock rows, and Stock Details screen. | `lib/service/StockChartService.dart`, `lib/service/AppConfigService.dart`, `lib/widgets/StockChartSheet.dart`, `lib/components/home/advisory/StockRecommendationPage.dart`, `lib/components/home/portfolio/ModelPortfolioListPage.dart`, `lib/components/home/portfolio/ModelPortfolioDetailPage.dart`, `lib/components/home/market/FundamentalScansScreen.dart`, `lib/components/home/market/StockDetailsScreen.dart`, `test/stock_chart_service_test.dart` |
| 2026-12-20 | **TIDI Wealth Phase 1 + Phase 2 mobile upgrades.** Added server-driven `AppConfigService` (`/api/app-config`, `/api/briefing/latest`, `/api/insight-cards/latest`, `/api/fundamental-scans`, `/api/widget/morning-pulse`, `POST /api/user/attribution`) with Hive caching, offline/undeployed graceful degradation, and persisted EN/KN bilingual preference; server-driven Home banners/section ordering, blurred Model Portfolio & Stock Pick teasers, Morning Briefing card, and SEBI RA compliance footer; persistent `FloatingAudioMiniPlayer` + lock-screen `just_audio`/`audio_service` with 3-day free -> 30s preview cutoff paywall; frequency-capped `PromoOverlaySheet` + SEBI-sanitized 1-tap PNG `ShareInsightCardSheet`; Android/iOS Morning Pulse home-screen widget sync (`HomeWidgetService` + `TidiMorningPulseWidgetProvider.kt`); native Android/iOS Picture-in-Picture `PipVideoPlayerScreen` wired into `AcademyPage`; and native `FundamentalScansScreen` (2 Free + 4 Pro Bank/NBFC-aware scans). | `pubspec.yaml`, `lib/service/AppConfigService.dart`, `lib/service/BriefingAudioController.dart`, `lib/service/HomeWidgetService.dart`, `lib/widgets/FloatingAudioMiniPlayer.dart`, `lib/widgets/PromoOverlaySheet.dart`, `lib/widgets/ShareInsightCardSheet.dart`, `lib/widgets/SebiComplianceFooter.dart`, `lib/widgets/PipVideoPlayerScreen.dart`, `lib/components/home/MarketPage.dart`, `lib/components/home/market/FundamentalScansScreen.dart`, `lib/components/home/market/ScreenersScreen.dart`, `lib/components/home/AcademyPage.dart`, `lib/components/home/advisory/StockRecommendationScreen.dart`, `lib/components/home/advisory/StockRecommendationPage.dart`, `lib/components/home/profile/SubscriptionPlanScreen.dart`, `lib/screens/homeScreen.dart`, `lib/main.dart`, `android/app/src/main/kotlin/com/tidi/tidistockmobileapp/{MainActivity,TidiMorningPulseWidgetProvider}.kt`, `android/app/src/main/AndroidManifest.xml`, `ios/Runner/{AppDelegate.swift,Info.plist}` |
| 2026-11-11 | **SDK mints carry the TidiStock session.** `AqSdkService._mintSession` now also sends the TidiStock `access_token` as `X-App-Session`. The mint proxy forwards it as `endUserAppSession`, and AlphaQuark verifies it with the TidiStock backend (`GET /api/user`, same check as app-session exchange) when there is no valid Firebase ID token. Phone (OTP) users, who never sign in to Firebase, become verified (`ok_app_session`), so they can keep write scopes once the proxy stops skipping tidi. Needs aq_backend_github #188 and aq-sdk-mint-server #3. | `lib/service/AqSdkService.dart` |
| 2026-10-18 | **Release builds always use the latest SDK `develop`.** iOS CI: an empty `sdk_ref` now resolves the SDK `develop` head to an exact SHA (shown in the run summary) instead of the old 14 Sep pin. Android: new `scripts/build_android_release.sh` fast-forwards `../../alphaquark-mobile-sdk` to `origin/develop` before building and refuses to build if that checkout is dirty, off `develop`, or has unpushed commits; it prints the app/SDK commits and artifact SHA-256 for `docs/SDK_CHANGELOG.md`. | `../.github/workflows/ios-build.yml`, `scripts/build_android_release.sh`, `CLAUDE.md` |
| 2026-10-09 | **Stock lifecycle notifications joined the durable inbox rail.** Creating or booking a stock recommendation, and adding or removing a portfolio stock, now snapshots the payment-independent reachable-device audience before queued direct-token Firebase delivery. Each send produces recipient-level accepted/failed/stale-token evidence; the completed stock mutation remains successful if notification setup fails and reports that state separately. Backend `b389f1a`. | Tidi backend stock/admin/controller services; §10 Durable Notification Inbox |
| 2026-10-08 | **Configurable screenshot protection (`3.0.50+153`).** Normal builds retain `FLAG_SECURE`; explicitly authorized QA/support APKs may compile with `SCREEN_PROTECTION_ENABLED=false`, which clears the native flag on every protection call. | `lib/service/ScreenProtectionService.dart`, `test/screen_protection_config_test.dart`, `pubspec.yaml` |
| 2026-10-05 | Tidi aligns Angel One authentication with the September 29 personal-key rollout; signed 3.0.45+148 APK. | §10 Broker Authentication; `aca4b98` |
| 2026-09-29 | **Broker-confirmed Repair truth (`3.0.36+139`).** Repair refreshes live broker cash before showing a funding gap; sufficient cash changes the panel and leg to **Funds verified — ready to execute**. Execution results retain Upstox's broker order id, raw OPEN state, LIMIT/BSE conversion and limit price, so an accepted working order is never described as an unconfirmed MARKET/NSE submission. | `RebalanceReviewPage.dart`, `ExecutionStatusPage.dart`, `order_result.dart`, aq_mobile_sdk Flutter result normalization |
| 2026-09-29 | **Manual model-portfolio Repair timeout aligned with ccxt (`3.0.35+138`).** The customer-triggered request waits 45 seconds for bounded account + broker verification, while automatic polling keeps its 10-second budget. | `AqApiService.getRepairTrades`, `repair_resume_plan.dart` |
| 2026-09-28 | **Zero-funds continuation rows no longer disappear (`3.0.33+136`).** The initial zero-leg `ADD_FUNDS` calculation is a valid funding decision, not `_calculationFailed`. When **Review stocks and attempt buy** returns a real frozen basket, Tidi explicitly clears any prior calculation-failure state before rendering the rows and separate Accept action. | `RebalanceReviewPage.dart`, `rebalance_funding_visibility_test.dart` |
| 2026-09-28 | **Funding continuation parity (`3.0.32+135`).** A funding shortfall no longer offers to overwrite the saved investment with today's broker cash (including the destructive ₹0 case). Positive cash offers **Continue with available funds**; zero cash offers **Review stocks and attempt buy**. Both ask `/rebalance/calculate` for a fresh frozen plan, preserve the original target, and still require a separate Accept before any order is placed. | `RebalanceReviewPage.dart`, `rebalance_funding_review.dart`, `AqApiService.dart`, funding contract tests |
| 2026-09-28 | **Portal sell-authorization recovery (`3.0.32+135`).** Upstox, ICICI Direct, Kotak, HDFC Securities, IIFL Securities, Motilal Oswal, Groww, Axis Securities and AliceBlue submit SELLs first. An all-zero-fill refusal opens broker-specific eDIS/DDPI recovery; withheld BUYs display as `NOT ATTEMPTED`, and authorization confirmation returns to a fresh protected review. | `RebalanceReviewPage.dart`, `ExecutionStatusPage.dart`, `DdpiAuthPage.dart`, `order_result.dart`, aq_mobile_sdk broker policy |
| 2026-09-28 | **Cross-broker rebalance recovery (`3.0.31+134`).** Tidi now uses broker-specific funds routes for every supported broker, recognizes canonical terminal order states without overriding contradictory quantity evidence, and routes a Dhan protected-cash conflict back to the owning portfolio instead of offering an ineffective calculation retry. | `AqApiService.dart`, `RebalanceReviewPage.dart`, `ExecutionStatusPage.dart`, aq_mobile_sdk status classifier |
| 2026-09-28 | **Tab 4 closure build (`3.0.30+133`).** Broker execution keeps the immutable submitted batch separate from cumulative holdings, preserves broker-reported filled/unfilled quantities, aligns exchange-suffixed quote symbols before totals, and retries only classified sell-authorization failures for the remaining quantity. | `publisher_order_result.dart`, `ExecutionStatusPage.dart`, `market_symbol.dart`, aq_mobile_sdk Flutter client |
| 2026-09-22 | **Flutter SDK sell-auth parity (`3.0.27+130`)** — equity-delivery sells now ask the canonical `/sell-auth` endpoint before placement. A positive Groww/DDPI verdict skips the redundant local prompt; an unavailable or negative verdict retains the visible authorization gate. | aq_mobile_sdk Flutter client; Tidi release pin |
| 2026-09-15 | **Durable app notification inbox (`2.9.17+103`)** — every single-user or segmented admin send snapshots its reachable Tidi recipients in PostgreSQL before Firebase delivery. Authenticated users can list their own notifications and mark one/all read. Mobile adds a bell with unread badge, pull-to-refresh history, foreground badge refresh, and background/terminated generic-push routing to the inbox. Historical sends made before this schema cannot be reconstructed. | Tidi backend notification models/migration/admin+user services/routes; `NotificationInboxService`, `NotificationInboxScreen`, `FCMHandler`, `CustomScaffold`, `HomeScreen` |
| 2026-09-14 | **NSE GMP visibility and freshness** — official NSE/BSE IPO rows remain authoritative, while unmatched current/upcoming IPO Watch rows are retained as clearly labelled unofficial display-only GMP entries with source/update metadata. Closed unmatched rows never enter the official recently-listed view. GMP freshness is bounded by a five-minute shared backend scrape cache, one-minute HTTP cache and fifteen-minute mobile fallback instead of the former multi-hour cache stack. | IPO listing/GMP merge, backend GMP source/cache, mobile cache policy |
| 2026-09-14 | **Model Portfolio Release B (`2.9.13+99`)** — Tidi surfaces fail-closed `BOOK_VERIFICATION_REQUIRED` ownership state on portfolio list/detail screens. Unresolved historical ownership never becomes a Repair action; the customer sees Verify/ownership messaging until operations resolves the exact fingerprint through the canonical server writer. | model portfolio list/detail repair status; model portfolio mobile architecture |
| 2026-09-14 | **Model Portfolio Release A (`2.9.12+98`)** — Tidi now consumes canonical calculate/deployment decisions, removes client-side quantity and DummyBroker completion authority, always routes Zerodha MP execution through the pinned SDK, and requires one customer gesture plus one atomic server grant per immutable Publisher batch. Legacy Zerodha placement fails closed; iOS CI no longer requires the obsolete execution flag. | model portfolio review/status/card services, aq_mobile_sdk pin, CI workflows |
| 2026-08-12 | **Flutter broker SDK parity port** — added a Firebase-authenticated, user-bound AQ SDK scope above the Navigator; SDK-native connect/reconnect UI with broker help, redirect URL, credential prefill, and dedicated-IP attribution; and a guarded Zerodha Kite Publisher execution lane that consumes the already-frozen rebalance plan. Test builds enable the guarded lane; production execution remains behind USE_SDK_EXECUTE_ADVICE=false pending TestFlight validation. | pubspec, main, AqSdkService, broker pages/widgets, rebalance/status pages |
| 2026-04-07 | Fix: `_validate_and_fix_subscription_expiry()` in `client_adder.py` now uses existing DB expiry as extension base instead of always recalculating from `start_date + duration`. Prevents repurchase-extended expiry from being silently shortened. | `ccxt-india/client_adder/client_adder.py` |
| 2026-04-12 | **App renamed** from `tidistockmobileapp` to `Tidi Wealth` (Android `android:label`, iOS `CFBundleDisplayName` + `CFBundleName`) | `android/app/src/main/AndroidManifest.xml`, `ios/Runner/Info.plist` |
| 2026-04-12 | **Google login error handling improved** — `_processFirebaseLogin()` in welcomeScreen now differentiates SocketException / TimeoutException / 5xx server errors / non-JSON responses / 401 auth failures with specific user-facing messages. Previously all errors showed generic "Network error. Please try again." | `lib/screens/welcomeScreen.dart` |
| 2026-04-12 | **createUser() retry** — new user registration now uses `_resilientHttp()` wrapper (2 retries, exponential backoff 500ms/1s/2s) matching the pattern of login/verify/validate endpoints | `lib/service/ApiService.dart` |
| 2026-04-12 | **Auth logging table added** — new `auth_logs` table in TidiStock PostgreSQL captures all login attempts (phone OTP, Google, Apple) with phone/email/method/status/errorMessage/ipAddress/userAgent/dateCreated. Written via fire-and-forget `logAuth()` utility in `social-auth.controller.ts` + `auth.controller.ts`. Deployed to `ssh tidi` via Prisma `db push` | `tidi_Front_back/tidistock-node/prisma/schema.prisma`, `src/utils/auth-logger.ts`, `src/controllers/auth.controller.ts`, `src/controllers/social-auth.controller.ts` |
| 2026-04-12 | **Stock analysis data not displaying** — two bugs fixed: (1) `MarketPage.preloadStockData()` was assigning `stockData` without `setState()` so UI never rebuilt; (2) `getCachedStockAnalysis()` was missing `parseResponse` so individual stock details received full `{data: {summary: ...}}` instead of inner `{summary: ...}`. Also added retry-on-tap when preload failed | `lib/components/home/MarketPage.dart`, `lib/service/ApiService.dart` |
| 2026-04-13 | **Sell orders broken in rebalance** — `_parseBrokerHoldings()` didn't handle real backend response shape `{success: true, data: {broker, holdings: [...]}}`. The old `??` chain short-circuited on `data['data']` Map → runtime throw → empty map → every SELL filtered out. Fixed parser + added safety: only filter sells when holdings map is non-empty | `lib/components/home/portfolio/RebalanceReviewPage.dart` |
| 2026-07-24 | **New `AdvisorConfigService`** (§4) — first remote feature-flag/config layer for this app (previously all flags were compile-time constants in `app_config.dart`). Fetches `GET /api/admin/frontend-config` (feature flags — today: `rebalanceFreezePlan`/`repairFreezePlan`, see `docs/MODEL_PORTFOLIO_MOBILE_ARCHITECTURE.md` §9) and `GET /api/app-advisor/get?appSubdomain=tidi` (app-version gate), both fail-open and cached via the existing `CacheService`. Loaded once at app start (`main.dart`, 4s bounded timeout). | `lib/service/AdvisorConfigService.dart` (new), `lib/service/AqApiService.dart`, `lib/service/CacheService.dart`, `lib/main.dart` |
| 2026-07-24 | **Backend-driven update gate** (§10) — `UpdateCheckService.checkForUpdate()` now prefers `AdvisorConfigService`'s app-advisor version fields (platform-specific `latestAppVersion*`/`minAppVersion*`, `forceUpdate`, `iosAppStoreId`) over the previous Play-Core/iTunes-scrape-only check. Falls back to the original store-scrape + compile-time `AppConfig.forceUpdate` byte-for-byte when backend config isn't available (no fetch yet, fetch failed, or no version fields configured for this advisor — as of 2026-07-26 the `tidi` fields ARE populated, so the backend path is the live one; see "App Update Gate" below for the current values and the release-sequencing rule). `UpdateCheckResult` gained `isMandatory`; `UpdatePromptSheet`/`_UpdateSheet` now key dismissibility off it instead of the compile-time constant directly. | `lib/service/UpdateCheckService.dart`, `lib/widgets/update_prompt_sheet.dart` |
| 2026-07-24 | **Email validation hardened at signup** — email/password sign-up, sign-in, and password-reset in `welcomeScreen.dart` previously only checked `.contains('@')`. Ported `emailValidation.js` (prod-alphaquark-github / Alphab2bapp) verbatim: `EMAIL_REGEX`, whitespace rejection (with a precise "Email cannot contain spaces" message), and a domain-typo map (`suggestDomain`, not yet wired to a UI nudge — see §16). Emails are now normalized (trimmed + lower-cased) before being sent to Firebase. | `lib/utils/email_validation.dart` (new), `lib/screens/welcomeScreen.dart` |
| 2026-07-24 | **Apple relay-identity guard (diagnostic only)** — ported `isUsableEmail`/`isAppleRelayEmail` from Alphab2bapp `accountEmail.js`. Per App Store Review Guideline 4 (fleet policy: accept relay + opt-in linking), a `@privaterelay.appleid.com` identity from Apple Sign-In is still accepted as-is; the guard only adds a debug-visible log when a relay identity is used, since this app doesn't yet have the "link your real email" Settings surface that would consume it. The backend OTP endpoints it would use (`POST /api/auth/apple/request-email-otp` + `verify-email-otp` on aq_backend_github, Firebase-Bearer-authenticated) were verified to exist and work, but wiring a full linking flow needs a new Settings/Account screen — bounded out of this change, see §16. | `lib/utils/account_email.dart` (new), `lib/screens/welcomeScreen.dart` |
| 2026-07-24 | **EDIS/DDPI stale-doc correction** — §14 and `docs/BROKER_TRADING_ARCHITECTURE.md` §16 claimed EDIS/DDPI was "not implemented" / "web only" on mobile. `lib/components/home/portfolio/DdpiAuthPage.dart` (905 lines, pre-existing) actually implements it: Zerodha OAuth WebView, Dhan/Fyers TPIN HTML-form WebViews, Angel One CDSL form WebView, and a manual-instructions fallback for other brokers — invoked from `RebalanceReviewPage._executeRebalance()` when a broker requires sell authorization. Corrected both docs; no code change. | `docs/ARCHITECTURE.md` §14, `docs/BROKER_TRADING_ARCHITECTURE.md` §16 |
| 2026-07-26 | **Update-gate config corrected against the live stores; iOS gate was silently inert.** Audited `tidi.appadvisors` against the real store listings: Android `latestAppVersionAndroid: 2.9.9` matched the Play listing, but **`latestAppVersionIos` was a stale `2.8.10` while the App Store has had `3.0.1` live since 2026-06-15** — since `updateAvailable = latest > installed`, that evaluated false for every iOS user and the iOS update gate never fired. Set `latestAppVersionIos: "3.0.1"` (data-only change; backup of the eight version-gate fields in `tidi.appadvisors_versiongate_bak_20260726`), read-back verified through `GET /api/app-advisor/get?appSubdomain=tidi` with a real signed `aq-encrypted-key`. **Deliberately did NOT raise `minAppVersionIos` (left `2.8.10`)** — that field hard-blocks everyone below it, so narrowing it is a lockout policy decision, not a correction; iOS users below `3.0.1` now get a dismissible nudge instead of nothing. Android left at `2.9.9`: the freeze fix rides in `2.9.10`, which is NOT on the store yet, and bumping the config ahead of the release would prompt for a nonexistent build (or, via `minAppVersion`, hard-block every user). Documented the iOS-vs-Android version-track divergence (`scripts/asc_versioning.rb` floors iOS at the App Store release, so iOS ratcheted to `3.0.x` independently of pubspec `2.9.10`) and the release-sequencing rule under "App Update Gate". | `tidi.appadvisors` (mongo, data-only), `docs/ARCHITECTURE.md` |
| 2026-07-24 | **Repair endpoint + frozen-plan handoff repaired.** The pre-existing dead GET `/rebalance/repair-trades/{email}` call now uses ccxt's real `POST /rebalance/get-repair` contract, the list/detail surfaces parse `models[]`, and an accepted repair preserves its calculate-minted `uniqueId`/`planId`/`planVersion` through execution. The existing 409 recompute path remains terminal for the old plan. | `lib/service/AqApiService.dart`, `ModelPortfolioListPage.dart`, `ModelPortfolioDetailPage.dart`, `RebalanceReviewPage.dart` |
| 2026-07-24 | **Version gate activated in production.** `tidi.appadvisors` now has Android `latest/min=2.9.9`, iOS `latest/min=2.8.10`, `iosAppStoreId=6759147655`, and `forceUpdate=false`; values were read back after the direct Mongo update. | Production Mongo: `tidi.appadvisors` |

---

## Table of Contents

1. [System Overview](#1-system-overview)
2. [Deployment Architecture](#2-deployment-architecture)
3. [Service Map](#3-service-map)
4. [Mobile App Architecture](#4-mobile-app-architecture)
5. [TidiStock Node.js Backend](#5-tidistock-nodejs-backend)
6. [AlphaQuark Node.js Backend](#6-alphaquark-nodejs-backend)
7. [ccxt-india (Broker Gateway)](#7-ccxt-india-broker-gateway)
8. [WebSocket Server](#8-websocket-server)
9. [Database Architecture](#9-database-architecture)
10. [Authentication Flows](#10-authentication-flows)
11. [Payment & Subscription System](#11-payment--subscription-system)
12. [Real-Time Data Pipeline](#12-real-time-data-pipeline)
13. [Cron Jobs & Scheduled Tasks](#13-cron-jobs--scheduled-tasks)
14. [Mobile vs Web Differences](#14-mobile-vs-web-differences)
15. [Related Architecture Documents](#15-related-architecture-documents)
16. [Parked Gaps](#16-parked-gaps)

---

## 1. System Overview

TidiStock is a retail stock market mobile app under the AlphaQuark ecosystem. It provides:
- Market data, stock analysis, pre-market summaries
- AI-powered stock analysis and chat
- Model portfolio management (subscribe, rebalance, trade)
- Stock advisory recommendations
- Academy (courses, workshops)
- Broker integration for live trading

```
┌────────────────────────────────────────────────────────────────────────────┐
│                         CLIENT LAYER                                       │
│                                                                            │
│  ┌──────────────────────┐          ┌──────────────────────┐               │
│  │  TidiStock Mobile     │          │  AlphaQuark Web       │               │
│  │  (Flutter - iOS/Android)│        │  (React SPA)          │               │
│  │  tidistockmobileapp   │          │  prod-alphaquark-github│              │
│  └──────────┬─────────────┘          └──────────┬────────────┘              │
└─────────────┼──────────────────────────────────┼───────────────────────────┘
              │                                  │
              ▼                                  ▼
┌────────────────────────────────────────────────────────────────────────────┐
│                        NGINX REVERSE PROXY                                 │
│                        (SSL termination, routing)                          │
│                                                                            │
│  api.growscan.in ──────────────────────────► :3000 (TidiStock Node.js)    │
│  server.alphaquark.in ─────────────────────► :8001 (AQ Backend Node.js)   │
│  ccxtprod.alphaquark.in ───────────────────► :8002 (ccxt-india Gunicorn)  │
│  ccxtprod.alphaquark.in/webhook ───────────► :8004 (Webhook service)      │
│  websocket.alphaquark.in ──────────────────► :5500 (WebSocket Python)     │
│  ai.growscan.in ───────────────────────────► :8080 (Market Data AI)       │
└────────────────────────────────────────────────────────────────────────────┘
              │                                  │
              ▼                                  ▼
┌────────────────────────────────────────────────────────────────────────────┐
│                        BACKEND SERVICES                                    │
│                                                                            │
│  ┌─────────────────────┐  ┌─────────────────────┐  ┌──────────────────┐  │
│  │ TidiStock Backend    │  │ AQ Backend           │  │ ccxt-india       │  │
│  │ (Express 5 + TS)    │  │ (Express 4 + JS)    │  │ (Flask + Python) │  │
│  │ Docker @ :3000      │  │ PM2/Node @ :8001    │  │ Gunicorn @ :8002 │  │
│  │                     │  │                     │  │                  │  │
│  │ User auth (OTP)     │  │ User management     │  │ Broker trading   │  │
│  │ Subscriptions       │  │ Client groups       │  │ Order execution  │  │
│  │ Market data proxy   │  │ Model portfolios    │  │ Portfolio rebal  │  │
│  │ Stock search        │  │ Recommendations     │  │ Holdings fetch   │  │
│  │ Courses/workshops   │  │ Plans/billing       │  │ 12+ broker APIs  │  │
│  │ Admin panel         │  │ Broker connections  │  │ GTT orders       │  │
│  │ AQ gateway          │  │ Firebase push       │  │ WebSocket LTP    │  │
│  │ WebSocket broadcast │  │                     │  │ Algo execution   │  │
│  └────────┬────────────┘  └────────┬────────────┘  └────────┬─────────┘  │
│           │                        │                         │            │
│  ┌────────▼────────────┐  ┌────────▼────────────┐  ┌────────▼─────────┐  │
│  │ PostgreSQL 15       │  │ MongoDB Atlas        │  │ MongoDB Atlas    │  │
│  │ (Docker @ :5432)    │  │ (cluster0)           │  │ + PostgreSQL     │  │
│  │ Prisma ORM          │  │ Mongoose ODM         │  │ + Redis          │  │
│  └─────────────────────┘  └─────────────────────┘  └──────────────────┘  │
└────────────────────────────────────────────────────────────────────────────┘
```

---

## 2. Deployment Architecture

**Server**: Single Ubuntu server accessed via `ssh tidi`

### Running Services

| Service | Process | Port | Location on Server |
|---------|---------|------|-------------------|
| TidiStock Backend | Docker (tidi-backend) | 3000 | `~/tidi_Front_back/tidistock-node/` |
| TidiStock DB | Docker (tidi-db) | 5432 | PostgreSQL 15-alpine container |
| AQ Backend | systemd (alphaquark.service) | 8001 | `~/servers/server1/aq_backend_github/` |
| ccxt-india | systemd (ccxt_prod.service) via Gunicorn | 8002 | `~/servers/server2/ccxtprod/ccxt-india/` |
| Webhook | systemd (ccxt_webhook.service) via Gunicorn | 8004 | `~/servers/server2/webhook/` |
| WebSocket | systemd (websocket-alphaquark.service) | 5500 | `~/servers/server2/websocket/` |
| Market Data AI | Python process | 8080 | (ai.growscan.in / ai.dematbazaar.in) |
| MySQL | Native | 3306 | Legacy (still running) |
| Redis | Native | 6379 | Cache for ccxt-india |
| Nginx | Native | 80/443 | Reverse proxy + SSL |

### Domain Routing (Nginx)

| Domain | Upstream | Purpose |
|--------|----------|---------|
| `api.growscan.in/tidistock/*` | :3000 | TidiStock mobile API (strips /tidistock prefix) |
| `api.growscan.in/*` | :3000 | TidiStock direct API |
| `server.alphaquark.in` | :8001 | AlphaQuark backend API |
| `ccxtprod.alphaquark.in` | :8002 | Broker gateway (ccxt-india) |
| `ccxtprod.alphaquark.in/webhook` | :8004 | Broker webhooks |
| `websocket.alphaquark.in` | :5500 | WebSocket server (indices, LTP) |
| `ai.growscan.in` | :8080 | Market data / AI analysis |

### Docker Deployment (TidiStock)

```
docker-compose.yml:
  api:
    image: tidistock-node-api
    port: 3000
    startup: prisma migrate deploy && node dist/server.js
    healthcheck: GET /health (DB connectivity)

  postgres:
    image: postgres:15-alpine
    port: 5432
    volumes: postgres-data (persistent)

deploy.sh:
  1. git pull
  2. Verify PostgreSQL reachable
  3. Backup database
  4. Build new Docker image (while old container serves)
  5. docker compose up -d (swap)
  6. Health check (90s timeout, rollback on failure)
```

---

## 3. Service Map

### How the Mobile App Reaches Each Service

```
Mobile App (Flutter)
  │
  ├── User Auth, Profile, Subscriptions, Courses
  │   └── api.growscan.in/tidistock/api/* ──► TidiStock Backend (:3000)
  │
  ├── Market Data, Stock Analysis, AI Chat
  │   └── ai.growscan.in/* ──► Market Data AI (:8080)
  │
  ├── Model Portfolio APIs (subscribe, rebalance, view)
  │   └── server.alphaquark.in/api/* ──► AQ Backend (:8001)
  │       └── (AQ Backend proxies to ccxt-india for trade ops)
  │
  ├── Direct Trading Operations
  │   └── ccxtprod.alphaquark.in/* ──► ccxt-india (:8002)
  │       ├── /rebalance/calculate
  │       ├── /rebalance/process-trade
  │       ├── /rebalance/user-portfolio/latest
  │       └── /order/place, /gtt/place, etc.
  │
  ├── Real-Time Market Indices
  │   └── wss://websocket.alphaquark.in/ws/indices ──► WebSocket (:5500)
  │
  └── Real-Time LTP (Last Traded Price)
      └── wss://websocket.alphaquark.in/ltp ──► WebSocket (:5500)
          └── (WebSocket server connects to ccxt-india Socket.IO for LTP data)
```

### Environment Variables (Mobile App `.env`)

```
API_URL=https://api.growscan.in/tidistock/       # TidiStock backend
MARKET_DATA_URL=https://ai.growscan.in/           # Market data AI
AQ_BACKEND_URL=https://server.alphaquark.in/      # AlphaQuark backend
AQ_CCXT_URL=https://ccxtprod.alphaquark.in/       # ccxt-india broker gateway
MARKET_WS_URL=wss://websocket.alphaquark.in/ws/indices  # Market indices WS
AQ_CCXT_WS_URL=wss://websocket.alphaquark.in/ltp       # LTP WS
```

---

## 4. Mobile App Architecture

**Framework**: Flutter (Dart), SDK ^3.9.2
**Version**: 1.0.8+25

### Screen Structure (5 Core Tabs)

1. **Market Page** (`MarketPage.dart`) - Indices, charts, pre-market, stock screeners
2. **Advisory Page** - Stock recommendations (subscription-gated), portfolio history
3. **Model Portfolio** - Subscribe, rebalance, track holdings
4. **Academy Page** - Workshops, courses, QR registration
5. **Profile Page** - User details, subscriptions, transactions

### State Management

- **StatefulWidget + setState()** — Primary pattern for all screens
- **FlutterSecureStorage** — Persistent auth token, profile data
- **ValueNotifier** — Chart data, real-time price updates
- **Timer-based polling** — Banner carousel (4s), chart updates (500ms), FCM checks (15min)
- No Redux/BLoC/Riverpod

### Key Services

| Service | File | Purpose |
|---------|------|---------|
| ApiService | `lib/service/ApiService.dart` | All TidiStock backend calls |
| AqApiService | `lib/service/AqApiService.dart` | AlphaQuark/ccxt-india calls (rebalance, portfolio) |
| RazorPayService | `lib/service/RazorPayService.dart` | Payment checkout |
| RebalanceStatusService | `lib/service/RebalanceStatusService.dart` | Per-broker execution status mapping |
| OrderExecutionService | `lib/service/OrderExecutionService.dart` | Trade execution (real + DummyBroker) |
| FCMHandler | `lib/widgets/FCMHandler.dart` | Push notification handling |
| NotificationInboxService | `lib/service/NotificationInboxService.dart` | Durable inbox fetch/read state and bell refresh/open signals |
| AdvisorConfigService | `lib/service/AdvisorConfigService.dart` | Remote feature flags + app-version gate (NEW, §Remote Config below) |
| ScreenProtectionService | `lib/service/ScreenProtectionService.dart` | Reference-counted Android `FLAG_SECURE` bridge; default-on compile-time override via `SCREEN_PROTECTION_ENABLED` for explicitly authorized QA/support builds |

### Navigation

- Global `navigatorKey` for FCM deep linking
- `RouteObserver` for lifecycle tracking
- Tab-based bottom navigation (5 tabs)
- Push navigation for detail pages

### Durable Notification Inbox

The admin sender remains under the web dashboard's User Management page. Admin
single-user/segmented sends and stock lifecycle events (recommendation create or
book, portfolio add or remove) first create one `app_notifications` row and one
`app_notification_recipients` row per reachable user in the audience snapshot,
then call Firebase. This ordering guarantees that a provider failure cannot
make the message disappear from the app inbox. Stock lifecycle sends use queued
direct-token multicast so they produce accepted/failed counts and stale-token
cleanup instead of the former unobservable topic-only send. The stock mutation
does not become a false HTTP failure if notification setup fails; its response
reports `notification.state=queue_failed` separately.

The snapshot is based on the same payment-independent reachable-device audience
used for push delivery; "No active plan" includes never-paid and expired users.

Authenticated mobile endpoints are:

- `GET /api/user/notifications?limit=&offset=` — newest-first items plus total
  and unread counts; user identity always comes from the JWT.
- `PATCH /api/user/notifications/:id/read` — marks only the authenticated
  user's recipient row.
- `PATCH /api/user/notifications/read-all` — marks all of that user's rows.

The home app bar owns the bell/unread badge. The inbox shows the newest 100
messages, supports pull-to-refresh and mark-one/mark-all read. Foreground pushes
refresh the badge; tapping a generic push from background or terminated state
opens the inbox after the authenticated Home screen is ready. Rebalance pushes
retain their specialized rebalance route. Messages sent before the persistence
migration have delivery audits but no recipient snapshot and therefore do not
appear retroactively. Stock lifecycle topic sends made before backend `b389f1a`
have neither recipient snapshots nor per-device delivery audits and cannot be
reconstructed retroactively.

### Remote Config (AdvisorConfigService)

Until 2026-07-24 every feature flag in this app was a compile-time constant in
`lib/config/app_config.dart` (e.g. `AppConfig.forceUpdate`). `AdvisorConfigService`
(`lib/service/AdvisorConfigService.dart`) is the first remote config layer:

- `GET /api/admin/frontend-config` (aq_backend_github) → per-advisor feature flags.
  Today: `rebalanceFreezePlan` / `repairFreezePlan` (see
  `docs/MODEL_PORTFOLIO_MOBILE_ARCHITECTURE.md` §9 "Rebalance Plan Freeze"). Both are
  gated with a strict `== true` check — a missing key or failed fetch means OFF.
- `GET /api/app-advisor/get?appSubdomain=tidi` (aq_backend_github) → the backend-driven
  app-version gate: `latestAppVersion`/`latestAppVersionAndroid`/`latestAppVersionIos`,
  `minAppVersion`/`minAppVersionAndroid`/`minAppVersionIos`, `forceUpdate`,
  `iosAppStoreId`. Consumed by `UpdateCheckService` (see "App Update Gate" below).
- Both requests reuse `AqApiService`'s existing header/base-URL convention
  (`X-Advisor-Subdomain` + `aq-encrypted-key` JWT, same `baseUrl`) — no new auth
  mechanism was introduced.
- Both responses are cached through the app's existing Hive-backed `CacheService`
  (keys `aq/admin/frontend-config` / `aq/app-advisor/get`, 15 min memory / 6h disk) —
  no new persistence dependency (e.g. `shared_preferences`) was added, since the app
  already had a fitting cache layer.
- **Fail-open contract**: every getter on `AdvisorConfigService` defaults to the safe/
  legacy value (flags `false`, version-gate fields `null`) until a fetch succeeds. A
  slow or failed network call at startup can never silently enable a money-moving
  feature or make the update gate more aggressive than the compile-time fallback.
- Loaded once, fire-and-forget with a 4s bounded timeout, from `main()` before
  `runApp()` — so the flags are warm (in the common case) before the splash screen's
  update check or the first rebalance flow needs them, without blocking first paint.

### App Update Gate

`UpdateCheckService.checkForUpdate()` (`lib/service/UpdateCheckService.dart`) decides
whether to show the update bottom sheet (`lib/widgets/update_prompt_sheet.dart`),
fired from `SplashScreen` concurrently with its splash delay.

- **Backend-driven (authoritative when available)**: if `AdvisorConfigService` has any
  app-advisor version field loaded (`hasAppVersionConfig`), the check compares the
  installed version against the platform-resolved `latestAppVersion*` (iOS falls back
  to the generic `latestAppVersion` if `latestAppVersionIos` isn't set, same for
  Android), builds the store URL (Play Store by package id on Android; on iOS, `https://
  apps.apple.com/app/id<iosAppStoreId>` — if `iosAppStoreId` isn't configured, this path
  returns null and falls through to the legacy iOS check below rather than showing a
  dead "Update Now" button), and computes `isMandatory`: mandatory by default unless the
  backend explicitly sets `forceUpdate: false`, further narrowed by `minAppVersion*`
  when present (below the floor is ALWAYS mandatory, regardless of `forceUpdate`).
- **Legacy fallback (byte-identical to pre-2026-07-24 behavior)**: when backend config
  isn't available yet, or the app-advisor doc has no version fields, or (iOS only) no
  `iosAppStoreId` is configured — Android uses Play Core's `InAppUpdate.checkForUpdate()`,
  iOS scrapes the iTunes lookup API, and `isMandatory` is the compile-time
  `AppConfig.forceUpdate` constant.
- **Blocking below the floor (2026-11-01).** When the result is mandatory, `SplashScreen`
  replaces itself with `lib/widgets/force_update_screen.dart` (`PopScope(canPop: false)`, only
  "Update Now" → store) and never continues to Home/Welcome. Before this, the mandatory sheet
  could be closed with Android back (a bottom sheet route still pops) and the splash then
  navigated on regardless, so the floor never actually stopped an old build. Optional updates
  still use the dismissible sheet. A check that fails or times out (6 s) still lets the user in:
  only a positive "installed < `minAppVersion*`" blocks. The 18 s safety timeout and every
  navigation go through one `_left` guard so a late path cannot navigate twice.
- **Decision rule** (`UpdateCheckService.decide`, pinned by `test/update_gate_test.dart`): an
  update is available when installed < `latest*` **or** installed < `min*`, so a stale
  `latestAppVersion*` can no longer hide a floor; mandatory iff installed < `min*` (no floor →
  `forceUpdate != false`).
- Builds before this change keep the old, bypassable sheet; builds before 2026-07-24 have no
  backend gate at all. Only rotating the bundled key pair stops those.
- `UpdateCheckResult` gained an `isMandatory` field; `UpdatePromptSheet`/`_UpdateSheet`
  key `isDismissible`/`enableDrag`/the "Maybe Later" button off it (passed through from
  whichever path produced the result) instead of reading `AppConfig.forceUpdate`
  directly.
- **Production configuration (verified against the live stores 2026-07-26):**
  Android latest/min `2.9.9`; iOS latest `3.0.1` / min `2.8.10`; generic latest/min `2.9.9`;
  `forceUpdate:false`; `iosAppStoreId:6759147655`. (As of 2026-11-01: Android and iOS
  latest/min `3.0.63`, the first public-key-pair build; generic fields still `2.9.9`.) Platform-specific fields prevent iOS from
  inheriting Android's version. Read-back verified through `GET /api/app-advisor/get?appSubdomain=tidi`
  (the route returns the whole doc via `.lean()` with no projection, so the fields reach the app).
- 🔴 **The two platforms are on DIFFERENT version tracks — this is by design, not drift.**
  Android ships the pubspec version (`2.9.x`). iOS does NOT: `.github/workflows/ios-build.yml`
  runs `scripts/asc_versioning.rb`, which floors the marketing version at the highest App Store
  release and bumps its last component when pubspec is below that floor, so every upload is
  strictly higher than the last approved build. iOS has therefore ratcheted to `3.0.x`
  (`3.0.1`, live 2026-06-15) while pubspec still reads `2.9.10`. **Never copy the Android/pubspec
  number into `latestAppVersionIos`** — it would be lower than what users already have, making
  `updateAvailable` permanently false and silently disabling the iOS gate. That is exactly the
  state this config was in until 2026-07-26 (`latestAppVersionIos` was a stale `2.8.10`).
- 🔴 **RELEASE SEQUENCING — bump the config only AFTER the store build is live.**
  `updateAvailable = latest > installed` and `mandatory = min > installed` (a present
  `minAppVersion*` OVERRIDES `forceUpdate:false`). So setting `latestAppVersion*` to a build that
  is not yet on the store prompts every user to fetch something that does not exist, and setting
  `minAppVersion*` to it **hard-blocks every user with no way to comply — a full app outage.**
  Correct order: ship to Play/App Store → confirm the listing shows the new version → then update
  these fields. Verify the live values with
  `curl -s "https://itunes.apple.com/lookup?id=6759147655&country=in"` (iOS) and the Play listing
  for `com.tidi.tidistockmobileapp` (Android). Raising `minAppVersion*` is a user-lockout policy
  decision, not a routine correction — get explicit sign-off before narrowing that floor.

---

## 5. TidiStock Node.js Backend

**Stack**: Express 5.2.1 + TypeScript + Prisma ORM + PostgreSQL
**Entry**: `tidi_Front_back/tidistock-node/src/server.ts`

### Responsibilities

- User authentication (phone OTP via Message Central)
- Social auth (Google/Apple via Firebase)
- Subscription management (monthly/half-yearly/yearly via Razorpay)
- Stock search and portfolio data
- Market data proxy (stock analysis, option chains, news)
- Admin panel (user management, stock uploads, revenue stats)
- Course and workshop management
- IPO data and GMP scraping
- FII/DII institutional flow data
- Model portfolio subscription gateway (proxies to AQ backend)
- 4 WebSocket broadcast channels (indices, intraday, options, LTP)
- SSE endpoint for live stock recommendations

### API Route Groups

| Route | Purpose |
|-------|---------|
| `POST /api/user/create` | Register user (phone) |
| `GET /api/user/login/:phone` | Trigger OTP |
| `GET /api/user/verify/:phone/:otp` | Verify OTP, return JWT |
| `GET /api/user` | Get profile (4hr cache) |
| `POST /api/user/create_subscription_order/:type` | Create Razorpay order |
| `GET /api/portfolio` | Model portfolio data |
| `GET /api/stock/:query` | Stock search |
| `GET /api/ipo` | IPO listings |
| `POST /api/fii` | FII/DII data |
| `GET /api/user/model-portfolio/subscriptions` | AQ strategy subscriptions |
| `POST /api/user/model-portfolio/subscribe` | Subscribe to AQ strategy |
| `GET /stock_analysis/:symbol` | Stock analysis (12hr cache) |
| `GET /index/quote/:symbol` | Index quote (30s cache) |
| `GET /news` | News RSS (10min cache) |
| `POST /api/webhook/razorpay` | Payment webhook |
| Admin routes under `/api/admin/*` | User mgmt, uploads, stats |

### Middleware

- `auth.middleware.ts` — JWT verification (Bearer token or query param)
- `cache.middleware.ts` — HTTP caching (ETag, Cache-Control, stale-while-revalidate)
- `validation.middleware.ts` — Zod schema validation
- Rate limiting: 200 req/15min general, 10 req/15min auth

---

## 6. AlphaQuark Node.js Backend

**Stack**: Express 4.18.2 + JavaScript + Mongoose + MongoDB
**Entry**: `aq_backend_github/index.js`
**Port**: 8001

### Responsibilities

- Advisor and client management
- Model portfolio CRUD (strategies, allocations, rebalancing metadata)
- Broker connection management (8+ brokers)
- Trade recommendation engine (send/accept/execute)
- Subscription plans and billing
- Client group management
- Multi-broker trade processing (proxies to ccxt-india)
- Firebase push notifications

### Key Differences from TidiStock Backend

| Aspect | TidiStock Backend | AQ Backend |
|--------|------------------|------------|
| Database | PostgreSQL + Prisma | MongoDB + Mongoose |
| Language | TypeScript | JavaScript |
| Focus | Retail consumer (TidiStock app) | Advisor platform (AlphaQuark web) |
| Auth | Phone OTP | Firebase + email/password |
| Brokers | Gateway to AQ for model PF | Direct broker route handlers |
| Trading | No direct trading | Trade recommendations + execution |

---

## 7. ccxt-india (Broker Gateway)

**Stack**: Python + Flask + Gunicorn
**Port**: 8002
**Entry**: `ccxt-india/wsgi.py`

### Supported Brokers (12+)

Zerodha, Angel One, Upstox, Dhan, Fyers, HDFC Securities, ICICI Direct, IIFL Securities, Kotak Securities, AliceBlue, Motilal Oswal, Groww, Axis Securities

### Key Endpoints

| Endpoint | Purpose |
|----------|---------|
| `POST /order/place` | Unified order placement (LIMIT, MARKET, SL, GTT) |
| `POST /order/cancel` | Cancel order |
| `POST /gtt/place` | Good-Till-Triggered conditional orders |
| `POST /misc/get-holdings` | Fetch broker holdings |
| `POST /misc/get-positions` | Fetch broker positions |
| `POST /misc/get-funds` | Fetch account margins |
| `POST /rebalance/calculate` | Calculate rebalance orders |
| `POST /rebalance/process-trade` | Execute rebalance trades |
| `POST /rebalance/get-repair` | Verify exact residual legs against the broker. Explicit customer refreshes allow 45 seconds for the bounded account + order-book pass; automatic polling keeps the API client's 10-second default. |
| `GET /rebalance/user-portfolio/latest/{email}/{model}` | User portfolio state |
| `POST /rebalance/change_broker_model_pf` | Change active broker for model PF |
| `POST /rebalance/insert-user-doc` | Create/update user subscription |
| `PUT /rebalance/update/subscriber-execution` | Update execution status |
| `POST /{broker}/login-url` | Get broker OAuth URL |
| `POST /{broker}/gen-access-token` | Exchange auth code for token |

### Architecture

```
Flask WSGI App
  ├── apps/app_order.py        → Unified order API
  ├── apps/app_gtt.py          → GTT order API
  ├── apps/app_zerodha.py      → Zerodha-specific
  ├── apps/app_angelone.py     → Angel One-specific
  ├── apps/app_model_portfolio.py → Rebalancing
  ├── ... (per-broker apps)
  │
  ├── brokers/                  → Broker implementations
  │   ├── zerodha/zerodha.py
  │   ├── angelone/angelone.py
  │   └── ... (each broker)
  │
  ├── algo_execution/services/  → Order execution engine
  ├── rebalancing/              → Portfolio rebalancing logic
  ├── portfolio/                → Holdings aggregation
  └── common/                   → DB, logging, encryption
```

### Security

- `aq-encrypted-key` header: JWT with 60-second expiry
- Broker credentials stored encrypted (AES) in MongoDB
- Redis rate limiting

---

## 8. WebSocket Server

**Stack**: Python + Socket.IO
**Port**: 5500
**Location**: `~/servers/server2/websocket/`

### Channels

| Endpoint | Data | Frequency |
|----------|------|-----------|
| `/ws/indices` | NIFTY, BANKNIFTY, SENSEX quotes | Every 5 seconds |
| `/ltp` | Last Traded Price for subscribed symbols | Real-time (100ms) |
| `/ws/intraday_5m_priceaction` | 5-min candles + RSI + VWAP | Every 30 seconds |
| `/ws/option-pulse` | Option chain, Greeks, PCR | Every 30 seconds |

Data source: AngelOne via ccxt-india Socket.IO client connection.

---

## 9. Database Architecture

### PostgreSQL (TidiStock — Docker)

| Table | Purpose |
|-------|---------|
| `users` | User accounts (phone, name, FCM token, PAN) |
| `subscriptions` | Subscription status (type, expiry) |
| `wallets` | User wallet balances |
| `subscription_orders` | Razorpay payment orders |
| `stocks` / `nifty50_stocks` / `etfs` | Stock master data |
| `stock_recommends` | Stock recommendations (LIVE/BOOKED) |
| `portfolios` | Model portfolio stocks |
| `daily_stock_prices` | Historical OHLCV |
| `stock_fundamentals` | PE, PB, EPS, beta, etc. |
| `stock_analysis_cache` | Cached analysis JSON (12hr TTL) |
| `ipo_data` / `ipo_gmp` | IPO data and GMP |
| `fii_dii_data` | Institutional flows |
| `courses` / `branches` | Academy data |
| `model_portfolio_subscriptions` | AQ strategy subscriptions (links aqEmail) |
| `configs` | Key-value configuration |
| `notification_delivery_audits` | Operator send outcome and provider error audit |
| `app_notifications` | Durable admin notification content and audience metadata |
| `app_notification_recipients` | Audience snapshot and per-user read timestamp |

### MongoDB (AlphaQuark — Atlas)

| Collection | Database | Purpose |
|------------|----------|---------|
| `users` | Per-advisor DB | User profiles + broker credentials |
| `modelPortfolios` | Per-advisor DB | Strategy definitions, allocations |
| `modelPortfolioUsers` | Per-advisor DB | User subscriptions + holdings + P&L |
| `traderecos` | Per-advisor DB | Trade recommendations with execution |
| `Plans` | Per-advisor DB | Subscription plans |
| `Subscriptions` | Per-advisor DB | Active subscriptions |
| `clientListData` | Per-advisor DB | Client information |
| `groupList` | Per-advisor DB | Client groups |

### Redis (ccxt-india)

- LTP cache (in-memory symbol prices)
- Rate limiting counters
- Symbol master caching

---

## 10. Authentication Flows

### Mobile App (TidiStock)

```
Phone number → POST /api/user/validate/{phone}
  ├── 200: User exists → GET /api/user/login/{phone} (triggers OTP)
  └── 404: New user → POST /api/user/create (name + phone) → triggers OTP

OTP entry → GET /api/user/verify/{phone}/{otp}
  └── Returns JWT access_token

Store in FlutterSecureStorage:
  access_token, user_id, phone_number, is_subscribed, is_paid, etc.

Token refresh: GET /api/validate (automatic before requests)
```

#### Social Auth (Google Sign-In)

```
Google Sign-In → Firebase ID token → POST /api/social-auth/firebase-lookup
  ├── 202 (linked): Already linked → JWT returned → login
  └── 200 (not linked): Phone collection dialog → link account
      └── Cancel: Signs out Firebase + Google to prevent partial auth state
```

#### Email/Password Sign-In &amp; Sign-Up Validation

`welcomeScreen.dart`'s email/password dialog (register, sign-in, and "forgot password")
previously only checked `email.contains('@')`. Now uses `lib/utils/email_validation.dart`
(ported verbatim from prod-alphaquark-github / Alphab2bapp `emailValidation.js`):
`EMAIL_REGEX` (`^[^\s@]+@[^\s@]+\.[^\s@]+$`), a precise "Email cannot contain spaces"
message when whitespace is detected, and `suggestDomain()` (typo map: `gmail.co` →
`gmail.com`, `yhoo.com` → `yahoo.com`, etc. — not yet wired to a UI nudge, see §16 Parked
Gaps). The email actually sent to Firebase (`createUserWithEmailAndPassword` /
`signInWithEmailAndPassword` / `sendPasswordResetEmail`) is now the validator's
`normalized` form (trimmed + lower-cased), not the raw controller text.

#### Apple Sign-In Relay Identity

Apple Sign-In (`welcomeScreen._signInWithApple()`) always yields an email from Firebase
— either the user's real address or a `@privaterelay.appleid.com` alias ("Hide My
Email"). Per App Store Review Guideline 4, the app MUST accept whichever address Apple
provides and must NOT force the user to type a different one at sign-in — this app does
not (and must not) reject or block on a relay email. `lib/utils/account_email.dart`
(`isUsableEmail` / `isAppleRelayEmail`, ported from Alphab2bapp's `accountEmail.js`) is
wired in as a **diagnostic-only** check: when the Firebase email is a relay alias, a
debug log is emitted so this is visible in development, but sign-in proceeds unchanged.

This app does not yet have a post-login "link your real email" Settings flow (Alphab2bapp
has `AccountSettingsScreen` → `EmailScreenAppleLogin`, which POSTs to aq_backend_github's
`/api/auth/apple/request-email-otp` + `/verify-email-otp`, both Firebase-Bearer-
authenticated — verified to exist and work against the live server). Wiring the OTP
prompt here would require adding a new Settings/Account screen and route (this app has
none today), which is out of scope for this change — see §16 Parked Gaps.

#### Account Deletion Flow

```
Profile → "Delete Account" → Type "DELETE" to confirm
  → DELETE /api/user (backend: sets accountExpired=true, deletes Firebase Auth user via Admin SDK, removes SocialAuth records)
  → GoogleSignIn().disconnect() (revokes Google authorization)
  → FirebaseAuth.instance.signOut()
  → Clear local storage → Navigate to WelcomeScreen
```

**Important**: Backend `expireUser()` deletes the Firebase Auth user to prevent re-login via Google Sign-In.

#### Disclaimer Decline

When user declines the disclaimer, the app signs out Firebase and Google before clearing storage, preventing an infinite loop where Google auto-signs them back in.

### Web App (AlphaQuark)

- Firebase Authentication (Google/email)
- JWT token for API requests
- Multi-advisor support (user_onBoard_from field)

### Broker Authentication

See `docs/BROKER_TRADING_ARCHITECTURE.md` for full details.

---

## 11. Payment & Subscription System

### TidiStock (Mobile)

**Gateway**: Razorpay
**Plans**: Monthly (249), Half-Yearly (1399), Yearly (2799)

```
User selects plan → POST /api/user/create_subscription_order/{type}
  → Returns Razorpay orderId + amount
  → Open Razorpay checkout UI
  → Payment success
  → POST /webhook/razorpay (backend verifies signature)
  → Update subscription expiration
  → FCM push: "You are Subscribed!"
  → App navigates to success screen
```

### AlphaQuark (Web)

**Gateways**: Razorpay, PayU, Cashfree
**Plans**: Advisor-defined (free and paid tiers)
**Model PF**: Separate payment flow via `/api/user/model-portfolio/create-order`

### Subscription-Gated Features

| Feature | Requires |
|---------|----------|
| Stock advisory/recommendations | `is_subscribed=true && is_paid=true` |
| Model portfolio trading | AQ strategy subscription (separate from TidiStock subscription) |
| AI Bot | TidiStock subscription |
| PAN collection | Prompted before first recommendation view |
| Model PF performance charts & metrics | AQ strategy subscription (gated in `ModelPortfolioDetailPage.dart`) |
| Model PF rebalance dates/history/count | AQ strategy subscription (frequency visible to all) |
| Model PF strategy & methodology details | AQ strategy subscription (truncated preview for non-subscribers) |

**Paywall enforcement**: `ModelPortfolioDetailPage.dart` uses `_isSubscribed` flag and a reusable `_paywallCard()` widget to gate premium content. Non-subscribers see a locked card with "Subscribe Now" CTA linking to plan selection.

---

## 12. Real-Time Data Pipeline

```
AngelOne Broker API
  │
  ▼
ccxt-india (Socket.IO client)
  │  Subscribes to: NIFTY, BANKNIFTY, all Nifty 50 stocks
  │  Maintains in-memory LTP cache
  │
  ├──► WebSocket Server (:5500)
  │      │
  │      ├── /ws/indices → Broadcasts every 5s to Flutter/React clients
  │      ├── /ltp → Real-time LTP via Socket.IO
  │      ├── /ws/intraday_5m_priceaction → 5-min candles every 30s
  │      └── /ws/option-pulse → Option chain data
  │
  └──► TidiStock Backend (:3000)
         │  ccxtIndia.service.ts connects via Socket.IO
         │  Maintains local LTP cache
         │  REST fallback when WS disconnected
         │
         └── Broadcasts to its own WebSocket clients
```

---

## 13. Cron Jobs & Scheduled Tasks

### TidiStock Backend

| Job | Schedule | Purpose |
|-----|----------|---------|
| Expire subscriptions | Daily | Disable expired subscriptions |
| Expiry reminders | Daily | Push notification before expiry |
| Pre-market data | 7 AM IST daily | Fetch pre-market summary |
| Market data cache | Hourly | Refresh stock analysis cache |
| NSE data fetch | Intraday | Refresh index data |
| Fundamentals refresh | Weekly | PE, PB, EPS from Yahoo Finance |
| Daily price append | EOD | Append OHLCV to history |
| IPO sync | Every 6 hours | Sync from external API |
| FII/DII sync | Daily | Sync institutional flows |
| GMP scrape | Every 4 hours | Scrape IPO GMP from ipowatch.in |
| Health check | Periodic | Ping /health endpoint |

### ccxt-india

- Token expiry checks (per-broker, various intervals)
- Symbol master refresh (daily)
- Order status polling (for pending orders)

---

## 14. Mobile vs Web Differences

### Feature Comparison

| Feature | Mobile (TidiStock) | Web (AlphaQuark) |
|---------|-------------------|-----------------|
| **Auth** | Phone OTP | Firebase (Google/email) |
| **Database** | PostgreSQL (own) | MongoDB (shared AQ) |
| **Broker count** | Subset (via AQ gateway) | 14 brokers (full) |
| **Publisher SDK** | Zerodha guarded Kite Publisher implemented behind a release flag; API execution remains for other brokers | Zerodha Kite, Fyers publisher popups |
| **EDIS/DDPI** | Implemented — live-check/in-app brokers authorize before dispatch; portal brokers submit SELLs first, then open broker-specific manual recovery on an all-zero-fill refusal | Same optimistic portal recovery and full TPIN/DDPI flow |
| **Rebalance UI** | 3-step linear flow | Modal-based (UpdateRebalanceModal) |
| **Holdings cross-ref** | `finalQty = min(model, broker)` | Same logic, more advanced display |
| **DummyBroker** | Editable quantities, manual confirm | Same concept, different UI |
| **Push notifications** | FCM delivery plus durable inbox, unread badge and generic-push inbox routing | FCM + email + WhatsApp |
| **Admin dashboard** | In-app (limited) | Full web admin panel |
| **Advisory** | Subscription-gated list view | Cart-based selection + execution |
| **Charting** | FL Charts (Flutter) | Chart.js + Recharts |
| **Payment** | Razorpay only | Razorpay + PayU + Cashfree |
| **KYC** | PAN collection dialog | Full Digio e-signature |
| **Courses** | Register + pay | Not present (web-specific: webinars, research reports) |

### Model Portfolio Trading Differences

| Aspect | Mobile | Web |
|--------|--------|-----|
| **Entry point** | PortfolioSummaryCard on Market tab | ModalPFCard in LivePortfolioSection |
| **Preference selection** | Bottom sheet (full vs 2% threshold) | Inline in UpdateRebalanceModal |
| **Current holdings** | Dedicated page (Step 2) | Section within modal |
| **Rebalance review** | Dedicated page (Step 3) | Section within modal |
| **Order execution** | API call; always-guarded SDK Publisher for Zerodha | API call OR Publisher SDK popup |
| **Status tracking** | Canonical deployment/Repair decision with poll refresh | Canonical deployment/Repair decision with poll refresh |
| **Broker selection** | Full-screen BrokerSelectionPage | AllBrokerList modal |
| **Investment modify** | InvestmentModal (bottom sheet) | ModifyInvestmentModal (dialog) |

### UX Flow Comparison

**Mobile (3-step linear navigation)**:
```
Market Tab → Portfolio Card → "Rebalance"
  → Step 1: Preference selection (bottom sheet)
  → Step 2: Current holdings page (with back button)
  → Step 3: Rebalance review page (execute button)
  → Back to portfolio card (status updated)
```

**Web (modal-based single-page)**:
```
Dashboard → Model PF Card → "Rebalance"
  → UpdateRebalanceModal opens
    → Shows preference, holdings, orders all in one modal
    → Tabs/sections for different stages
    → Execute via API or Publisher SDK
  → MPStatusModal for async tracking
  → Modal closes, card refreshes
```

**Key logic differences**:
1. Flutter uses the guarded **Zerodha Kite Publisher** workflow through aq_mobile_sdk. It preserves the calculate-returned uniqueId/planId/version/hash, prepares without dispatch authority, requires a fresh customer tap and atomic exact-leg grant for every SELL/BUY batch, waits for exact tagged sell fills, refreshes live buying power, and then offers the BUY batch. A verified settlement shortfall is explained and may be knowingly continued so rejected quantities can be repaired later. Fyers remains on the existing native/API lane.
2. Mobile and web both implement **EDIS/DDPI authorization** for delivery SELLs. Zerodha, Angel One and Dhan use current status plus in-app authorization; Fyers uses its in-app flow when today's flag is absent. Upstox, ICICI Direct, Kotak, HDFC, IIFL, Motilal, Groww, Axis and AliceBlue are optimistic portal brokers: SELLs are attempted first, an all-zero-fill generic refusal opens broker-specific manual instructions, and dependent BUYs remain visibly `NOT_ATTEMPTED`. Confirmation persists today's authorization and returns to a fresh protected review; it does not replay a consumed plan.
3. Web supports **multi-broker simultaneous view** (aggregated holdings across brokers). Mobile shows one broker at a time.
4. Core rebalance calculation and quantities are server-authoritative through
   ccxt-india `/rebalance/calculate`; mobile does not recalculate or remove
   canonical SELL legs using cached device holdings.

---

## 15. Related Architecture Documents

| Document | Scope |
|----------|-------|
| `docs/MODEL_PORTFOLIO_MOBILE_ARCHITECTURE.md` | Detailed mobile rebalance flow, per-broker isolation, API contracts |
| `docs/BROKER_TRADING_ARCHITECTURE.md` | Broker authentication, trading flow, credential management |
| `prod-alphaquark-github/docs/MODEL_PORTFOLIO_ARCHITECTURE.md` | Web model portfolio flow (40+ pages) |
| `prod-alphaquark-github/docs/BROKER_CONNECTION_ARCHITECTURE.md` | Web broker connection flow (40+ pages) |
| `prod-alphaquark-github/docs/TRADE_RECOMMENDATION_ARCHITECTURE.md` | Stock recommendation system |
| `prod-alphaquark-github/docs/DERIVATIVES_BASKET_ARCHITECTURE.md` | F&O basket trading |
| `ccxt-india/API_DOCUMENTATION.md` | Full ccxt-india API reference |
| `ccxt-india/CLAUDE.md` | ccxt-india architecture guide |
| `prod-alphaquark-github/docs/REBALANCE_PLAN_FREEZE_PLAN.md` | Rebalance plan freeze design (web's original implementation, mirrored on mobile — see `docs/MODEL_PORTFOLIO_MOBILE_ARCHITECTURE.md` §9) |

---

## 16. Parked Gaps

Deliberately-scoped-out items surfaced while implementing the 2026-07-24 changes above.
Recorded here rather than silently left undocumented, per the doc-maintenance rules in
`CLAUDE.md`.

| Gap | Why it's parked | Where it would land |
|-----|------------------|----------------------|
| `suggestDomain()` typo-nudge not wired to a UI | The validator (`lib/utils/email_validation.dart`) exposes `suggestDomain()` (ported from `emailValidation.js`) but `welcomeScreen.dart` doesn't yet render a "Did you mean foo@gmail.com?" suggestion chip — only hard validation (regex + whitespace) is wired in. Non-blocking cosmetic follow-up. | `lib/screens/welcomeScreen.dart` |
| Apple relay "link your real email" flow | The backend OTP endpoints (`POST /api/auth/apple/request-email-otp` + `verify-email-otp`) exist and work (verified against aq_backend_github source), but this app has no Settings/Account screen to host the entry point or the OTP-entry UI (Alphab2bapp's `AccountSettingsScreen` → `EmailScreenAppleLogin` has no equivalent here). Building one is a real feature addition, not a quick wire-up — bounded out of this change. Today, `isAppleRelayEmail()` only logs a debug warning. | New screen (doesn't exist yet) + `lib/screens/welcomeScreen.dart` |
| `get-repair` not sending a fresh broker token | ccxt's `POST /rebalance/get-repair` optionally reads `accessToken`/`jwtToken` from the request (`extract_auth_params`) and hands it to the always-on `_filter_already_filled_legs` so its live order-book read works when the DB-stored token has gone stale (the "F6 salvage", P3.0). This app sends only `{userEmail, modelName, advisor, userBroker}`, so `_fresh_token` is `None` — explicitly supported server-side ("None keeps today's behavior (cron_repair_nudge etc. pass nothing)"), and identical to the cron path, so **not a regression**. But it is weaker than the web FE: if the stored token is expired, the filter can't confirm what already filled and repair may re-offer a filled leg (double-buy risk on a money path). Closing it means pulling the right `connected_brokers[]` entry's token (per-broker shapes + decryption) into `_fetchRepairTrades`, which is more than a parameter pass — scoped out rather than done hastily on a money path. | `lib/service/AqApiService.dart` (`getRepairTrades`), `ModelPortfolioDetailPage._fetchRepairTrades`, `ModelPortfolioListPage` |
| CashFree eNACH | Tenant (`tidi`) bills via RazorPay, not CashFree — no eNACH surface applies to this app. Parked deliberately, not a gap to close. | N/A |
| GTT (Good-Till-Triggered orders) | No mobile GTT surface exists yet (web-only today, see `prod-alphaquark-github/docs/GTT_ARCHITECTURE.md`). Parked deliberately — no customer-facing gap reported. | Would land in `lib/components/home/portfolio/` if built |
| Deep links | Mobile does not yet consume the web's deep-link tap-to-execute rebalance / broker-reauth surfaces (`prod-alphaquark-github/docs/MODEL_PORTFOLIO_ARCHITECTURE.md` "Deep-Link Execute"). Parked deliberately — mobile has its own native push/FCM deep-linking (§10) for a different purpose (app-open routing, not trade execution). | Would land in `lib/main.dart` (route handling) + a new API client method if built |

*Parked 2026-07-24 — revisit if/when a follow-up session has capacity or a customer-visible need arises.*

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
| 2026-11-01 | Update gate actually blocks: below `minAppVersion*` the splash is replaced by a non-poppable `ForceUpdateScreen`; a stale `latest*` no longer hides the floor (`UpdateCheckService.decide`). | `lib/components/login/splash.dart`, `lib/service/UpdateCheckService.dart`, `lib/widgets/force_update_screen.dart`, `test/update_gate_test.dart` |

---

## 2026-12-20 — TIDI Wealth Phase 1 + Phase 2 Mobile Upgrades

- **Server-Driven Config & Bilingual State (`lib/service/AppConfigService.dart`):**
  Fetches `GET /api/app-config`, `GET /api/briefing/latest`, `GET /api/insight-cards/latest`,
  `GET /api/fundamental-scans`, `GET /api/widget/morning-pulse`, and posts `POST /api/user/attribution`
  using the user's existing Bearer token (zero embedded secrets). Persists config and EN/KN
  (`languageNotifier`) preference in Hive box `tidi_app_config_v1` with safe defaults matching
  current Home behavior when offline or before backend routes are deployed. All JSON responses
  are explicitly UTF-8 decoded via `utf8.decode(resp.bodyBytes)` to preserve Kannada text.
- **Server-Driven Home & SEBI Compliance (`MarketPage.dart`, `SebiComplianceFooter.dart`):**
  Renders clickable remote banners (falling back to bundled `assets/images/tidi_banner1..3.png`),
  orders sections from `homeSections`, pins blurred-preview teasers for Model Portfolios & Stock
  Recommendations near the top, hides `IPO` / top Strategy Builder when disabled by server config,
  adds a compact EN/KN toggle, Morning Briefing card, Fundamental Scans entry card, and renders a
  persistent SEBI RA compliance footer across Home, Advisory, Academy, and Fundamental Scans.
- **Floating Audio Mini-Player & Entitlement (`BriefingAudioController.dart`, `FloatingAudioMiniPlayer.dart`):**
  Uses `just_audio` + `audio_service` + `audio_session` (`MainActivity` extends `AudioServiceActivity`;
  iOS adds `UIBackgroundModes: audio`) mounted persistently inside `HomeScreen` above the bottom bar.
  Enforces the server-driven 3-day free -> 30-second preview cutoff for non-subscribers (`evaluateBriefingAccess`
  and `shouldTriggerPreviewCutoff`) and triggers `showSubscriptionBottomCurtain` when the cutoff fires.
- **Promo Overlays & Shareable Insight Cards (`PromoOverlaySheet.dart`, `ShareInsightCardSheet.dart`):**
  Frequency-capped (`frequencyHours`) and dismissible promo sheets route directly to Subscription
  (with prefilled coupon redemption), Academy, Workshop, Fundamental Scans, or Model Portfolios.
  Insight cards sanitize any flagged or target/SL-leaking paid picks (`ShareInsightCardHelper.sanitizeCardForSharing`),
  embed a `qr_flutter` UTM/referral QR code + RA disclaimer, render via `RepaintBoundary` PNG, and share via `share_plus`.
- **Morning Pulse Home Widget (`HomeWidgetService.dart`, `TidiMorningPulseWidgetProvider.kt`, `AppDelegate.swift`):**
  Syncs localized title/subtitle/Nifty mood and `tidiwealth://morning-pulse/play` deep link to Android
  `SharedPreferences` (`TidiMorningPulseWidgetPrefs`) + `AppWidgetProvider` and iOS App Group `UserDefaults`
  + `WidgetKit` reload. Tapping Play launches `BriefingAudioController.playLatestBriefing()`.
- **Picture-in-Picture Video (`PipVideoPlayerScreen.dart`, `AcademyPage.dart`):**
  `video_player` backed explainer screen with Android `enterPictureInPictureMode` (`supportsPictureInPicture="true"`)
  and iOS `AVPlayerViewController` PiP playback via `com.tidi.tidistockmobileapp/pip`.
- **Native Fundamental Scans (`FundamentalScansScreen.dart`, `ScreenersScreen.dart`):**
  Displays Manoj's 6 core scans (2 Free + 4 Pro blurred/locked for non-subscribers) with Bank/NBFC
  criteria badges, qualification rationale, key risks, data-as-of date, and SEBI disclaimer.

