# CLAUDE.md — Tidi Stock Mobile App

## Project Overview
Flutter mobile app for model portfolio management (rebalancing, broker connection, order execution).

## Architecture Documentation
- **Mobile architecture**: `docs/MODEL_PORTFOLIO_MOBILE_ARCHITECTURE.md`
- **Prod web reference**: `/Users/pratik/Desktop/AQ/codes/prod-alphaquark-github/docs/MODEL_PORTFOLIO_ARCHITECTURE.md`
- **Backend reference**: `/Users/pratik/Desktop/AQ/codes/prod-alphaquark-github/docs/BROKER_CONNECTION_ARCHITECTURE.md`

## Architecture Doc Maintenance Rule
When making changes that affect the rebalance flow, broker connection, execution status, or API contracts:
1. Update `docs/MODEL_PORTFOLIO_MOBILE_ARCHITECTURE.md` with the change
2. Add an entry to the **Change Log** table at the top of the doc (date, change description, files affected)
3. Ensure consistency with the prod architecture docs listed above

## Key Conventions
- Backend (ccxt-india) is Python/Flask, deployed at `~/servers/server2/ccxtprod/ccxt-india/` on `ssh tidi`
- Prod web app reference: `/Users/pratik/PycharmProjects/prod-alphaquark-github/` or `/Users/pratik/Desktop/AQ/codes/prod-alphaquark-github/`
- DB: MongoDB (`tidi` database on `db.alphaquark.in`)
- Per-broker execution isolation: each broker has separate subscriberExecutions entries matched by (user_email, user_broker)
- DummyBroker is a valid broker — represents "continue without broker" (manual execution)
- `user-portfolio/latest` endpoint accepts optional `?broker=` query param

## Common Pitfalls
- `updateSubscriberExecution` API expects `userEmail` (camelCase), NOT `user_email`
- `subscription_amount_raw` array: backend uses `$arrayElemAt: -1` (last element), NOT latest by dateTime — keep array sorted
- `user_changed_broker` should NOT push stale subscription amounts to existing broker records
- When all orders fail (0 succeeded), execution status should stay as `toExecute`, not `partial`
- "less than required minimum" from /rebalance/calculate is an error, NOT "already aligned"
- Always pass BrokerConnection (even DummyBroker) through the flow to prevent re-prompting for broker
