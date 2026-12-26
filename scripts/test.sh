#!/usr/bin/env bash
# Starts a disposable PostgreSQL and runs the test files in parallel, each with its own database.
. "$(dirname "$0")/env.sh"
[ -d .venv ] || { python3 -m venv .venv; .venv/bin/pip install -q -r app/api/requirements-dev.txt; }
name=rp-test-db-$$; trap 'docker rm -f $name >/dev/null 2>&1' EXIT
docker run -d --name "$name" -e POSTGRES_PASSWORD=postgres -p 127.0.0.1:55432:5432 postgres:18.7 >/dev/null
for _ in $(seq 60); do docker exec "$name" pg_isready -q -h 127.0.0.1 && break; sleep 0.5; done
docker exec "$name" psql -qU postgres -h 127.0.0.1 -c "CREATE ROLE api LOGIN PASSWORD 'test'" 2>/dev/null
cd app/api; pids=()
for f in tests/test_*.py; do ../../.venv/bin/pytest -q "$f" & pids+=($!); done
rc=0; for p in "${pids[@]}"; do wait "$p" || rc=1; done; exit $rc
