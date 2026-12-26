"""Connection pool and the retry policy used while PostgreSQL fails over."""

import asyncio
import logging
import random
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


def create_pool(settings: Settings) -> AsyncConnectionPool:
    return AsyncConnectionPool(
        settings.database_url,
        min_size=2,
        max_size=settings.pool_size,
        timeout=settings.pool_timeout,
        max_lifetime=600,
        reconnect_timeout=30,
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
