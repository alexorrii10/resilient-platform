# syntax=docker/dockerfile:1
FROM python:3.14.7-slim-trixie@sha256:51dafde81dbdb6ebde285137a295cf18a47ca95234fe388a343719cb97305b3d AS base
ENV PYTHONDONTWRITEBYTECODE=1 PYTHONUNBUFFERED=1 PATH=/venv/bin:$PATH

FROM base AS build
RUN python -m venv /venv
COPY api/requirements.txt /tmp/requirements.txt
RUN pip install --no-cache-dir --disable-pip-version-check --no-deps -r /tmp/requirements.txt \
 && pip uninstall -y pip

FROM base AS runtime
RUN useradd --uid 10001 --no-create-home --shell /usr/sbin/nologin app \
 && pip uninstall -y pip
COPY --from=build /venv /venv
USER 10001:10001

FROM runtime AS notifier
COPY notifier/notifier.py /app/notifier.py
EXPOSE 9000
CMD ["python", "/app/notifier.py"]

FROM runtime AS migrations
COPY migrations /app
CMD ["python", "/app/migrate.py"]

FROM runtime AS api
COPY api/src /app
WORKDIR /app
# FAULT_ERROR_RATE > 0 builds the defective version used to test the automatic rollback.
ARG APP_VERSION=dev FAULT_ERROR_RATE=0
ENV APP_VERSION=$APP_VERSION FAULT_ERROR_RATE=$FAULT_ERROR_RATE
EXPOSE 8000
# keep-alive must outlast Envoy's idle timeout (30 s). With uvicorn's default of 5 s, the API sometimes
# closed a connection just as Envoy reused it, and the client received a 503 (experiment 8).
# exec form: uvicorn is PID 1 and receives SIGTERM, then finishes the requests in progress.
CMD ["uvicorn", "--factory", "reservations_api.main:create_app", "--host", "0.0.0.0", "--port", "8000", "--no-access-log", "--timeout-graceful-shutdown", "20", "--timeout-keep-alive", "75"]
