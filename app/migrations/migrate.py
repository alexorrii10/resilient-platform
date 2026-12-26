"""Applies sql/*.sql in order, once each. Safe to run from several places at the same time."""

import os
import pathlib
import sys
import time

import psycopg

LOCK_ID = 727001
SQL_DIR = pathlib.Path(__file__).parent / "sql"


def connect(dsn: str, deadline_seconds: float = 120) -> psycopg.Connection:
    deadline, delay = time.monotonic() + deadline_seconds, 0.5
    while True:
        try:
            return psycopg.connect(dsn, connect_timeout=5)
        except psycopg.OperationalError as exc:
            if time.monotonic() > deadline:
                raise
            print(
                f"database not ready, retrying in {delay:.1f}s: {type(exc).__name__}",
                flush=True,
            )
            time.sleep(delay)
            delay = min(delay * 2, 10)


def migrate(dsn: str) -> list[str]:
    applied = []
    with connect(dsn) as conn:
        # Transaction-level lock: released on commit or if this process dies.
        conn.execute("SELECT pg_advisory_xact_lock(%s)", (LOCK_ID,))
        conn.execute(
            "CREATE TABLE IF NOT EXISTS schema_migrations "
            "(version text PRIMARY KEY, applied_at timestamptz NOT NULL DEFAULT now())"
        )
        done = {row[0] for row in conn.execute("SELECT version FROM schema_migrations")}
        for path in sorted(SQL_DIR.glob("*.sql")):
            if path.stem in done:
                continue
            conn.execute(path.read_text())
            conn.execute(
                "INSERT INTO schema_migrations (version) VALUES (%s)", (path.stem,)
            )
            applied.append(path.stem)
    return applied


if __name__ == "__main__":
    print("applied:", migrate(os.environ["DATABASE_URL"]) or "nothing", flush=True)
    sys.exit(0)
