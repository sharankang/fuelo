#!/usr/bin/env bash
# Bring the backend up from nothing: wait for Postgres, migrate, seed, serve.
#
# Migrations and the seed are both idempotent, so this is safe on every start,
# not just the first. That is what makes "docker compose up" a single command
# rather than a sequence a person has to remember.
set -euo pipefail

echo "[fuelo] waiting for the database..."
python - <<'PY'
import os, sys, time
import psycopg2

url = os.environ["DATABASE_URL"].replace("postgresql+psycopg2://", "postgresql://")
deadline = time.time() + 90
while True:
    try:
        psycopg2.connect(url).close()
        print("[fuelo] database is up")
        break
    except psycopg2.OperationalError as error:
        if time.time() > deadline:
            sys.exit(f"[fuelo] database never became reachable: {error}")
        time.sleep(1)
PY

echo "[fuelo] applying migrations..."
alembic upgrade head

echo "[fuelo] seeding..."
python -m app.seed

echo "[fuelo] starting the API on port 8000"
exec uvicorn app.main:app --host 0.0.0.0 --port 8000
