# CLAUDE.md — Tidi Stock Mobile App

## Project Overview

Flutter mobile app for TidiStock — a retail stock market platform under the AlphaQuark ecosystem. Features market data, stock analysis, AI chat, model portfolio management (rebalancing, broker connection, order execution), stock advisory, academy (courses/workshops), and subscription management.

## Architecture Documentation

### Critical Architecture Documents (MUST be kept up to date)

| Document | Scope | Update When |
|----------|-------|-------------|
| `docs/ARCHITECTURE.md` | Full system architecture: all services, deployment, databases, auth, payments, real-time data, mobile vs web differences | Any change to service topology, deployment, database schema, auth flow, payment flow, API routing, or new service integration |
| `docs/BROKER_TRADING_ARCHITECTURE.md` | Broker setup, authentication, trading execution, GTT orders, holdings fetching, EDIS/DDPI, Publisher SDK, mobile vs web broker differences | Any change to broker connection, trading flow, order execution, new broker support, or credential management |
| `docs/MODEL_PORTFOLIO_MOBILE_ARCHITECTURE.md` | Mobile-specific rebalance flow, per-broker execution isolation, API contracts, status mapping | Any change to rebalance flow, broker change flow, execution status logic, investment modification, or API contract changes |

### Reference Documents (in other repos, read-only)

- **Web model portfolio**: `../prod-alphaquark-github/docs/MODEL_PORTFOLIO_ARCHITECTURE.md`
- **Web broker connection**: `../prod-alphaquark-github/docs/BROKER_CONNECTION_ARCHITECTURE.md`
- **Web trade recommendations**: `../prod-alphaquark-github/docs/TRADE_RECOMMENDATION_ARCHITECTURE.md`
- **ccxt-india API docs**: `../ccxt-india/API_DOCUMENTATION.md`

## Architecture Doc Maintenance Rules

**BLOCKING REQUIREMENT**: You MUST NOT consider a code change complete until the relevant architecture docs are updated. Before finishing any task, review the triggers below and update any matching docs. This is NOT optional — skip it and the docs rot.

### When to update `docs/ARCHITECTURE.md`:
- Adding/removing/changing a backend service or API endpoint
- Modifying database schema or adding new tables/collections
- Changing deployment configuration (Docker, systemd, nginx)
- Modifying authentication or payment flow (login, logout, account deletion, social auth, disclaimer)
- Adding new real-time data channels or WebSocket endpoints
- Changing how the mobile app connects to backend services
- Adding new features that affect system architecture
- Changing subscription/paywall gating logic (what content is free vs paid)
- Modifying cache invalidation patterns

### When to update `docs/BROKER_TRADING_ARCHITECTURE.md`:
- Adding support for a new broker
- Changing broker authentication flow (OAuth, credentials)
- Modifying trading execution pipeline
- Changing order types or GTT support
- Modifying holdings/portfolio fetching logic
- Changing token lifecycle or expiry handling
- Updating broker data storage schema
- Adding/modifying EDIS/DDPI or Publisher SDK support
- Changing broker disconnect flow or cache invalidation after disconnect
- Modifying "continue without broker" / DummyBroker flow

### When to update `docs/MODEL_PORTFOLIO_MOBILE_ARCHITECTURE.md`:
- Changing rebalance flow (any of the 3 steps)
- Modifying per-broker execution isolation logic
- Changing API contracts (request/response field names)
- Modifying execution status mapping or card states
- Changing broker change flow
- Modifying investment modification flow
- Updating holdings cross-reference logic
- Changing what content is gated behind subscription in portfolio detail pages

### How to update:
1. Update the relevant document(s) with the change
2. Add an entry to the **Change Log** table at the top (date, change description, files affected)
3. Update the "Last updated" date
4. If the change creates a difference between mobile and web behavior, document it in the comparison sections

## Deployment & Infrastructure

