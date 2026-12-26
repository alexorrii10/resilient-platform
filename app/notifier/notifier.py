"""Reads the outbox and simulates sending notices. Nothing leaves the cluster.

Delivery is at least once: if the process dies between sending and committing, the notice is sent
again. The outbox id travels with it so that a real recipient could discard the repetition.
"""

import json
import logging
import os
import random
import signal
import threading

import psycopg
from prometheus_client import Counter, Gauge, start_http_server

SENT = Counter("notifier_sent_total", "Simulated notices", ["event_type"])
PENDING = Gauge("notifier_outbox_pending", "Events waiting to be sent")
FAILURES = Counter(
    "notifier_database_errors_total", "Lost connections or failed batches"
)
BATCH = 100
log = logging.getLogger("notifier")


def process_batch(conn: psycopg.Connection, send) -> int:
    with conn.transaction():
        # SKIP LOCKED lets several copies share the work without sending the same event twice.
        rows = conn.execute(
            "SELECT id, event_type, reservation_id FROM outbox WHERE processed_at IS NULL "
            "ORDER BY id LIMIT %s FOR UPDATE SKIP LOCKED",
            (BATCH,),
        ).fetchall()
        for outbox_id, event_type, reservation_id in rows:
            send(outbox_id, event_type, reservation_id)
        if rows:
            conn.execute(
                "UPDATE outbox SET processed_at = now() WHERE id = ANY(%s)",
                ([r[0] for r in rows],),
            )
    for _, event_type, _ in rows:
        SENT.labels(event_type).inc()
    return len(rows)


def simulate_send(outbox_id, event_type, reservation_id) -> None:
    log.info(
        json.dumps(
            {
                "message": "notice sent (simulated)",
                "outbox_id": outbox_id,
                "event_type": event_type,
                "reservation_id": str(reservation_id),
            }
        )
    )


def main() -> None:
    logging.basicConfig(level=logging.INFO, format="%(message)s")
    stop = threading.Event()
    for sig in (signal.SIGTERM, signal.SIGINT):
        signal.signal(sig, lambda *_: stop.set())
    start_http_server(int(os.environ.get("METRICS_PORT", "9000")))
    delay = 1.0
    while not stop.is_set():
        try:
            with psycopg.connect(
                os.environ["DATABASE_URL"],
                connect_timeout=3,
                autocommit=True,
                keepalives_idle=5,
                keepalives_interval=2,
                keepalives_count=2,
            ) as conn:
                delay = 1.0
                while not stop.is_set():
                    if process_batch(conn, simulate_send) < BATCH:
                        PENDING.set(
                            conn.execute(
                                "SELECT count(*) FROM outbox WHERE processed_at IS NULL"
                            ).fetchone()[0]
                        )
                        stop.wait(1)
        except psycopg.Error as exc:
            FAILURES.inc()
            log.warning(
                json.dumps(
                    {
                        "message": "database error, retrying",
                        "error": type(exc).__name__,
                        "wait_seconds": round(delay, 1),
                    }
                )
            )
            stop.wait(delay * random.uniform(0.5, 1.5))
            delay = min(delay * 2, 30)


if __name__ == "__main__":
    main()
