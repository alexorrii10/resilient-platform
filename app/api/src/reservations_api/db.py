"""Connection pool and the retry policy used while PostgreSQL fails over."""

import asyncio
import logging
import random
import time
from collections.abc import Awaitable, Callable

import psycopg
from psycopg.rows import dict_row
from psycopg_pool import AsyncConnectionPool, PoolTimeout

from .config import Settings

log = logging.getLogger(__name__)

# Rolled back by PostgreSQL, so running the transaction again is always safe.
ROLLED_BACK = (
    psycopg.errors.DeadlockDetected,
    psycopg.errors.SerializationFailure,
    psycopg.errors.ReadOnlySqlTransaction,  # we are still talking to the old primary
)


class Unavailable(Exception):
    """The database could not answer in time. The client may retry."""


def create_pool(settings: Settings, url: str) -> AsyncConnectionPool:
    return AsyncConnectionPool(
        url,
        min_size=2,
        max_size=settings.pool_size,
        timeout=settings.pool_timeout,
        max_lifetime=600,
        # The pool doubles its wait after each failed attempt. With the default limit (5 minutes) it was
        # still asleep up to 30 s after the new primary was ready (experiment 3). Giving up early means
        # that the next request triggers a fresh attempt.
        reconnect_timeout=3,
        # Detects connections broken by a failover before handing them to a request.
        check=AsyncConnectionPool.check_connection,
        kwargs={
            "row_factory": dict_row,
            "connect_timeout": 2,
            # A dead node never sends a reset; without these a query could hang for minutes.
            "keepalives_idle": 5,
            "keepalives_interval": 2,
            "keepalives_count": 2,
            "tcp_user_timeout": 4000,
            # Deliberately no statement_timeout: if it fired while COMMIT waits for the
            # synchronous replica, PostgreSQL would report success with a mere warning and we
            # would confirm a reservation that exists on one node only.
            "options": "-c lock_timeout=2000 -c idle_in_transaction_session_timeout=10000",
        },
        open=False,
    )


async def run[T](
    pool: AsyncConnectionPool,
    settings: Settings,
    work: Callable[[psycopg.AsyncConnection], Awaitable[T]],
    *,
    repeatable: bool,
) -> T:
    """Runs `work` in a transaction with growing waits between attempts.

    `repeatable` says whether it may run again after losing the connection. At that point we do
    not know if COMMIT happened, so it is only true for reads and for idempotent writes.
    """
    delay = 0.1
    try:
        async with asyncio.timeout(settings.request_timeout):
            while True:
                try:
                    async with pool.connection() as conn:
                        try:
                            async with conn.transaction():
                                return await work(conn)
                        except psycopg.errors.ReadOnlySqlTransaction:
                            await conn.close()  # the pool replaces it, now through the new primary
                            raise
                except ROLLED_BACK as exc:
                    log.warning("transaction rolled back, retrying", extra={"error": type(exc).__name__})
                except psycopg.errors.LockNotAvailable as exc:
                    raise Unavailable("lock timeout") from exc
                except PoolTimeout as exc:
                    raise Unavailable("no database connection available") from exc
                except (psycopg.OperationalError, psycopg.InterfaceError) as exc:
                    if not repeatable:
                        raise Unavailable("connection lost") from exc
                    log.warning("connection lost, retrying", extra={"error": type(exc).__name__})
                await asyncio.sleep(delay * random.uniform(0.5, 1.5))
                delay = min(delay * 2, 1.0)
    except TimeoutError as exc:
        raise Unavailable("request timeout") from exc


class Database:
    """The primary for everything and, only while it does not answer, the replicas for reads."""

    RETRY_PRIMARY_AFTER = 2.0

    def __init__(self, settings: Settings):
        self.settings = settings
        self.primary = create_pool(settings, settings.database_url)
        self.replicas = (
            create_pool(settings, settings.database_read_url) if settings.database_read_url else None
        )
        self._primary_down_until = 0.0
        self.connected_once = False

    async def open(self) -> None:
        # Do not wait for the database: a Pod must be able to start during a failover.
        await self.primary.open(wait=False)
        if self.replicas:
            await self.replicas.open(wait=False)

    async def close(self) -> None:
        await self.primary.close()
        if self.replicas:
            await self.replicas.close()

    async def write[T](
        self, work: Callable[[psycopg.AsyncConnection], Awaitable[T]], *, repeatable: bool
    ) -> T:
        return await run(self.primary, self.settings, work, repeatable=repeatable)

    async def read[T](self, work: Callable[[psycopg.AsyncConnection], Awaitable[T]]) -> tuple[T, bool]:
        """Returns (result, stale). `stale` means it came from a replica and may be slightly behind."""
        if self.replicas is None:
            return await run(self.primary, self.settings, work, repeatable=True), False
        if time.monotonic() >= self._primary_down_until:
            try:
                async with self.primary.connection(timeout=0.5) as conn, conn.transaction():
                    return await work(conn), False
            except (PoolTimeout, psycopg.OperationalError, psycopg.InterfaceError) as exc:
                log.warning("primary unavailable, reading from replicas", extra={"error": type(exc).__name__})
                self._primary_down_until = time.monotonic() + self.RETRY_PRIMARY_AFTER
        return await run(self.replicas, self.settings, work, repeatable=True), True

    async def ready(self) -> bool:
        """True once the database has been reached for the first time, and from then on.

        Every copy depends on the same database. If readiness followed it, a failover would remove all
        of them at once: no copy left to serve reads, and extra seconds to return once it is over.
        """
        if not self.connected_once:
            for pool in filter(None, (self.primary, self.replicas)):
                try:
                    async with pool.connection(timeout=0.5) as conn:
                        await conn.execute("SELECT 1")
                    self.connected_once = True
                    break
                except PoolTimeout, psycopg.Error:
                    continue
        return self.connected_once