- **Server**: `ssh tidi` (single Ubuntu server)
- **TidiStock Backend**: Docker container @ `:3000` at `~/tidi_Front_back/tidistock-node/`
- **TidiStock DB**: PostgreSQL 15 Docker container @ `:5432`
- **AQ Backend**: systemd service @ `:8001` at `~/servers/server1/aq_backend_github/`
- **ccxt-india**: Gunicorn/systemd @ `:8002` at `~/servers/server2/ccxtprod/ccxt-india/`
- **WebSocket**: systemd @ `:5500` at `~/servers/server2/websocket/`
- **Nginx**: Reverse proxy + SSL for all domains

## Release Builds — always against the latest SDK `develop`

The app uses `aq_mobile_sdk` as a **path dependency** (`../../alphaquark-mobile-sdk/packages/flutter`), so a build ships whatever SDK code is on disk. Releases must use the SDK `develop` head:

- **Android:** build ONLY with `scripts/build_android_release.sh` (`aab` default, or `apk`; extra args go to `flutter build`). It fast-forwards the SDK checkout to `origin/develop` first and **refuses to build** if the SDK checkout has uncommitted changes, is not on `develop`, or has commits not pushed to `origin/develop`. Do not run a bare `flutter build appbundle` for a release.
- **Google Play Upload (Android Publisher API v3):** publish the signed `.aab` via `python3 scripts/upload_play_store.py --aab <path.aab> --track production --notes "..."` instead of using the Play Console web UI.
  - **Authorized service account key (local only, never committed):** `/home/pk/Alphaquark_docs/AlphaQuark/keys/ALPHAQUARK/ANDROID/play-publisher.json` (`play-alphaquark@aq-play-publisher.iam.gserviceaccount.com`) — verified against `com.tidi.tidistockmobileapp`.
  - **Do NOT use** `keys/TIDI/ANDROID/play-publisher.json` (`play-tidi@...`) unless granted Play Console permissions (returns `403 The caller does not have permission`).
- **iOS:** `gh workflow run ios-build.yml --repo alpha112233/tidi_new --ref main` with `sdk_ref` empty = SDK `develop` head, resolved to an exact SHA in the run summary. Pass `-f sdk_ref=<40-char SHA>` only to rebuild an older release.
- Record the app commit, SDK commit and artifact SHA-256 (the script prints them; iOS shows the SDK SHA in the run summary) in `docs/SDK_CHANGELOG.md`. Android and iOS of the same version should show the same SDK SHA — if `develop` moved between the two builds, note it.

## Key Conventions

- Backend (ccxt-india) is Python/Flask, deployed at `~/servers/server2/ccxtprod/ccxt-india/` on `ssh tidi`
- DB: MongoDB (`tidi` database on `db.alphaquark.in`) for model portfolios; PostgreSQL for TidiStock user data
- Per-broker execution isolation: each broker has separate subscriberExecutions entries matched by (user_email, user_broker)
- DummyBroker is a valid broker — represents "continue without broker" (manual execution)
- `user-portfolio/latest` endpoint accepts optional `?broker=` query param
- Mobile uses 3-step linear navigation for rebalance; web uses modal-based flow
- Mobile does NOT support Publisher SDK or EDIS/DDPI — these are web-only features

## Common Pitfalls

- `updateSubscriberExecution` API expects `userEmail` (camelCase), NOT `user_email`
- `subscription_amount_raw` array: backend uses `$arrayElemAt: -1` (last element), NOT latest by dateTime — keep array sorted
- `user_changed_broker` should NOT push stale subscription amounts to existing broker records
- When all orders fail (0 succeeded), execution status should stay as `toExecute`, not `partial`
- "less than required minimum" from /rebalance/calculate is an error, NOT "already aligned"
- Always pass BrokerConnection (even DummyBroker) through the flow to prevent re-prompting for broker
- `api.growscan.in/tidistock/*` strips the `/tidistock` prefix before reaching the backend — API paths in code don't include it
- Broker tokens expire daily (most brokers) — users must re-authenticate; don't assume tokens are permanent
