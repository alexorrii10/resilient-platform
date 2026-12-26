import logging
import random
import re
import time
import uuid
from contextlib import asynccontextmanager
from datetime import date, datetime
from typing import Annotated, Literal

from fastapi import FastAPI, Header, Request, Response
from fastapi.responses import JSONResponse
from prometheus_client import CONTENT_TYPE_LATEST, generate_latest
from psycopg_pool import PoolTimeout
from pydantic import AwareDatetime, BaseModel, Field, model_validator

from . import db, service
from .config import Settings
from .observability import (
    APP_INFO,
    IN_FLIGHT,
    LATENCY,
    POOL_SIZE,
    POOL_WAITING,
    REQUESTS,
    configure_logging,
    request_id_var,
)

log = logging.getLogger("reservations_api")
INTERNAL_ROUTES = {"/healthz", "/readyz", "/metrics"}
SAFE_REQUEST_ID = re.compile(r"[A-Za-z0-9._-]{1,64}")


class ReservationIn(BaseModel):
    resource_id: uuid.UUID
    customer_name: str = Field(min_length=1, max_length=100)
    starts_at: AwareDatetime
    ends_at: AwareDatetime

    @model_validator(mode="after")
    def check_range(self):
        if self.ends_at <= self.starts_at:
            raise ValueError("ends_at must be after starts_at")
        if (self.ends_at - self.starts_at).total_seconds() > 24 * 3600:
            raise ValueError("a reservation cannot exceed 24 hours")
        return self


class ReservationOut(BaseModel):
    id: uuid.UUID
    resource_id: uuid.UUID
    customer_name: str
    starts_at: datetime
    ends_at: datetime
    status: Literal["confirmed", "cancelled"]
    created_at: datetime


class ResourceAvailability(BaseModel):
    resource_id: uuid.UUID
    name: str
    free_slots: list[datetime]


def error(status: int, code: str, detail: str, **headers: str) -> JSONResponse:
    return JSONResponse({"error": code, "detail": detail}, status, headers=headers)


def create_app(settings: Settings | None = None) -> FastAPI:
    settings = settings or Settings()
    pool = db.create_pool(settings)

    @asynccontextmanager
    async def lifespan(_: FastAPI):
        configure_logging()
        APP_INFO.labels(settings.version).set(1)
        # Do not wait for the database: a Pod must be able to start during a failover.
        await pool.open(wait=False)
        log.info("started", extra={"version": settings.version})
        yield
        await pool.close()
        log.info("stopped")

    app = FastAPI(title="Reservations API", version=settings.version, lifespan=lifespan)
    app.state.pool = pool

    @app.middleware("http")
    async def observe(request: Request, call_next):
        supplied = request.headers.get("x-request-id", "")
        request_id = supplied if SAFE_REQUEST_ID.fullmatch(supplied) else uuid.uuid4().hex
        token = request_id_var.set(request_id)
        started, status = time.perf_counter(), 500
        IN_FLIGHT.inc()
        try:
            if request.url.path not in INTERNAL_ROUTES and random.random() < settings.fault_error_rate:
                response = error(500, "injected_fault", "this version fails on purpose")
            else:
                response = await call_next(request)
            status = response.status_code
            response.headers["x-request-id"] = request_id
            return response
        except Exception:
            log.exception("unhandled error")
            return error(500, "internal_error", "unexpected error", **{"x-request-id": request_id})
        finally:
            IN_FLIGHT.dec()
            elapsed = time.perf_counter() - started
            # The route template, never the raw path: ids would create one series per reservation.
            route = getattr(request.scope.get("route"), "path", "unmatched")
            if status == 500 and route == "unmatched":
                route = "failed"
            if route not in INTERNAL_ROUTES:
                REQUESTS.labels(request.method, route, str(status)).inc()
                LATENCY.labels(request.method, route).observe(elapsed)
                log.info(
                    "request",
                    extra={
                        "method": request.method,
                        "route": route,
                        "status": status,
                        "duration_ms": round(elapsed * 1000, 1),
                    },
                )
            request_id_var.reset(token)

    @app.exception_handler(service.NotFound)
    async def not_found(_, exc):
        return error(404, "not_found", f"{exc} not found")

    @app.exception_handler(service.SlotTaken)
    async def slot_taken(*_):
        return error(409, "slot_taken", "the slot is already reserved")

    @app.exception_handler(service.KeyReused)
    async def key_reused(*_):
        return error(422, "idempotency_key_reused", "this key was used with a different body")

    @app.exception_handler(db.Unavailable)
    async def unavailable(_, exc):
        log.warning("database unavailable", extra={"reason": str(exc)})
        return error(503, "unavailable", "try again shortly", **{"retry-after": "1"})

    @app.post("/reservations", status_code=201, response_model=ReservationOut)
    async def create(
        body: ReservationIn,
        response: Response,
        idempotency_key: Annotated[str | None, Header(min_length=1, max_length=200)] = None,
    ):
        body_hash = service.request_hash(body.model_dump(mode="json"))

        async def work(conn):
            return await service.create_reservation(
                conn, **body.model_dump(), key=idempotency_key, body_hash=body_hash
            )

        reservation, created = await db.run(pool, settings, work, repeatable=idempotency_key is not None)
        if not created:
            response.headers["idempotent-replay"] = "true"
        return reservation

    @app.get("/reservations/{reservation_id}", response_model=ReservationOut)
    async def read(reservation_id: uuid.UUID):
        return await db.run(
            pool, settings, lambda c: service.get_reservation(c, reservation_id), repeatable=True
        )

    @app.delete("/reservations/{reservation_id}", status_code=204)
    async def cancel(reservation_id: uuid.UUID):
        await db.run(pool, settings, lambda c: service.cancel_reservation(c, reservation_id), repeatable=True)

    @app.get("/availability", response_model=list[ResourceAvailability])
    async def availability(business_id: uuid.UUID, day: date):
        return await db.run(
            pool, settings, lambda c: service.availability(c, business_id, day), repeatable=True
        )

    @app.get("/healthz", include_in_schema=False)
    async def healthz():
        # Must not touch the database: restarting the API does not repair PostgreSQL.
        return {"status": "alive"}

    @app.get("/readyz", include_in_schema=False)
    async def readyz():
        try:
            async with pool.connection(timeout=1) as conn:
                await conn.execute("SELECT 1")
        except (PoolTimeout, Exception) as exc:
            return error(503, "not_ready", type(exc).__name__)
        return {"status": "ready"}

    @app.get("/metrics", include_in_schema=False)
    async def metrics():
        stats = pool.get_stats()
        size, idle = stats.get("pool_size", 0), stats.get("pool_available", 0)
        POOL_SIZE.labels("idle").set(idle)
        POOL_SIZE.labels("used").set(size - idle)
        POOL_WAITING.set(stats.get("requests_waiting", 0))
        return Response(generate_latest(), media_type=CONTENT_TYPE_LATEST)

    return app
