# Fuelo backend: FastAPI over Postgres.
FROM python:3.12-slim

# psycopg2-binary ships its own libpq, so no build toolchain is needed. curl is
# here only so the compose healthcheck can probe the service.
RUN apt-get update \
 && apt-get install -y --no-install-recommends curl \
 && rm -rf /var/lib/apt/lists/*

ENV PYTHONUNBUFFERED=1 \
    PYTHONDONTWRITEBYTECODE=1 \
    PIP_NO_CACHE_DIR=1

WORKDIR /srv

# Requirements first so the dependency layer is cached across code edits.
COPY backend/requirements.txt /srv/backend/requirements.txt
RUN pip install --no-cache-dir -r /srv/backend/requirements.txt

# The seed reads data/ and ml/labels.json, and the classify router reads
# ml/labels.json too, so both come along. Model weights do not: the backend
# never loads them, it calls the classifier service.
COPY backend/ /srv/backend/
COPY data/ /srv/data/
COPY ml/labels.json /srv/ml/labels.json

WORKDIR /srv/backend
EXPOSE 8000

# entrypoint.sh waits for Postgres, migrates, seeds, then execs uvicorn.
ENTRYPOINT ["/srv/backend/entrypoint.sh"]
