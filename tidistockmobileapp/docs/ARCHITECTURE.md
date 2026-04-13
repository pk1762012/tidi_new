# TidiStock System Architecture

> **Last updated**: 2026-04-13
> **Covers**: Flutter mobile app (`tidistockmobileapp`), Node.js backend (`tidi_Front_back`), AlphaQuark backend (`aq_backend_github`), Broker gateway (`ccxt-india`), WebSocket server, Production web app (`prod-alphaquark-github`)

---

## Change Log

| Date | Change | Files Affected |
|------|--------|----------------|
| 2026-04-07 | Fix: `_validate_and_fix_subscription_expiry()` in `client_adder.py` now uses existing DB expiry as extension base instead of always recalculating from `start_date + duration`. Prevents repurchase-extended expiry from being silently shortened. | `ccxt-india/client_adder/client_adder.py` |
| 2026-04-12 | **App renamed** from `tidistockmobileapp` to `Tidi Wealth` (Android `android:label`, iOS `CFBundleDisplayName` + `CFBundleName`) | `android/app/src/main/AndroidManifest.xml`, `ios/Runner/Info.plist` |
| 2026-04-12 | **Google login error handling improved** — `_processFirebaseLogin()` in welcomeScreen now differentiates SocketException / TimeoutException / 5xx server errors / non-JSON responses / 401 auth failures with specific user-facing messages. Previously all errors showed generic "Network error. Please try again." | `lib/screens/welcomeScreen.dart` |
| 2026-04-12 | **createUser() retry** — new user registration now uses `_resilientHttp()` wrapper (2 retries, exponential backoff 500ms/1s/2s) matching the pattern of login/verify/validate endpoints | `lib/service/ApiService.dart` |
| 2026-04-12 | **Auth logging table added** — new `auth_logs` table in TidiStock PostgreSQL captures all login attempts (phone OTP, Google, Apple) with phone/email/method/status/errorMessage/ipAddress/userAgent/dateCreated. Written via fire-and-forget `logAuth()` utility in `social-auth.controller.ts` + `auth.controller.ts`. Deployed to `ssh tidi` via Prisma `db push` | `tidi_Front_back/tidistock-node/prisma/schema.prisma`, `src/utils/auth-logger.ts`, `src/controllers/auth.controller.ts`, `src/controllers/social-auth.controller.ts` |
| 2026-04-12 | **Stock analysis data not displaying** — two bugs fixed: (1) `MarketPage.preloadStockData()` was assigning `stockData` without `setState()` so UI never rebuilt; (2) `getCachedStockAnalysis()` was missing `parseResponse` so individual stock details received full `{data: {summary: ...}}` instead of inner `{summary: ...}`. Also added retry-on-tap when preload failed | `lib/components/home/MarketPage.dart`, `lib/service/ApiService.dart` |
| 2026-04-13 | **Sell orders broken in rebalance** — `_parseBrokerHoldings()` didn't handle real backend response shape `{success: true, data: {broker, holdings: [...]}}`. The old `??` chain short-circuited on `data['data']` Map → runtime throw → empty map → every SELL filtered out. Fixed parser + added safety: only filter sells when holdings map is non-empty | `lib/components/home/portfolio/RebalanceReviewPage.dart` |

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

### Navigation

- Global `navigatorKey` for FCM deep linking
- `RouteObserver` for lifecycle tracking
- Tab-based bottom navigation (5 tabs)
- Push navigation for detail pages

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
| **Publisher SDK** | Not supported | Zerodha Kite, Fyers publisher popups |
| **EDIS/DDPI** | Not implemented | Full TPIN/DDPI flow for SELL orders |
| **Rebalance UI** | 3-step linear flow | Modal-based (UpdateRebalanceModal) |
| **Holdings cross-ref** | `finalQty = min(model, broker)` | Same logic, more advanced display |
| **DummyBroker** | Editable quantities, manual confirm | Same concept, different UI |
| **Push notifications** | FCM deep linking | FCM + email + WhatsApp |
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
| **Order execution** | API call to process-trade | API call OR Publisher SDK popup |
| **Status tracking** | Card label update (poll-based) | MPStatusModal (poll-based) |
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
1. Web supports **Publisher SDK** (Zerodha Kite, Fyers) — opens iframe popup where user confirms trades directly with broker. Mobile does not have this.
2. Web has **EDIS/DDPI authorization** for SELL orders (required by SEBI for delivery sells). Mobile skips this — users must authorize sells via their broker app separately.
3. Web supports **multi-broker simultaneous view** (aggregated holdings across brokers). Mobile shows one broker at a time.
4. Core rebalance calculation logic is identical — same ccxt-india `/rebalance/calculate` endpoint, same `finalQty = min(model, broker)` capping.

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
