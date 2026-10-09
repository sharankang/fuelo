---
type: concept
title: Local deployment
description: Running the whole Fuelo backend stack with Docker Compose on one machine.
tags: [docker, compose, deployment, local]
updated: 2026-09-16
links: [architecture.md, conventions.md, ../SETUP.md]
---

# Local deployment

Everything here runs on one machine. There is no cloud, no account, and nothing
paid. The goal is a single command that gives a working backend and classifier
the Flutter app can talk to, on a laptop that has never run Fuelo before.

## One command

```bash
docker compose up --build
```

That starts three services:

| service | host port | what it does |
| --- | --- | --- |
| `db` | not published | Postgres 16, data in the `fuelo_pgdata` volume |
| `backend` | **8010** | Waits for Postgres, migrates, seeds, serves the API |
| `ml` | 8001 | The classifier, trained model or stub |

Check it is up:

```bash
curl localhost:8010/          # {"status":"ok"}
curl localhost:8001/          # {"status":"ok","model":"trained"}  or  "stub"
curl localhost:8010/catalog/equipment
```

Stop with `docker compose down`. Add `-v` to also drop the database volume and
start from an empty database next time.

## Why the backend migrates and seeds on every start

`backend/entrypoint.sh` runs `alembic upgrade head` and then `python -m app.seed`
before handing over to uvicorn. Both are idempotent: migrations no-op when the
schema is current, and the seed updates rows in place rather than inserting
duplicates. Running them unconditionally is what keeps bring-up to one command
instead of a sequence someone has to remember in the right order.

The entrypoint waits for Postgres first. Compose's `depends_on` healthcheck
already gates the ordering, but the wait loop means the container is also correct
if it is started on its own.

## The model is mounted, not baked in

`ml/model/` is bind-mounted read-only into the classifier container. It is not
copied into the image, for three reasons: the weights are git-ignored so a clone
does not have them, a 9MB binary does not belong in an image layer, and mounting
keeps the stub fallback on the real path rather than a hypothetical one.

So:

- **Weights present** (you ran `ml/train.py`, or copied a `.pt` in):
  `GET :8001/` reports `"model":"trained"` and predictions are real.
- **Weights absent** (fresh clone): it reports `"model":"stub"` and serves the
  deterministic fallback. The app still works end to end.

Nothing else changes. `POST /classify` returns the same shape either way, which
is the point of the fallback. See [ml-model.md](ml-model.md).

## Verified from a cold clone

The one-command bring-up was tested the way someone new would meet it: a fresh
`git clone` into a temporary directory, with no `.env`, no virtualenvs, no model
weights and no database volume.

```bash
git clone <repo> /tmp/fuelo-test && cd /tmp/fuelo-test
docker compose -p fuelocold up -d     # isolated project, so it gets an empty volume
```

Result:

- migrations applied, then `seeded 6 equipment, 107 ingredients, 80 recipes`
- all three services healthy
- signup issued a token, targets computed to 2085 kcal for the reference profile,
  the recommender returned dishes, and `/classify` answered with grounded
  nutrition
- the classifier reported `"model":"stub"`, which is correct: weights are not
  committed, and the stub is the documented fallback

Use `-p` with a distinct project name when testing a clone on a machine that
already runs Fuelo. Without it Compose derives the project from the directory
name, reuses the existing `fuelo_fuelo_pgdata` volume, and the run proves
nothing about a first-time bring-up.

## Running the web app against it

```bash
cd app && flutter run -d chrome
```

The browser calls the API at `localhost:8010`, which the compose stack already
publishes, and CORS already permits any localhost port. Nothing else to set up.

## Pointing the app at it

The container publishes the API on host port **8010**, matching the constant in
`app/lib/config.dart` and the note in [conventions.md](conventions.md). So the
app needs no change when you switch between running uvicorn directly and running
compose.

- Android emulator: `http://10.0.2.2:8010`
- Physical phone: `http://<your Mac's LAN IP>:8010`, same Wi-Fi

Docker publishes on all interfaces, so the LAN case works without extra flags.
The macOS firewall still has to allow inbound connections, and with compose the
binary it prompts about is Docker rather than Python. The check is the same:

```bash
curl -s "http://$(ipconfig getifaddr en0):8010/"   # expect {"status":"ok"}
```

## Configuration

| variable | default | notes |
| --- | --- | --- |
| `DATABASE_URL` | points at the `db` service | set by compose |
| `ML_SERVICE_URL` | `http://ml:8001` | service name, not localhost |
| `FUELO_JWT_SECRET` | `dev-only-change-me` | export it to override |

The default JWT secret is fine for a laptop and not for anything else. Export
`FUELO_JWT_SECRET` before `docker compose up` to change it.

## Rebuilding

Code changes need a rebuild, since the images copy source rather than mounting
it:

```bash
docker compose up --build backend
```

Dependency layers are cached on `requirements.txt`, so a code-only change
rebuilds in seconds.

## What is deliberately not here

- **No cloud.** No AWS, no registry, no managed database.
- **No iOS.** Android only, per CLAUDE.md.
- **The Flutter app is not containerised.** It builds to an APK for Android, and
  for web it is served by the Flutter dev server during development or by any
  static host from `flutter build web`. Either way there is nothing for a
  container to add here, so `.dockerignore` excludes `app/` from the build
  context.
