-- ============================================================================
-- Extend all active subscriptions by 1 month (30 days)
-- Target: existing 300+ paid subscribers in tidistock_node PostgreSQL DB
-- ============================================================================
--
-- Database: tidistock_node
-- Connection: postgresql://pratik@localhost:5432/tidistock_node
--
-- Chain: users → wallet (via walletId) → subscriptions (via subscriptionId)
--
-- Run with:
--   psql -h localhost -U pratik -d tidistock_node -f extend_subscriptions_1month.sql
--
-- ============================================================================

-- Step 1: Preview — see which subscriptions will be extended
SELECT
    u.id AS user_id,
    u."firstName",
    u."lastName",
    u.email,
    u.username AS phone,
    s.id AS subscription_id,
    s."isSubscribed",
    s."subscriptionType",
    s."expirationDate" AS current_expiry,
    s."expirationDate" + INTERVAL '30 days' AS new_expiry
FROM users u
JOIN wallets w ON w.id = u."walletId"
JOIN subscriptions s ON s.id = w."subscriptionId"
WHERE s."isSubscribed" = true
ORDER BY s."expirationDate" ASC;

-- Step 2: Count
SELECT COUNT(*) AS total_active_subscribers
FROM users u
JOIN wallets w ON w.id = u."walletId"
JOIN subscriptions s ON s.id = w."subscriptionId"
WHERE s."isSubscribed" = true;

-- ============================================================================
-- Step 3: EXTEND — Uncomment the UPDATE below to actually extend
-- ============================================================================
-- This adds 30 days to expirationDate for all active subscribers.
-- It also updates lastUpdated timestamp.
--
-- IMPORTANT: Run the SELECT above first to verify the list looks correct.
-- ============================================================================

-- BEGIN;
--
-- UPDATE subscriptions
-- SET
--     "expirationDate" = "expirationDate" + INTERVAL '30 days',
--     "lastUpdated" = NOW()
-- WHERE id IN (
--     SELECT s.id
--     FROM users u
--     JOIN wallets w ON w.id = u."walletId"
--     JOIN subscriptions s ON s.id = w."subscriptionId"
--     WHERE s."isSubscribed" = true
-- );
--
-- -- Verify the update
-- SELECT
--     u."firstName",
--     u.email,
--     s."expirationDate" AS new_expiry
-- FROM users u
-- JOIN wallets w ON w.id = u."walletId"
-- JOIN subscriptions s ON s.id = w."subscriptionId"
-- WHERE s."isSubscribed" = true
-- ORDER BY s."expirationDate" ASC
-- LIMIT 10;
--
-- COMMIT;
