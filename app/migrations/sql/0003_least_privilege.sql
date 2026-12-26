-- The API and the notifier connect as `api`. They cannot delete, change the schema or read migrations:
-- somebody who takes over the API cannot erase the history.
GRANT SELECT ON businesses, resources TO api;
GRANT UPDATE (name) ON resources TO api;  -- needed only to lock the row with FOR NO KEY UPDATE
GRANT SELECT, INSERT, UPDATE ON reservations, idempotency_keys, outbox TO api;
