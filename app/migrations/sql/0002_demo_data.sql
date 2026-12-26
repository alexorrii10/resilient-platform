-- Synthetic data only. 20 businesses with 5 resources each and fixed ids, so
-- load tests can address them without a discovery step.
INSERT INTO businesses (id, name, opens_at, closes_at)
SELECT ('00000000-0000-4000-8000-' || lpad(b::text, 12, '0'))::uuid, 'Demo business ' || b, '09:00', '21:00'
FROM generate_series(1, 20) b;

INSERT INTO resources (id, business_id, name, slot_minutes)
SELECT ('00000000-0000-4000-9000-' || lpad(((b - 1) * 5 + r)::text, 12, '0'))::uuid,
       ('00000000-0000-4000-8000-' || lpad(b::text, 12, '0'))::uuid, 'Resource ' || r, 30
FROM generate_series(1, 20) b, generate_series(1, 5) r;
