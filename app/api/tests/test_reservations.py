import asyncio
import uuid
from collections import Counter

from notifier import process_batch

RESOURCE = "00000000-0000-4000-9000-000000000001"
BUSINESS = "00000000-0000-4000-8000-000000000001"


def body(start="2027-03-01T10:00:00+01:00", end="2027-03-01T10:30:00+01:00", **extra):
    return {"resource_id": RESOURCE, "customer_name": "Test", "starts_at": start, "ends_at": end} | extra


async def test_50_simultaneous_requests_get_one_slot(client, sync_db):
    responses = await asyncio.gather(*(client.post("/reservations", json=body()) for _ in range(50)))
    assert Counter(r.status_code for r in responses) == {201: 1, 409: 49}
    assert sync_db.execute("SELECT count(*) FROM reservations").fetchone()[0] == 1


async def test_partial_overlaps_are_rejected_but_adjacent_slots_are_not(client):
    assert (await client.post("/reservations", json=body())).status_code == 201
    overlap = body("2027-03-01T10:15:00+01:00", "2027-03-01T10:45:00+01:00")
    adjacent = body("2027-03-01T10:30:00+01:00", "2027-03-01T11:00:00+01:00")
    assert (await client.post("/reservations", json=overlap)).status_code == 409
    assert (await client.post("/reservations", json=adjacent)).status_code == 201


async def test_same_key_returns_same_reservation(client, sync_db):
    headers = {"Idempotency-Key": "key-1"}
    first = await client.post("/reservations", json=body(), headers=headers)
    second = await client.post("/reservations", json=body(), headers=headers)
    assert (first.status_code, second.status_code) == (201, 201)
    assert first.json() == second.json()
    assert second.headers["idempotent-replay"] == "true"
    assert sync_db.execute("SELECT count(*) FROM outbox").fetchone()[0] == 1


async def test_same_key_at_the_same_time_creates_one(client, sync_db):
    headers = {"Idempotency-Key": "key-2"}
    responses = await asyncio.gather(
        *(client.post("/reservations", json=body(), headers=headers) for _ in range(20))
    )
    assert {r.status_code for r in responses} == {201}
    assert len({r.json()["id"] for r in responses}) == 1


async def test_same_key_with_another_body_is_rejected(client):
    headers = {"Idempotency-Key": "key-3"}
    await client.post("/reservations", json=body(), headers=headers)
    response = await client.post("/reservations", json=body(customer_name="Other"), headers=headers)
    assert response.status_code == 422


async def test_a_409_does_not_burn_the_key(client):
    first = (await client.post("/reservations", json=body())).json()
    headers = {"Idempotency-Key": "key-4"}
    assert (await client.post("/reservations", json=body(), headers=headers)).status_code == 409
    await client.delete(f"/reservations/{first['id']}")
    assert (await client.post("/reservations", json=body(), headers=headers)).status_code == 201


async def test_cancel_frees_the_slot_and_is_idempotent(client, sync_db):
    created = (await client.post("/reservations", json=body())).json()
    url = f"/reservations/{created['id']}"
    assert [(await client.delete(url)).status_code for _ in range(2)] == [204, 204]
    assert (await client.get(url)).json()["status"] == "cancelled"
    assert (await client.post("/reservations", json=body())).status_code == 201
    events = [r[0] for r in sync_db.execute("SELECT event_type FROM outbox ORDER BY id")]
    assert events == ["reservation.created", "reservation.cancelled", "reservation.created"]


async def test_availability_excludes_reserved_slots(client):
    params = {"business_id": BUSINESS, "day": "2027-03-01"}
    before = (await client.get("/availability", params=params)).json()
    await client.post("/reservations", json=body())
    after = (await client.get("/availability", params=params)).json()
    assert len(before) == 5
    assert len(before[0]["free_slots"]) == 24
    assert set(before[0]["free_slots"]) - set(after[0]["free_slots"]) == {"2027-03-01T09:00:00Z"}
    assert before[1:] == after[1:]


async def test_invalid_input(client):
    assert (await client.post("/reservations", json=body(end="2027-03-01T09:00:00+01:00"))).status_code == 422
    assert (await client.post("/reservations", json=body(start="2027-03-01T10:00:00"))).status_code == 422
    assert (await client.post("/reservations", json=body(resource_id=str(uuid.uuid4())))).status_code == 404
    assert (await client.get(f"/reservations/{uuid.uuid4()}")).status_code == 404


async def test_notifier_sends_each_event_once(client, sync_db):
    await client.post("/reservations", json=body())
    sent = []
    assert process_batch(sync_db, lambda *event: sent.append(event)) == 1
    assert process_batch(sync_db, lambda *event: sent.append(event)) == 0
    assert [e[1] for e in sent] == ["reservation.created"]


async def test_notifier_keeps_event_if_sending_fails(client, sync_db):
    await client.post("/reservations", json=body())

    def fail(*_):
        raise RuntimeError("provider down")

    try:
        process_batch(sync_db, fail)
    except RuntimeError:
        pass
    assert process_batch(sync_db, lambda *_: None) == 1
