import asyncio
import time

import psycopg
from test_reservations import BUSINESS, RESOURCE, body

DEAD_DATABASE = "postgresql://x:x@127.0.0.1:1/x"


async def test_health_does_not_depend_on_the_database(make_client):
    async with make_client(database_url=DEAD_DATABASE, pool_timeout=0.5) as client:
        assert (await client.get("/healthz")).status_code == 200
        assert (await client.get("/readyz")).status_code == 503


async def test_database_down_fails_fast_with_503(make_client):
    async with make_client(database_url=DEAD_DATABASE, pool_timeout=0.5) as client:
        started = time.monotonic()
        response = await client.post("/reservations", json=body())
        assert response.status_code == 503
        assert response.headers["retry-after"] == "1"
        assert time.monotonic() - started < 2


async def test_recovers_when_every_connection_is_killed(client, sync_db):
    assert (await client.get("/readyz")).status_code == 200
    sync_db.execute(
        "SELECT pg_terminate_backend(pid) FROM pg_stat_activity "
        "WHERE datname = current_database() AND pid <> pg_backend_pid()"
    )
    responses = await asyncio.gather(
        *(client.post("/reservations", json=body(), headers={"Idempotency-Key": f"k{i}"}) for i in range(5))
    )
    assert sorted(r.status_code for r in responses) == [201, 409, 409, 409, 409]


async def test_blocked_resource_returns_503_instead_of_hanging(client, database_url):
    with psycopg.connect(database_url) as blocker:
        blocker.execute("SELECT 1 FROM resources WHERE id = %s FOR UPDATE", (RESOURCE,))
        response = await client.post("/reservations", json=body())
    assert response.status_code == 503


async def test_metrics_use_route_templates(client):
    created = (await client.post("/reservations", json=body())).json()
    await client.get(f"/reservations/{created['id']}")
    text = (await client.get("/metrics")).text
    assert 'route="/reservations/{reservation_id}"' in text
    assert created["id"] not in text


async def test_injected_faults_do_not_affect_probes(make_client):
    async with make_client(fault_error_rate=1.0) as client:
        assert (await client.post("/reservations", json=body())).status_code == 500
        assert (await client.get("/readyz")).status_code == 200


async def test_request_id_is_propagated_and_sanitised(client):
    ok = await client.get("/availability", headers={"x-request-id": "abc-123"})
    assert ok.headers["x-request-id"] == "abc-123"
    bad = await client.get("/availability", headers={"x-request-id": "a b{}"})
    assert bad.headers["x-request-id"] != "a b{}"


async def test_reads_survive_without_the_primary(make_client, database_url):
    async with make_client(
        database_url=DEAD_DATABASE, database_read_url=database_url, pool_timeout=0.5
    ) as client:
        params = {"business_id": BUSINESS, "day": "2027-03-01"}
        response = await client.get("/availability", params=params)
        assert response.status_code == 200
        assert response.headers["x-data-source"] == "replica"
        assert (await client.post("/reservations", json=body())).status_code == 503


async def test_stays_ready_after_losing_the_database(client):
    assert (await client.get("/readyz")).status_code == 200
    database = client._transport.app.state.database
    await database.primary.close()
    assert (await client.get("/readyz")).status_code == 200
