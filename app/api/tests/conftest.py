import os
import uuid

import httpx
import psycopg
import pytest
from migrate import migrate
from psycopg import sql

from reservations_api.config import Settings
from reservations_api.main import create_app

ADMIN_URL = os.environ.get("TEST_DATABASE_URL", "postgresql://postgres:postgres@127.0.0.1:55432/postgres")


@pytest.fixture(scope="session")
def database_url():
    """A database of its own per run, so test processes can run side by side."""
    name = f"test_{uuid.uuid4().hex[:12]}"
    with psycopg.connect(ADMIN_URL, autocommit=True) as conn:
        conn.execute(sql.SQL("CREATE DATABASE {}").format(sql.Identifier(name)))
        # Like CloudNativePG: nobody may connect without an explicit permission.
        conn.execute(
            sql.SQL("REVOKE CONNECT ON DATABASE {} FROM PUBLIC").format(
                sql.Identifier(name)
            )
        )
    url = ADMIN_URL.rsplit("/", 1)[0] + "/" + name
    migrate(url)
    yield url
    with psycopg.connect(ADMIN_URL, autocommit=True) as conn:
        conn.execute(sql.SQL("DROP DATABASE {} WITH (FORCE)").format(sql.Identifier(name)))


@pytest.fixture
def sync_db(database_url):
    with psycopg.connect(database_url, autocommit=True) as conn:
        conn.execute("TRUNCATE outbox, idempotency_keys, reservations")
        yield conn


@pytest.fixture(scope="session")
def api_url(database_url):
    """The API is tested with the same limited role it uses in the cluster."""
    return database_url.replace("postgres:postgres@", "api:test@")


@pytest.fixture
def make_client(api_url, sync_db):
    def factory(**overrides):
        app = create_app(Settings(**({"database_url": api_url} | overrides)))

        class Context:
            async def __aenter__(self):
                self.lifespan = app.router.lifespan_context(app)
                await self.lifespan.__aenter__()
                transport = httpx.ASGITransport(app=app, raise_app_exceptions=False)
                self.client = httpx.AsyncClient(transport=transport, base_url="http://api", timeout=30)
                return self.client

            async def __aexit__(self, *exc):
                await self.client.aclose()
                await self.lifespan.__aexit__(None, None, None)

        return Context()

    return factory


@pytest.fixture
async def client(make_client):
    async with make_client() as c:
        yield c
