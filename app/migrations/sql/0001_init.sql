CREATE EXTENSION IF NOT EXISTS btree_gist;

CREATE TABLE businesses (
  id         uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  name       text NOT NULL,
  timezone   text NOT NULL DEFAULT 'Europe/Madrid',
  opens_at   time NOT NULL,
  closes_at  time NOT NULL,
  CHECK (opens_at < closes_at)
);

CREATE TABLE resources (
  id           uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  business_id  uuid NOT NULL REFERENCES businesses (id),
  name         text NOT NULL,
  slot_minutes int  NOT NULL DEFAULT 30 CHECK (slot_minutes BETWEEN 5 AND 480)
);
CREATE INDEX resources_business_idx ON resources (business_id);

CREATE TABLE reservations (
  id            uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  resource_id   uuid NOT NULL REFERENCES resources (id),
  customer_name text NOT NULL,
  starts_at     timestamptz NOT NULL,
  ends_at       timestamptz NOT NULL,
  status        text NOT NULL DEFAULT 'confirmed' CHECK (status IN ('confirmed', 'cancelled')),
  created_at    timestamptz NOT NULL DEFAULT now(),
  cancelled_at  timestamptz,
  CHECK (starts_at < ends_at)
);

-- The guarantee against double booking lives here, not in the application.
-- '[)' lets one reservation start exactly when the previous one ends.
ALTER TABLE reservations ADD CONSTRAINT no_overlap
  EXCLUDE USING gist (
    resource_id WITH =,
    tstzrange(starts_at, ends_at, '[)') WITH &&
  ) WHERE (status = 'confirmed');

CREATE TABLE idempotency_keys (
  key            text PRIMARY KEY,
  request_hash   text NOT NULL,
  reservation_id uuid REFERENCES reservations (id),
  created_at     timestamptz NOT NULL DEFAULT now()
);

-- Transactional outbox: written in the same transaction as the reservation.
CREATE TABLE outbox (
  id             bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  event_type     text NOT NULL,
  reservation_id uuid NOT NULL REFERENCES reservations (id),
  payload        jsonb NOT NULL,
  created_at     timestamptz NOT NULL DEFAULT now(),
  processed_at   timestamptz
);
CREATE INDEX outbox_pending_idx ON outbox (id) WHERE processed_at IS NULL;
