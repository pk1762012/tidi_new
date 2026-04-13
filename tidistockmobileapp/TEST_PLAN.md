# TidiStock — Comprehensive Test Plan

> **Last Updated:** 2026-03-30
> **App URL (Web):** `https://www.tidiwealth.in` (Flutter Web — deployed on `ssh host:frontend/tidi`)
> **Backend API:** `https://api.growscan.in/tidistock/api/*`
> **Market Data API:** `https://ai.growscan.in/`
> **AQ Backend:** `https://server.alphaquark.in/`
> **CCXT Gateway:** `https://ccxtprod.alphaquark.in/`

---

## How to Use This Document

1. **Before every release** → Run the [Pre-Release Checklist](#pre-release-checklist-15-min)
2. **Quick sanity check** → Run the [Smoke Test](#smoke-test-5-min)
3. **Full regression** → Work through modules in P0 → P1 → P2 order
4. **Automated gstack tests** → Run `bash test/tidi-qa.sh` (see [Automated Test Scripts](#automated-test-scripts))
5. **Backend API tests** → Run `bash test/api-qa.sh` (see [Backend API Tests](#module-14-backend-api-validation))
6. **Mark results** → Use ✅ Pass, ❌ Fail, ⏭️ Skipped, 🔄 Blocked

### Testing via Flutter Web (gstack + Playwright)

Since this is a Flutter app deployed as a web app, all screens can be tested via gstack/Playwright against the web build at `https://www.tidiwealth.in`. The gstack browse tool navigates the Flutter web app exactly like a mobile user would — all routes, modals, and interactions are testable.

---

## Test Credentials

| Role | Phone/Email | Password | Notes |
|------|-------------|----------|-------|
| Regular User | _(fill in)_ | _(OTP-based)_ | Has active subscription, broker connected |
| New User | _(fill in)_ | _(OTP-based)_ | No subscription, no broker |
| Admin | _(fill in)_ | _(fill in)_ | Admin login via POST /api/admin/login |
| Social Login User | _(fill in)_ | — | Google/Apple sign-in test |

**Test Broker Credentials:**

| Broker | Client ID | Auth Type | Notes |
|--------|-----------|-----------|-------|
| Zerodha | _(fill in)_ | OAuth + TOTP | Kite redirect |
| Angel One | _(fill in)_ | OAuth + TOTP | SmartAPI redirect |
| Dhan | _(fill in)_ | Client ID + Token | Direct credential |
| Upstox | _(fill in)_ | OAuth + TOTP/SMS | Hybrid (API Key + OAuth) |
| Fyers | _(fill in)_ | OAuth + TOTP/SMS | Hybrid (App ID + OAuth) |
| Kotak | _(fill in)_ | Direct credential | 6-field entry, MPIN + TOTP |
| DummyBroker | — | No auth | "Continue without broker" |

---

## Smoke Test (5 min)

Run this after every deployment. If any item fails, **stop and report**.

| # | Check | Steps | Pass? |
|---|-------|-------|-------|
| 1 | Web app loads | Visit `https://www.tidiwealth.in` → splash screen → welcome/login page renders | ☐ |
| 2 | Login works | Enter valid phone → receive OTP → verify → reach home screen | ☐ |
| 3 | Market tab loads | Bottom nav → Market → index data (Nifty/Sensex) visible | ☐ |
| 4 | Advisory tab loads | Bottom nav → Advisory → stock recommendations or portfolio cards visible | ☐ |
| 5 | Profile loads | Bottom nav → Profile → user info displayed | ☐ |
| 6 | API health | `curl https://api.growscan.in/tidistock/api/branch` → 200 response | ☐ |
| 7 | Market data API | `curl https://api.growscan.in/tidistock/api/index/quote/NIFTY%2050` → valid JSON | ☐ |
| 8 | No console errors | Open DevTools Console → navigate 3-4 tabs → no red errors | ☐ |

---

## Pre-Release Checklist (15 min)

Run all smoke tests above, then these additional checks:

| # | Check | Steps | Pass? |
|---|-------|-------|-------|
| 9 | Social login (Google) | Click Google sign-in → authenticate → account linked | ☐ |
| 10 | Subscription plans load | Profile → Subscription Plans → plans listed with prices | ☐ |
| 11 | Razorpay payment starts | Select plan → click Subscribe → Razorpay modal opens | ☐ |
| 12 | Broker connection flow | Portfolio → Connect Broker → broker list appears | ☐ |
| 13 | Stock search | Market tab → search → type stock name → results appear | ☐ |
| 14 | IPO data loads | Market → IPO → IPO list with GMP data displayed | ☐ |
| 15 | News feed loads | News tab → articles displayed | ☐ |
| 16 | Model portfolio list | Advisory → Model Portfolios → strategies listed | ☐ |
| 17 | Logout works | Profile → Logout → returns to welcome screen → can't access home | ☐ |

---

## Priority Legend

| Priority | Label | Meaning | When to Test |
|----------|-------|---------|-------------|
| **P0** | CRITICAL | Revenue/security impacting | **Every release** — blocks deployment |
| **P1** | HIGH | Core user flow broken | **Every release** — should not ship broken |
| **P2** | MEDIUM | Degraded experience | **Weekly** or before major releases |
| **P3** | LOW | Cosmetic/minor | **Monthly** or when time permits |

---

## Module 1: Authentication & Session Management

**What to test:** Phone OTP login, social login (Google/Apple), session management, admin login
**Backend routes:** `POST /user/create`, `GET /user/login/:phone`, `GET /user/verify/:userName/:otp`, `POST /auth/social/lookup`, `POST /auth/social/complete`, `POST /admin/login`
**Screens:** `welcomeScreen.dart`, `splash.dart`

### P0 — Must pass every release

| # | Test | Steps | Expected | Result |
|---|------|-------|----------|--------|
| 1.1 | Phone login — new user | 1. Open app 2. Enter new phone number 3. Submit | OTP sent via MessageCentral, user created in DB | ☐ |
| 1.2 | Phone login — OTP verify | 1. Enter received OTP 2. Submit | Verified, JWT issued, home screen loads | ☐ |
| 1.3 | Phone login — existing user | 1. Enter registered phone 2. Verify OTP | Logged in, existing profile loaded | ☐ |
| 1.4 | Invalid OTP | 1. Enter wrong OTP 2. Submit | Error message shown, stays on OTP screen | ☐ |
| 1.5 | Token stored securely | 1. Login 2. Check FlutterSecureStorage | JWT stored via flutter_secure_storage, not plaintext | ☐ |
| 1.6 | Protected route redirect | 1. Clear session 2. Try accessing home | Redirected to welcome/login screen | ☐ |

### P1 — Core flow

| # | Test | Steps | Expected | Result |
|---|------|-------|----------|--------|
| 1.7 | Google social login | 1. Click Google sign-in 2. Complete Google OAuth | Account linked, JWT issued, home loads | ☐ |
| 1.8 | Apple social login (iOS) | 1. Click Apple sign-in 2. Complete Apple flow | Account linked, JWT issued | ☐ |
| 1.9 | Social login — existing phone | 1. Social login with email tied to existing phone account | Accounts merged correctly | ☐ |
| 1.10 | Resend OTP | 1. On OTP screen 2. Click Resend | New OTP sent, timer resets | ☐ |
| 1.11 | Admin login | 1. POST `/api/admin/login` with admin credentials | Admin JWT issued | ☐ |
| 1.12 | Session expiry | 1. Login 2. Wait for JWT to expire 3. Try API action | Re-login prompted or token refresh attempted | ☐ |
| 1.13 | Logout flow | 1. Profile → Logout | Session cleared, secure storage wiped, back to welcome | ☐ |
| 1.14 | User validate endpoint | `GET /api/user/validate/:phone` | Returns whether user exists (used before login) | ☐ |

### P2 — Edge cases

| # | Test | Steps | Expected | Result |
|---|------|-------|----------|--------|
| 1.15 | Phone format validation | Enter phone with country code, spaces, special chars | Properly sanitized or rejected with clear error | ☐ |
| 1.16 | Network error during login | Toggle airplane mode mid-OTP verify | Retry with exponential backoff (500ms, 1s, 2s) | ☐ |
| 1.17 | Concurrent sessions | Login on two devices with same phone | Both work, or newer session invalidates older | ☐ |

---

## Module 2: Market Data & Indices

**What to test:** Index quotes, stock search, stock analysis, pre-market data, news
**Backend routes:** `GET /index/quote/:symbol`, `GET /stock/:query`, `GET /etf/:query`, `GET /stock_analysis/:symbol`, `GET /nifty_50_stock_analysis`, `GET /pre_market_summary`, `GET /news`
**Screens:** `MarketPage.dart`, `MarketIndexBar.dart`, `MarketDataWidget.dart`, `StockAnalysisScreen.dart`, `StockDetailsScreen.dart`, `NewsScreen.dart`

### P0

| # | Test | Steps | Expected | Result |
|---|------|-------|----------|--------|
| 2.1 | Index quotes load | 1. Navigate to Market tab | Nifty 50, Sensex, Bank Nifty quotes shown with price + change | ☐ |
| 2.2 | Stock search | 1. Use search 2. Type "RELIANCE" | Search results appear with correct symbols | ☐ |
| 2.3 | Stock analysis | 1. Click on a stock 2. View analysis | RSI, moving averages, technical indicators displayed | ☐ |

### P1

| # | Test | Steps | Expected | Result |
|---|------|-------|----------|--------|
| 2.4 | ETF search | Search for ETF name | ETF results with correct price data | ☐ |
| 2.5 | Pre-market data | Before market open → view pre-market | Pre-market summary with gainers/losers | ☐ |
| 2.6 | News feed | Navigate to news section | RSS news articles loaded, clickable | ☐ |
| 2.7 | TradingView chart | Click stock → view chart | TradingView widget renders correctly | ☐ |
| 2.8 | Market holidays | `GET /api/market/holiday` | Holiday list returned | ☐ |
| 2.9 | Nifty 50 analysis | Navigate to Nifty 50 analysis | All 50 stocks with analysis data | ☐ |
| 2.10 | Index quote caching | Fetch same index twice in 30s | Second response from cache (30s TTL) | ☐ |

### P2

| # | Test | Steps | Expected | Result |
|---|------|-------|----------|--------|
| 2.11 | Stock chart interactivity | Zoom, pan, change timeframe on chart | Chart responds correctly | ☐ |
| 2.12 | FII/DII data | View FII/DII section | FII/DII buy/sell data displayed | ☐ |
| 2.13 | Financial calculators | Open SIP/CAGR/Lumpsum calculators | Calculate returns correctly | ☐ |
| 2.14 | Option chain | View option chain for an index | Strikes, OI, PCR displayed correctly | ☐ |
| 2.15 | Option pulse | View option pulse page | OI/volume data displayed | ☐ |
| 2.16 | Stock screener | Run screener with filters | Filtered stocks displayed | ☐ |
| 2.17 | Stock scanner | Run stock scanner | Scanner results with technical signals | ☐ |

---

## Module 3: IPO Data

**What to test:** IPO listings, GMP data, IPO details
**Backend routes:** `GET /ipo`, `GET /ipo/gmp`
**Screens:** `IpoListingPage.dart`

### P1

| # | Test | Steps | Expected | Result |
|---|------|-------|----------|--------|
| 3.1 | IPO list loads | Navigate to IPO section | Active/upcoming IPOs listed | ☐ |
| 3.2 | IPO GMP data | View IPO with GMP | Grey market premium shown | ☐ |
| 3.3 | IPO details | Click on an IPO | Issue size, dates, lot size, price band displayed | ☐ |
| 3.4 | IPO caching | Fetch IPO data twice in 4h | Second response from cache (4h TTL) | ☐ |

---

## Module 4: Payment & Subscription

**What to test:** Razorpay payment, subscription plans, wallet (coins), course purchase
**Backend routes:** `POST /user/create_subscription_order/:type`, `POST /user/get_subscription_transactions`, `POST /webhook/razorpay`, `POST /subscribe`, `POST /user/model-portfolio/create-order`, `POST /user/model-portfolio/verify-payment`
**Screens:** `SubscriptionPlanScreen.dart`, `SubscriptionTransactionsScreen.dart`, `PaymentSuccess.dart`, `RazorPayService.dart`

### P0 — Revenue critical

| # | Test | Steps | Expected | Result |
|---|------|-------|----------|--------|
| 4.1 | Subscription plans load | Profile → Subscription Plans | All plans with correct prices displayed | ☐ |
| 4.2 | Razorpay order creation | Select plan → click Subscribe | Razorpay order created (POST create_subscription_order) | ☐ |
| 4.3 | Razorpay payment complete | Complete Razorpay payment flow | Payment success → subscription activated | ☐ |
| 4.4 | Razorpay payment failure | Cancel mid-payment | Error handled, user can retry | ☐ |
| 4.5 | Webhook processing | Complete payment → check subscription status | Razorpay webhook → subscription marked active in DB | ☐ |
| 4.6 | Double-click prevention | Click Subscribe rapidly | Only ONE order created | ☐ |

### P1

| # | Test | Steps | Expected | Result |
|---|------|-------|----------|--------|
| 4.7 | Subscription transactions | View subscription history | Past transactions listed with dates, amounts | ☐ |
| 4.8 | Model portfolio payment | Subscribe to paid MP → Razorpay → complete | MP order created, payment verified, subscription active | ☐ |
| 4.9 | Free MP subscription | Subscribe to free model portfolio | Instant activation, no payment required | ☐ |
| 4.10 | MP subscription status | Check subscription status after payment | `GET /model-portfolio/subscription-status/:planId` returns active | ☐ |
| 4.11 | Course order | Purchase a course → complete payment | Course unlocked | ☐ |
| 4.12 | Wallet transactions | View coin/wallet transactions | Transaction history displayed | ☐ |
| 4.13 | Payment success page | Complete any payment | PaymentSuccess screen renders with confirmation | ☐ |

---

## Module 5: Broker Connection

**What to test:** Broker selection, OAuth/credential auth, multi-broker management, DummyBroker
**Screens:** `BrokerSelectionPage.dart`, `BrokerAuthPage.dart`, `BrokerCredentialPage.dart`, `ManageBrokersPage.dart`, `DummyBrokerConfirmationPage.dart`
**Services:** `BrokerSessionService.dart`, `MultiBrokerService.dart`, `BrokerCryptoService.dart`

### P0 — Must test at least one broker

| # | Test | Steps | Expected | Result |
|---|------|-------|----------|--------|
| 5.1 | Broker list display | Navigate to Portfolio → Connect Broker | All supported brokers listed with logos | ☐ |
| 5.2 | Zerodha OAuth | Click Zerodha → WebView opens → Kite login → TOTP → callback | Token received, status "Connected" | ☐ |
| 5.3 | DummyBroker flow | Click "Continue without broker" | DummyBroker confirmation page → proceed to manual execution | ☐ |
| 5.4 | Broker token storage | Connect broker → check stored credentials | Credentials encrypted via BrokerCryptoService | ☐ |
| 5.5 | Token expiry detection | Connected broker → let token expire → try trading | Expiry detected, reconnection prompted | ☐ |

### P1 — Other brokers (test at least 2)

| # | Test | Steps | Expected | Result |
|---|------|-------|----------|--------|
| 5.6 | Angel One OAuth + TOTP | Click Angel One → SmartAPI login → TOTP → callback | Connected | ☐ |
| 5.7 | Upstox OAuth | Enter API Key + Secret → OAuth redirect → callback | Connected | ☐ |
| 5.8 | Fyers OAuth | Enter App ID + Secret → OAuth redirect → callback | Connected | ☐ |
| 5.9 | Dhan direct | Enter Client ID + Access Token directly | Connected | ☐ |
| 5.10 | Kotak direct | Enter all 6 fields (UCC, Consumer Key/Secret, Mobile, MPIN, TOTP) | Connected | ☐ |
| 5.11 | Broker disconnection | Manage Brokers → Disconnect → confirm | Status updated, credentials cleared | ☐ |
| 5.12 | Multi-broker setup | Connect Broker A then Broker B | Both show connected, can switch between | ☐ |
| 5.13 | Broker reconnection | Expired broker → Click Reconnect → re-auth | New token stored | ☐ |
| 5.14 | WebView redirect handling | During OAuth, WebView captures redirect URL correctly | Token extracted from callback URL | ☐ |

### P2 — Additional brokers

| # | Test | Steps | Expected | Result |
|---|------|-------|----------|--------|
| 5.15 | ICICI Direct | OAuth flow | ☐ |
| 5.16 | HDFC Securities | OAuth flow | ☐ |
| 5.17 | Alice Blue | OAuth flow | ☐ |
| 5.18 | Motilal Oswal | OAuth flow | ☐ |
| 5.19 | IIFL | Direct credential flow | ☐ |
| 5.20 | Groww | OAuth PKCE flow | ☐ |
| 5.21 | Axis | SSO OAuth flow | ☐ |

---

## Module 6: Model Portfolio & Rebalance

**What to test:** Portfolio listing, subscription, rebalance (3-step mobile flow), execution, holdings verification
**Backend routes (AQ):** `/rebalance/calculate`, `/rebalance/update/subscriber-execution`, `/rebalance/user-portfolio/latest`, `/rebalance/add-user/status-check-queue`
**Screens:** `ModelPortfolioListPage.dart`, `ModelPortfolioDetailPage.dart`, `RebalanceReviewPage.dart`, `OrderReviewPage.dart`, `ExecutionStatusPage.dart`, `InvestedPortfoliosPage.dart`, `PortfolioHoldingsPage.dart`, `RebalanceHistoryPage.dart`, `RebalanceNotificationScreen.dart`
**Services:** `OrderExecutionService.dart`, `RebalanceStatusService.dart`

### P0 — Core revenue flow

| # | Test | Steps | Expected | Result |
|---|------|-------|----------|--------|
| 6.1 | Model portfolio list | Navigate to MP section | All strategies listed with CAGR, description | ☐ |
| 6.2 | Subscribe to portfolio | Select MP → Subscribe (payment or free) | Subscription recorded, portfolio appears in "Invested" | ☐ |
| 6.3 | Rebalance Step 1: Accept | View rebalance notification → tap Accept | POST /rebalance/calculate → buy/sell orders returned | ☐ |
| 6.4 | Rebalance Step 2: Review | Review page shows all orders | Buy/sell/hold breakdown with quantities, prices | ☐ |
| 6.5 | Rebalance Step 3: Execute | Confirm execution → orders placed | Orders sent to broker, execution status updated | ☐ |
| 6.6 | Post-execution DB verification | After execute → check API | `user-portfolio/latest` shows updated holdings, status = "executed" | ☐ |

### P1

| # | Test | Steps | Expected | Result |
|---|------|-------|----------|--------|
| 6.7 | Portfolio details page | Click invested portfolio → view details | Holdings, allocation, performance displayed | ☐ |
| 6.8 | Rebalance error — subscription amount not set | Trigger rebalance without subscription amount | Error: "subscription amount not set" (not "already aligned") | ☐ |
| 6.9 | Rebalance error — low balance | Trigger with insufficient balance | Error: "low allowed balance" | ☐ |
| 6.10 | Rebalance error — session expired | Trigger with expired broker token | Error: "session expired" → reconnect prompt | ☐ |
| 6.11 | Partial execution | Some orders fail, some succeed | Status = "partial" (not "executed"), Retry button shown | ☐ |
| 6.12 | All orders fail | 0 succeeded | Status stays "toExecute" (NOT "partial") | ☐ |
| 6.13 | Already aligned | Portfolio matches target allocation | "Already aligned" message, no trades needed | ☐ |
| 6.14 | Investment modal | Modify investment amount | InvestmentModal → amount updated, recalculated | ☐ |
| 6.15 | Broker change during rebalance | Switch broker mid-flow | Per-broker execution isolation maintained | ☐ |
| 6.16 | MP status modal | View execution status details | MPStatusModal shows per-stock execution results | ☐ |
| 6.17 | Rebalance history | View historical rebalances | RebalanceHistoryPage shows past rebalances with dates | ☐ |
| 6.18 | Pending orders | View orders in progress | PendingOrdersPage shows pending broker orders | ☐ |
| 6.19 | Portfolio summary card | View summary card on home | PortfolioSummaryCard shows total value, P&L | ☐ |
| 6.20 | Review broker records | After execution → review broker response | ReviewBrokerRecordsSheet shows raw broker responses | ☐ |

### P2

| # | Test | Steps | Expected | Result |
|---|------|-------|----------|--------|
| 6.21 | Rebalance notification (push) | Admin triggers rebalance → user gets FCM push | Notification received, tapping opens rebalance flow | ☐ |
| 6.22 | Multiple MP subscriptions | Subscribe to 2+ portfolios | Each maintains separate execution state | ☐ |
| 6.23 | Investment plan sheet | Open InvestInPlanSheet | Investment amount options displayed correctly | ☐ |
| 6.24 | Current holdings preview | View current holdings before rebalance | CurrentHoldingsPreviewPage shows broker holdings | ☐ |
| 6.25 | Broker holdings cards | View holdings per broker | BrokerHoldingsCards show per-broker breakdown | ☐ |

---

## Module 7: Stock Advisory & Recommendations

**What to test:** Stock recommendations, portfolio history, trade execution
**Backend routes:** `POST /admin/stock/recommend/get`, `GET /stock/recommend/live` (SSE), `GET /portfolio`
**Screens:** `StockRecommendationPage.dart`, `StockRecommendationScreen.dart`, `StockPortfolioPage.dart`, `PortfolioHistoryPage.dart`

### P1

| # | Test | Steps | Expected | Result |
|---|------|-------|----------|--------|
| 7.1 | Recommendation list | Advisory → Stock Recommendations | Pending buy/sell recommendations loaded | ☐ |
| 7.2 | Recommendation card details | View individual card | Symbol, BUY/SELL, target price, quantity, LTP | ☐ |
| 7.3 | Live recommendation updates | SSE endpoint → new reco arrives | Card appears without page refresh | ☐ |
| 7.4 | Stock portfolio view | Advisory → Portfolio | Current portfolio holdings with P&L | ☐ |
| 7.5 | Portfolio history | View portfolio history | Historical trades with dates, P&L | ☐ |
| 7.6 | PAN collection dialog | First trade → PAN not set | PAN collection dialog prompts user | ☐ |
| 7.7 | Empty state | No pending recommendations | Empty state message displayed | ☐ |

---

## Module 8: Academy & Workshops

**What to test:** Course listing, workshop registration
**Backend routes:** `GET /course`, `POST /workshop/register`, `GET /workshop/register`
**Screens:** `AcademyPage.dart`, `WorkshopPage.dart`, `QrImageWidget.dart`

### P1

| # | Test | Steps | Expected | Result |
|---|------|-------|----------|--------|
| 8.1 | Course catalog | Academy → view courses | Courses listed with titles, descriptions | ☐ |
| 8.2 | Workshop registration | Register for a workshop | Registration succeeds, confirmation shown | ☐ |
| 8.3 | Workshop QR code | After registration → view QR | QR image widget renders correctly | ☐ |
| 8.4 | Workshop status | Check registration status | `GET /workshop/register` returns status | ☐ |

---

## Module 9: Blog & Content

**What to test:** Blog listing, blog CRUD (admin), comments
**Backend routes:** `POST /blog/get`, `POST /blog`, `PATCH /blog/:id`, `DELETE /blog/:id`, `POST /blog/comment`, `POST /blog/comment/get`

### P2

| # | Test | Steps | Expected | Result |
|---|------|-------|----------|--------|
| 9.1 | Blog list | Navigate to blog section | Blog posts listed | ☐ |
| 9.2 | Blog comments | View blog → add comment | Comment posted, visible in list | ☐ |
| 9.3 | Admin — create blog | POST /blog with admin JWT | Blog created | ☐ |
| 9.4 | Admin — update blog | PATCH /blog/:id | Blog updated | ☐ |
| 9.5 | Admin — delete blog | DELETE /blog/:id | Blog removed | ☐ |
| 9.6 | Admin — delete comment | DELETE /blog/comment/admin/:id | Comment removed | ☐ |

---

## Module 10: User Profile & Settings

**What to test:** Profile view/edit, profile picture, PAN update, device details (FCM)
**Backend routes:** `GET /user`, `PATCH /user/update`, `PATCH /user/update_profile_picture`, `PATCH /user/update_pan`, `POST /user/update_device_details`, `DELETE /user`
**Screens:** `profilePage.dart`

### P1

| # | Test | Steps | Expected | Result |
|---|------|-------|----------|--------|
| 10.1 | View profile | Profile tab → view | Name, phone, email displayed correctly | ☐ |
| 10.2 | Update name | Edit name → Save | Name updated in UI and DB | ☐ |
| 10.3 | Update profile picture | Upload new photo | S3 upload, profile picture updated | ☐ |
| 10.4 | Update PAN | Enter PAN number → Save | PAN stored | ☐ |
| 10.5 | FCM token update | Login → device token registered | POST update_device_details sends FCM token | ☐ |
| 10.6 | Account deactivation | Profile → Delete Account → confirm | Account deactivated (DELETE /user) | ☐ |
| 10.7 | Profile validation | Enter invalid phone/email | Validation errors shown | ☐ |
| 10.8 | Support email | Tap support email link | Opens `support@tidiwealth.in` | ☐ |
| 10.9 | Website link | Tap website link | Opens `https://www.tidiwealth.in` | ☐ |

---

## Module 11: Demat Account

**What to test:** Demat enquiry submission, DDPI authorization
**Backend routes:** `POST /demat/addEnquiry`
**Screens:** `DdpiAuthPage.dart`

### P2

| # | Test | Steps | Expected | Result |
|---|------|-------|----------|--------|
| 11.1 | Demat enquiry form | Fill demat form → submit | Enquiry created (POST /demat/addEnquiry) | ☐ |
| 11.2 | DDPI auth flow | Broker needs DDPI → auth page opens | DdpiAuthPage renders, authorization flow works | ☐ |
| 11.3 | Form validation | Submit empty demat form | Validation errors shown | ☐ |

---

## Module 12: Real-Time / WebSocket

**What to test:** WebSocket connection for live prices, SSE for recommendations
**Services:** `LivePriceService.dart`, `intradayWebsocket.service.ts`, `optionWebsocket.service.ts`, `sse.service.ts`

### P0

| # | Test | Steps | Expected | Result |
|---|------|-------|----------|--------|
| 12.1 | WebSocket connects | Login → navigate to market page | WS connection to `wss://websocket.alphaquark.in/ws/indices` established | ☐ |
| 12.2 | Live index prices | View market during market hours | Nifty/Sensex prices update without refresh | ☐ |

### P1

| # | Test | Steps | Expected | Result |
|---|------|-------|----------|--------|
| 12.3 | LTP WebSocket | View holdings with broker | LTP updates via `wss://websocket.alphaquark.in/ltp` | ☐ |
| 12.4 | SSE recommendations | Stay on advisory page → admin sends reco | New recommendation appears via SSE (GET /stock/recommend/live) | ☐ |
| 12.5 | WS reconnection | Disconnect WiFi → reconnect | WebSocket reconnects, prices resume | ☐ |
| 12.6 | Option chain WebSocket | View option chain | Live OI/price updates for options | ☐ |

---

## Module 13: Push Notifications (FCM)

**What to test:** FCM token registration, push notification receipt, deep linking
**Widgets:** `FCMHandler.dart`

### P1

| # | Test | Steps | Expected | Result |
|---|------|-------|----------|--------|
| 13.1 | FCM token registration | Login → app registers with Firebase | Token sent to backend via POST update_device_details | ☐ |
| 13.2 | Push notification receipt | Admin sends notification → check device | Notification received (via Firebase Cloud Messaging) | ☐ |
| 13.3 | Notification tap → deep link | Tap notification for rebalance | Opens rebalance screen directly | ☐ |
| 13.4 | Topic subscription | Login → subscribe to Firebase topic | Subscribed to `prod_all` topic | ☐ |

---

## Module 14: Backend API Validation

**What to test:** Direct API endpoint correctness, request/response validation, error handling, caching
**These tests run via curl/scripts against `https://api.growscan.in/tidistock/api/*`**

### P0 — Auth API

| # | Test | Steps | Expected | Result |
|---|------|-------|----------|--------|
| 14.1 | User create | `POST /api/user/create` with valid phone | 200, user created, OTP triggered | ☐ |
| 14.2 | User login | `GET /api/user/login/:phone` | 200, OTP sent | ☐ |
| 14.3 | OTP verify | `GET /api/user/verify/:userName/:otp` | 200, JWT returned | ☐ |
| 14.4 | Invalid body (create) | `POST /api/user/create` with missing fields | 400, validation error from Joi | ☐ |
| 14.5 | Social lookup | `POST /api/auth/social/lookup` with Google token | Returns user if linked, or "not found" | ☐ |
| 14.6 | Social complete | `POST /api/auth/social/complete` with token + phone | Account linked, JWT returned | ☐ |
| 14.7 | Admin login | `POST /api/admin/login` with correct password | Admin JWT returned | ☐ |
| 14.8 | Admin login — wrong password | `POST /api/admin/login` with wrong password | 401, access denied | ☐ |

### P0 — Protected routes without auth

| # | Test | Steps | Expected | Result |
|---|------|-------|----------|--------|
| 14.9 | GET /api/user without JWT | Call without Authorization header | 401 Unauthorized | ☐ |
| 14.10 | Admin route without admin JWT | `POST /api/admin/get_users` with user JWT | 403 Forbidden | ☐ |
| 14.11 | Expired JWT | Call with expired token | 401, token expired error | ☐ |

### P1 — Market Data API

| # | Test | Steps | Expected | Result |
|---|------|-------|----------|--------|
| 14.12 | Index quote | `GET /api/index/quote/NIFTY%2050` | Valid JSON: price, change, pChange | ☐ |
| 14.13 | Stock search | `GET /api/stock/RELIANCE` | Array of matching stocks | ☐ |
| 14.14 | ETF search | `GET /api/etf/NIFTY` | Array of matching ETFs | ☐ |
| 14.15 | Stock analysis | `GET /api/stock_analysis/RELIANCE` | RSI, moving averages, technicals | ☐ |
| 14.16 | Nifty 50 analysis | `GET /api/nifty_50_stock_analysis` | 50 stocks with analysis | ☐ |
| 14.17 | News | `GET /api/news` | Array of news articles | ☐ |
| 14.18 | Pre-market summary | `GET /api/pre_market_summary` | Pre-market data | ☐ |
| 14.19 | IPO data | `GET /api/ipo` | IPO listings array | ☐ |
| 14.20 | IPO GMP | `GET /api/ipo/gmp` | GMP data | ☐ |
| 14.21 | Holiday list | `GET /api/market/holiday` | Holiday array | ☐ |
| 14.22 | Option chain | `GET /api/option-chain/NIFTY` | Option chain data | ☐ |
| 14.23 | Option PCR | `GET /api/option-chain/NIFTY/pcr` | Put-call ratio | ☐ |

### P1 — User API

| # | Test | Steps | Expected | Result |
|---|------|-------|----------|--------|
| 14.24 | Get user profile | `GET /api/user` with JWT | User profile JSON | ☐ |
| 14.25 | Update user | `PATCH /api/user/update` with valid body | Profile updated | ☐ |
| 14.26 | Update PAN | `PATCH /api/user/update_pan` with valid PAN | PAN stored | ☐ |
| 14.27 | Create subscription order | `POST /api/user/create_subscription_order/:type` | Razorpay order created | ☐ |
| 14.28 | MP subscription status | `GET /api/user/model-portfolio/subscription-status/:planId` | Status returned | ☐ |
| 14.29 | MP subscriptions list | `GET /api/user/model-portfolio/subscriptions` | All subscriptions for user | ☐ |
| 14.30 | Subscribe to MP | `POST /api/user/model-portfolio/subscribe` | Subscription created | ☐ |
| 14.31 | Strategy status | `GET /api/user/model-portfolio/strategy-status/:strategyId` | Strategy subscription status | ☐ |

### P1 — Stock Recommendation API

| # | Test | Steps | Expected | Result |
|---|------|-------|----------|--------|
| 14.32 | Get recommendations | `POST /api/admin/stock/recommend/get` | Array of recommendations | ☐ |
| 14.33 | SSE stream | `GET /api/stock/recommend/live` with JWT | SSE connection established, events received | ☐ |
| 14.34 | Portfolio | `GET /api/portfolio` | Portfolio stocks | ☐ |
| 14.35 | Portfolio history | `POST /api/history/portfolio` | Historical data | ☐ |

### P1 — Admin API

| # | Test | Steps | Expected | Result |
|---|------|-------|----------|--------|
| 14.36 | Get users | `POST /api/admin/get_users` | Paginated user list | ☐ |
| 14.37 | Dashboard stats | `GET /api/admin/dashboard_stats` | User counts, revenue stats | ☐ |
| 14.38 | Revenue stats | `POST /api/admin/revenue_stats` | Revenue breakdown | ☐ |
| 14.39 | Enable/disable user | `POST /api/admin/enable_user/:id` | User status changed | ☐ |
| 14.40 | Send notification | `POST /api/admin/notify_user` | FCM notification sent | ☐ |
| 14.41 | Topic broadcast | `POST /api/admin/notify_topic` | Broadcast sent to topic | ☐ |
| 14.42 | Create recommendation | `POST /api/admin/stock/recommend` | Recommendation created | ☐ |
| 14.43 | Book recommendation | `PATCH /api/admin/stock/recommend/book/:id/:price` | Recommendation booked | ☐ |
| 14.44 | Upload stocks CSV | `POST /api/admin/stock/upload` (multipart) | Stocks imported | ☐ |
| 14.45 | Credit/debit wallet | `POST /api/admin/credit_fund` | Wallet balance updated | ☐ |

### P1 — Webhook

| # | Test | Steps | Expected | Result |
|---|------|-------|----------|--------|
| 14.46 | Razorpay webhook | `POST /api/webhook/razorpay` with valid signature | Payment processed, subscription activated | ☐ |
| 14.47 | Webhook — invalid signature | `POST /api/webhook/razorpay` with bad signature | Rejected (signature mismatch) | ☐ |

### P2 — Cache Validation

| # | Test | Steps | Expected | Result |
|---|------|-------|----------|--------|
| 14.48 | Real-time cache (30s) | Fetch index quote → check Cache-Control header | `max-age=30` | ☐ |
| 14.49 | Analysis cache (12h) | Fetch stock analysis → check header | `max-age=43200` | ☐ |
| 14.50 | Static cache (30d) | Fetch branches → check header | `max-age=2592000` | ☐ |
| 14.51 | User cache (4h, private) | Fetch user profile → check header | `private, max-age=14400` | ☐ |

---

## Module 15: Admin Dashboard (Backend)

**What to test:** Admin-only operations via API (no separate admin UI in mobile — API-only)
**Backend routes:** All `/api/admin/*` routes

### P1

| # | Test | Steps | Expected | Result |
|---|------|-------|----------|--------|
| 15.1 | Demat enquiries list | `POST /api/admin/demat/getEnquiries` | Enquiries listed | ☐ |
| 15.2 | Update demat enquiry | `POST /api/admin/demat/updateEnquiries` | Status updated | ☐ |
| 15.3 | Course transactions | `POST /api/admin/get_course_transactions` | Course orders listed | ☐ |
| 15.4 | Update course status | `POST /api/admin/course/status` | Course status changed | ☐ |
| 15.5 | Workshop registrations | `POST /api/admin/workshop` | Registrations listed | ☐ |
| 15.6 | Upload ETF data | `POST /api/admin/etf/upload` (CSV) | ETF data imported | ☐ |
| 15.7 | Upload holiday data | `POST /api/admin/holiday/upload` (CSV) | Holidays imported | ☐ |
| 15.8 | Upload FNO stocks | `POST /api/admin/nifty_FNO_stock/upload` (CSV) | FNO stocks imported | ☐ |

---

## Module 16: Cross-Cutting Concerns

### P0

| # | Test | Steps | Expected | Result |
|---|------|-------|----------|--------|
| 16.1 | API error handling | Trigger 500 error (kill backend) | Error message shown in app, no crash | ☐ |
| 16.2 | Network retry | Disconnect WiFi → API call | 3 retries with exponential backoff (500ms, 1s, 2s) | ☐ |
| 16.3 | App update prompt | When `forceUpdate = true` → open app | Update prompt sheet shown, mandatory (can't dismiss) | ☐ |
| 16.4 | Screen protection | Sensitive screens (portfolio, broker) | ScreenProtectionMixin prevents screenshots (mobile only) | ☐ |
| 16.5 | Digio KYC | Start KYC flow | DigioService opens Digio SDK | ☐ |

### P1

| # | Test | Steps | Expected | Result |
|---|------|-------|----------|--------|
| 16.6 | Cache service | Navigate pages, check CacheService behavior | Data cached locally, stale data refreshed | ☐ |
| 16.7 | Data repository | Check DataRepository.dart data flow | Correct data aggregation from multiple sources | ☐ |
| 16.8 | AQ crypto service | Encrypted API key JWT generation | `aq-encrypted-key` JWT matches expected format | ☐ |
| 16.9 | In-app browser | External links → BrowserPage | In-app WebView opens correctly | ☐ |
| 16.10 | Policy/disclaimer screens | Navigate to policy, disclaimer pages | Content renders correctly | ☐ |

### P2

| # | Test | Steps | Expected | Result |
|---|------|-------|----------|--------|
| 16.11 | Animated header | Scroll on market page | AnimatedHeader collapses/expands smoothly | ☐ |
| 16.12 | Step progress bar | Multi-step flows (rebalance) | StepProgressBar shows correct step | ☐ |
| 16.13 | Subscription prompt dialog | Non-subscriber tries premium feature | SubscriptionPromptDialog shown | ☐ |

---

## Module 17: Backend Jobs & Cron

**What to test:** Scheduled jobs correctness
**Files:** `jobs/market.job.ts`, `jobs/ipo.job.ts`, `jobs/gmp.job.ts`, `jobs/fiiDii.job.ts`, `jobs/subscription.job.ts`, `jobs/health.job.ts`

### P2

| # | Test | Steps | Expected | Result |
|---|------|-------|----------|--------|
| 17.1 | Market data sync | Check if market data job runs | Market data refreshed in DB | ☐ |
| 17.2 | IPO data refresh | Check IPO job | IPO data updated every 4h | ☐ |
| 17.3 | GMP scrape | Check GMP job | GMP data scraped and stored | ☐ |
| 17.4 | FII/DII data fetch | Check FII/DII job | FII/DII data updated | ☐ |
| 17.5 | Subscription expiry | Check subscription job | Expired subscriptions detected and handled | ☐ |
| 17.6 | Health check | Check health job | System health status logged | ☐ |

---

## Automated Test Scripts

### Directory Structure

```
test/
├── tidi-qa.sh                    # Main QA test runner (gstack-based)
├── api-qa.sh                     # Backend API test runner (curl-based)
├── lib/
│   ├── tidi-api.sh               # API helpers (JWT generation, authenticated requests)
│   └── helpers.sh                # Logging, screenshot, assertion helpers
├── flows/
│   ├── login.sh                  # Phone OTP login flow
│   ├── social-login.sh           # Google/Apple social login
│   ├── market-data.sh            # Market tab, indices, stock search
│   ├── stock-analysis.sh         # Stock analysis screen
│   ├── ipo.sh                    # IPO listing page
│   ├── news.sh                   # News feed
│   ├── broker-connection.sh      # Broker selection + OAuth (per-broker)
│   ├── model-portfolio.sh        # MP subscribe + rebalance (3-step)
│   ├── recommendations.sh        # Stock advisory
│   ├── subscription.sh           # Payment + subscription flow
│   ├── profile.sh                # Profile view/edit
│   └── academy.sh                # Courses + workshops
├── broker/
│   ├── zerodha/
│   │   ├── connection.sh         # Kite OAuth + TOTP
│   │   ├── rebalance.sh          # MP rebalance via Zerodha
│   │   └── holdings.sh           # Broker holdings fetch
│   ├── angelone/
│   │   ├── connection.sh
│   │   ├── rebalance.sh
│   │   └── holdings.sh
│   ├── dhan/
│   │   └── connection.sh
│   ├── upstox/
│   │   └── connection.sh
│   └── dummy/
│       └── connection.sh         # DummyBroker flow
├── api/
│   ├── auth.sh                   # Auth endpoint tests
│   ├── user.sh                   # User CRUD tests
│   ├── market.sh                 # Market data endpoint tests
│   ├── stock.sh                  # Stock/recommendation tests
│   ├── admin.sh                  # Admin endpoint tests
│   ├── payment.sh                # Razorpay/webhook tests
│   └── cache.sh                  # Cache header validation
└── .env.tidi                     # Test credentials (gitignored)
```

### .env.tidi — Credentials Template

```bash
# ─── TidiStock App (STATIC) ────────────────────────────────────────
TIDI_WEB_URL=https://www.tidiwealth.in
TIDI_API_URL=https://api.growscan.in/tidistock
TIDI_TEST_PHONE=
TIDI_TEST_OTP=          # for test env with static OTP

# ─── API Auth (STATIC) ─────────────────────────────────────────────
AQ_API_KEY=KYs8g8flqpugKq4W
AQ_API_SECRET=OND83o52MwIsofuCz91KFTY6lsWHtaIU
AQ_ADVISOR_SUBDOMAIN=tidi
AQ_CCXT_URL=https://ccxtprod.alphaquark.in
AQ_SERVER_URL=https://server.alphaquark.in

# ─── Admin ──────────────────────────────────────────────────────────
TIDI_ADMIN_USER=
TIDI_ADMIN_PASSWORD=

# ─── Brokers (same as .env.broker format) ───────────────────────────
ZERODHA_USER_ID=
ZERODHA_PASSWORD=
ZERODHA_TOTP_SECRET=

ANGELONE_CLIENT_ID=
ANGELONE_PASSWORD=
ANGELONE_TOTP_SECRET=

# ─── Test Safety ────────────────────────────────────────────────────
TEST_STOCK_SYMBOL=RELIANCE
TEST_STOCK_EXCHANGE=NSE
TEST_ORDER_QTY=1
```

### Usage

```bash
# Full QA suite (gstack-based, tests Flutter Web)
bash test/tidi-qa.sh all

# Single flow
bash test/tidi-qa.sh login
bash test/tidi-qa.sh market-data
bash test/tidi-qa.sh broker zerodha

# Backend API tests only (no browser needed)
bash test/api-qa.sh all
bash test/api-qa.sh auth
bash test/api-qa.sh market
bash test/api-qa.sh admin

# List available tests
bash test/tidi-qa.sh --list
bash test/api-qa.sh --list
```

---

## Test Result Template

Copy this for each test run:

```
## Test Run: [DATE]
**Tester:** [NAME]
**Environment:** [staging/production]
**Browser:** [Chrome XX — Flutter Web]
**Device:** [Desktop / Mobile viewport]
**Backend version:** [commit hash]
**Frontend version:** [commit hash]

### Summary
- P0 Tests: X/Y passed
- P1 Tests: X/Y passed
- P2 Tests: X/Y passed
- Blockers found: [list any]

### Failed Tests
| Test # | Module | Description | Actual Result | Screenshot |
|--------|--------|-------------|---------------|------------|
| X.X | ... | ... | ... | [link] |

### Notes
- ...
```

---

## Appendix A: All Backend API Endpoints

### Public (no auth)
- `POST /api/user/create` — Register user
- `GET /api/user/login/:phoneNumber` — Login (triggers OTP)
- `GET /api/user/trigger_verification/:id` — Resend OTP
- `GET /api/user/verify/:userName/:otp` — Verify OTP
- `GET /api/user/validate/:phoneNumber` — Check if user exists
- `POST /api/admin/login` — Admin password login
- `GET /api/branch` — List branches (30d cache)
- `GET /api/course` — List courses (30d cache)
- `POST /api/auth/social/lookup` — Social account lookup
- `POST /api/auth/social/complete` — Link social account
- `GET /api/stock/:query` — Search stocks
- `GET /api/etf/:query` — Search ETFs
- `GET /api/market/holiday` — Holiday list (30d cache)
- `GET /api/portfolio` — Get portfolio (4h cache)
- `GET /api/ipo` — IPO data (4h cache)
- `GET /api/ipo/gmp` — IPO GMP data (4h cache)
- `GET /api/stock_analysis/:symbol` — Stock analysis (12h cache)
- `GET /api/nifty_50_stock_analysis` — Nifty 50 analysis (12h cache)
- `GET /api/index/quote/:symbol` — Index quote (30s cache)
- `GET /api/news` — News RSS feed (10m cache)
- `GET /api/pre_market_summary` — Pre-market data (30m cache)
- `GET /api/option-chain/:symbol` — Option chain (30s cache)
- `GET /api/option-chain/:symbol/pcr` — Option PCR (30s cache)
- `POST /api/demat/addEnquiry` — Demat enquiry
- `POST /api/webhook/razorpay` — Razorpay webhook
- `POST /api/subscribe` — Subscribe

### Authenticated (JWT required)
- `GET /api/user` — Get profile (4h private cache)
- `PATCH /api/user/update` — Update profile
- `DELETE /api/user` — Deactivate account
- `POST /api/user/update_device_details` — Update FCM token
- `PATCH /api/user/update_profile_picture` — Upload photo
- `PATCH /api/user/update_pan` — Update PAN
- `POST /api/user/create_subscription_order/:type` — Create subscription
- `POST /api/user/get_subscription_transactions` — Subscription history
- `POST /api/user/create_course_order/:courseId/:branchId` — Book course
- `POST /api/user/get_course_transactions` — Course history
- `POST /api/user/get_coin_transactions` — Wallet transactions
- `GET /api/user/fcm` — Get FCM token
- `POST /api/user/model-portfolio/create-order` — MP Razorpay order
- `POST /api/user/model-portfolio/verify-payment` — MP payment verify
- `POST /api/user/model-portfolio/subscribe-free` — Free MP subscribe
- `GET /api/user/model-portfolio/subscription-status/:planId` — MP status
- `GET /api/user/model-portfolio/subscriptions` — All MP subscriptions
- `POST /api/user/model-portfolio/subscribe` — Subscribe to MP
- `PUT /api/user/model-portfolio/subscribe-strategy/:strategyId` — Strategy toggle
- `GET /api/user/model-portfolio/strategy-status/:strategyId` — Strategy status
- `POST /api/history/portfolio` — Portfolio history
- `POST /api/fii` — FII/DII data
- `GET /api/stock/recommend/live` — SSE live recommendations
- `POST /api/admin/stock/recommend/get` — Get recommendations (user+admin)
- `POST /api/blog/get` — List blogs
- `POST /api/blog/comment/get` — List comments
- `POST /api/blog/comment` — Add comment
- `PATCH /api/blog/comment/:id` — Update comment
- `DELETE /api/blog/comment/:id` — Delete own comment
- `POST /api/workshop/register` — Register workshop
- `GET /api/workshop/register` — Get registration

### Admin (admin JWT required)
- `POST /api/admin/get_users` — List users
- `GET /api/admin/dashboard_stats` — Dashboard stats
- `POST /api/admin/revenue_stats` — Revenue analytics
- `POST /api/admin/enable_user/:id` — Enable user
- `POST /api/admin/disable_user/:id` — Disable user
- `POST /api/admin/credit_fund` — Credit wallet
- `POST /api/admin/debit_fund` — Debit wallet
- `POST /api/admin/notify_user` — Send notification
- `POST /api/admin/notify_topic` — Broadcast
- `POST /api/admin/stock/upload` — Upload stocks CSV
- `POST /api/admin/nifty_50_stock/upload` — Upload Nifty50 CSV
- `POST /api/admin/nifty_FNO_stock/upload` — Upload FNO CSV
- `POST /api/admin/etf/upload` — Upload ETF CSV
- `POST /api/admin/holiday/upload` — Upload holidays CSV
- `POST /api/admin/get_course_transactions` — Course orders
- `POST /api/admin/course/status` — Update course status
- `POST /api/admin/workshop` — Workshop registrations
- `POST /api/admin/demat/getEnquiries` — Demat enquiries
- `POST /api/admin/demat/updateEnquiries` — Update enquiry
- `POST /api/admin/stock/recommend` — Create recommendation
- `PATCH /api/admin/stock/recommend/:id` — Update recommendation
- `PATCH /api/admin/stock/recommend/book/:id/:price` — Book recommendation
- `DELETE /api/admin/stock/recommend/:id` — Delete recommendation
- `POST /api/admin/portfolio/:symbol` — Add to portfolio
- `DELETE /api/admin/portfolio/:id` — Remove from portfolio
- `DELETE /api/blog/comment/admin/:id` — Delete any comment
- `POST /api/blog` — Create blog
- `PATCH /api/blog/:id` — Update blog
- `DELETE /api/blog/:id` — Delete blog

---

## Appendix B: Key Flutter Screens → Functionality Mapping

| Screen | File | What it tests |
|--------|------|---------------|
| Welcome/Login | `welcomeScreen.dart` | Phone OTP + Social login |
| Splash | `splash.dart` | App initialization, auth check |
| Home | `homeScreen.dart` | Bottom nav, tab routing |
| Market | `MarketPage.dart` | Market indices, stock search |
| Stock Analysis | `StockAnalysisScreen.dart` | Technical analysis, RSI |
| Stock Details | `StockDetailsScreen.dart` | Stock info, chart |
| Stock Chart | `StockChartPage.dart` | TradingView chart widget |
| IPO Listing | `IpoListingPage.dart` | IPO data, GMP |
| Best ETF | `BestEtfPage.dart` | ETF recommendations |
| FII/DII | `FiiDiiDataPage.dart` | Institutional data |
| Option Pulse | `OptionPulsePage.dart` | Options data |
| Stock Screener | `ScreenersScreen.dart` | Stock screening |
| Pre-Market | `PreMarketDialog.dart` | Pre-market summary |
| News | `NewsScreen.dart` | News feed |
| Advisory | `StockRecommendationPage.dart` | Stock recommendations |
| Portfolio | `StockPortfolioPage.dart` | Advisory portfolio |
| Portfolio History | `PortfolioHistoryPage.dart` | Trade history |
| Broker Selection | `BrokerSelectionPage.dart` | Broker picker |
| Broker Auth | `BrokerAuthPage.dart` | OAuth WebView |
| Broker Credential | `BrokerCredentialPage.dart` | Direct credential entry |
| Manage Brokers | `ManageBrokersPage.dart` | Connected brokers |
| DummyBroker | `DummyBrokerConfirmationPage.dart` | No-broker flow |
| DDPI Auth | `DdpiAuthPage.dart` | DDPI authorization |
| Model Portfolio List | `ModelPortfolioListPage.dart` | MP strategies |
| MP Detail | `ModelPortfolioDetailPage.dart` | Strategy details |
| Rebalance Review | `RebalanceReviewPage.dart` | Order review |
| Order Review | `OrderReviewPage.dart` | Confirm orders |
| Execution Status | `ExecutionStatusPage.dart` | Execution results |
| Invested Portfolios | `InvestedPortfoliosPage.dart` | User's portfolios |
| Portfolio Holdings | `PortfolioHoldingsPage.dart` | MP holdings |
| Rebalance History | `RebalanceHistoryPage.dart` | Past rebalances |
| Rebalance Notification | `RebalanceNotificationScreen.dart` | Push notification |
| Profile | `profilePage.dart` | User profile |
| Subscription Plans | `SubscriptionPlanScreen.dart` | Plans + payment |
| Subscription History | `SubscriptionTransactionsScreen.dart` | Past payments |
| Payment Success | `PaymentSuccess.dart` | Payment confirmation |
| Academy | `AcademyPage.dart` | Courses tab |
| Workshop | `WorkshopPage.dart` | Workshop info |
| Calculators | `FinancialCalculatorsPage.dart` | SIP/CAGR/Lumpsum |
| In-app Browser | `BrowserPage.dart` | External links |
| Policy | `PolicyScreen.dart` | Legal pages |
| Disclaimer | `disclaimer.dart` | Disclaimer text |

---

## Appendix C: Architecture-Specific Test Notes

### Per-Broker Execution Isolation (Critical)
Each broker must have **separate** subscriberExecutions entries matched by `(user_email, user_broker)`. When testing:
- Connect Broker A → execute rebalance → verify DB entry has `user_broker: "BrokerA"`
- Connect Broker B → execute same MP → verify SEPARATE DB entry with `user_broker: "BrokerB"`
- Neither entry should overwrite the other

### Mobile vs Web Differences
| Feature | Mobile (TidiStock) | Web (AlphaQuark) |
|---------|-------------------|------------------|
| Login | Phone OTP (primary) + Social | Email/password |
| Rebalance flow | 3-step linear navigation | Modal-based |
| Broker auth | WebView-based OAuth | iframe/redirect |
| Publisher SDK | NOT supported | Supported (Kite basket) |
| EDIS/DDPI | NOT supported | Supported |
| Order execution | Direct API calls | Publisher SDK or direct |

### API Key Encryption
The `aq-encrypted-key` JWT must match this format:
- Header: `{ "alg": "HS256", "typ": "JWT" }`
- Payload: `{ "apiKey": "<key>", "exp": <IST+60s>, "iat": <IST> }`
- Signed with `AQ_API_SECRET` as HMAC-SHA256

### Known Pitfalls (from CLAUDE.md)
- `updateSubscriberExecution` API expects `userEmail` (camelCase), NOT `user_email`
- "less than required minimum" from /rebalance/calculate is an **error**, NOT "already aligned"
- When all orders fail (0 succeeded), status = `toExecute`, NOT `partial`
- `api.growscan.in/tidistock/*` strips `/tidistock` prefix — API paths in code don't include it
- Broker tokens expire daily — don't assume tokens are permanent
