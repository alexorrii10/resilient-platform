"""Business rules. Every function receives a connection with an open transaction."""

import hashlib
import json
from datetime import UTC, date, datetime, timedelta
from uuid import UUID
from zoneinfo import ZoneInfo

import psycopg
from psycopg.types.json import Jsonb


class NotFound(Exception):
    pass


class SlotTaken(Exception):
    pass


class KeyReused(Exception):
    """Same Idempotency-Key, different body: a client bug we must not hide."""


COLUMNS = "id, resource_id, customer_name, starts_at, ends_at, status, created_at"


def request_hash(body: dict) -> str:
    return hashlib.sha256(json.dumps(body, sort_keys=True).encode()).hexdigest()


async def create_reservation(
    conn: psycopg.AsyncConnection,
    *,
    resource_id: UUID,
    customer_name: str,
    starts_at: datetime,
    ends_at: datetime,
    key: str | None,
    body_hash: str,
) -> tuple[dict, bool]:
    """Returns (reservation, created). `created` is False when the key had already been used."""
    if key is not None:
        # A concurrent request with the same key blocks here until the first one finishes.
        inserted = await conn.execute(
            "INSERT INTO idempotency_keys (key, request_hash) VALUES (%s, %s) ON CONFLICT DO NOTHING",
            (key, body_hash),
        )
        if inserted.rowcount == 0:
            cur = await conn.execute(
                f"SELECT k.request_hash, {', '.join('r.' + c.strip() for c in COLUMNS.split(','))} "
                "FROM idempotency_keys k JOIN reservations r ON r.id = k.reservation_id WHERE k.key = %s",
                (key,),
            )
            row = await cur.fetchone()
            if row.pop("request_hash") != body_hash:
                raise KeyReused
            return row, False

    # Queue writers of the same resource. The constraint is what guarantees correctness; without
    # this lock, simultaneous inserts wait for each other and PostgreSQL reports deadlocks.
    cur = await conn.execute("SELECT 1 FROM resources WHERE id = %s FOR NO KEY UPDATE", (resource_id,))
    if await cur.fetchone() is None:
        raise NotFound("resource")
    try:
        cur = await conn.execute(
            f"INSERT INTO reservations (resource_id, customer_name, starts_at, ends_at) "
            f"VALUES (%s, %s, %s, %s) RETURNING {COLUMNS}",
            (resource_id, customer_name, starts_at, ends_at),
        )
    except psycopg.errors.ExclusionViolation as exc:
        # Rolls back the key too: a 409 can be retried with the same key once the slot is free.
        raise SlotTaken from exc
    reservation = await cur.fetchone()
    if key is not None:
        await conn.execute(
            "UPDATE idempotency_keys SET reservation_id = %s WHERE key = %s", (reservation["id"], key)
        )
    await _emit(conn, "reservation.created", reservation["id"], {"starts_at": starts_at.isoformat()})
    return reservation, True


async def get_reservation(conn: psycopg.AsyncConnection, reservation_id: UUID) -> dict:
    cur = await conn.execute(f"SELECT {COLUMNS} FROM reservations WHERE id = %s", (reservation_id,))
    row = await cur.fetchone()
    if row is None:
        raise NotFound("reservation")
    return row


async def cancel_reservation(conn: psycopg.AsyncConnection, reservation_id: UUID) -> None:
    """Cancelling twice is not an error and emits a single event."""
    cur = await conn.execute(
        "UPDATE reservations SET status = 'cancelled', cancelled_at = now() "
        "WHERE id = %s AND status = 'confirmed'",
        (reservation_id,),
    )
    if cur.rowcount == 0:
        await get_reservation(conn, reservation_id)
        return
    await _emit(conn, "reservation.cancelled", reservation_id, {})


async def _emit(conn: psycopg.AsyncConnection, event_type: str, reservation_id: UUID, payload: dict) -> None:
    await conn.execute(
        "INSERT INTO outbox (event_type, reservation_id, payload) VALUES (%s, %s, %s)",
        (event_type, reservation_id, Jsonb(payload)),
    )


async def availability(conn: psycopg.AsyncConnection, business_id: UUID, day: date) -> list[dict]:
    cur = await conn.execute(
        "SELECT timezone, opens_at, closes_at FROM businesses WHERE id = %s", (business_id,)
    )
    business = await cur.fetchone()
    if business is None:
        raise NotFound("business")
    tz = ZoneInfo(business["timezone"])
    # Convert to UTC before adding minutes, so days with a clock change stay correct.
    opens = datetime.combine(day, business["opens_at"], tz).astimezone(UTC)
    closes = datetime.combine(day, business["closes_at"], tz).astimezone(UTC)

    cur = await conn.execute(
        "SELECT id, name, slot_minutes FROM resources WHERE business_id = %s ORDER BY name", (business_id,)
    )
    resources = await cur.fetchall()
    cur = await conn.execute(
        "SELECT resource_id, starts_at, ends_at FROM reservations "
        "WHERE resource_id = ANY(%s) AND status = 'confirmed' "
        "AND tstzrange(starts_at, ends_at, '[)') && tstzrange(%s, %s, '[)')",
        ([r["id"] for r in resources], opens, closes),
    )
    busy: dict[UUID, list[tuple[datetime, datetime]]] = {}
    for row in await cur.fetchall():
        busy.setdefault(row["resource_id"], []).append((row["starts_at"], row["ends_at"]))

    result = []
    for resource in resources:
        step, start, slots = timedelta(minutes=resource["slot_minutes"]), opens, []
        taken = busy.get(resource["id"], [])
        while start + step <= closes:
            if not any(s < start + step and start < e for s, e in taken):
                slots.append(start)
            start += step
        result.append({"resource_id": resource["id"], "name": resource["name"], "free_slots": slots})
    return result
