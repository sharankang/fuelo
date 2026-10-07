---
type: concept
title: Conventions
description: Coding conventions, configuration, and the API base-URL handling.
tags: [conventions, config, dev]
updated: 2026-09-16
links: [architecture.md]
---

# Conventions

## Config / secrets
- Backend config via `pydantic-settings` reading `backend/.env` (DATABASE_URL, ML_SERVICE_URL). Never hard-code secrets; `.env` is git-ignored.
- App config in one `lib/config.dart` (or similar) with a single `apiBaseUrl` constant.

## API base URL (selected by platform)
`app/lib/config.dart` picks the address from the platform, so one build setting
covers all three cases:

| where | address | why |
| --- | --- | --- |
| **web** | `http://localhost:8010` | A browser on this Mac reaches the backend directly. Nothing crosses the network boundary, so no LAN IP and no firewall exception. |
| **Android emulator** | `http://10.0.2.2:8010` | The emulator's alias for the host's loopback. |
| **physical phone** | `http://192.168.x.x:8010` | On a phone `localhost` is the phone. Find the Mac's IP with `ipconfig getifaddr en0`; phone and Mac on the same Wi-Fi. |

Run uvicorn with `--host 0.0.0.0` so a phone can connect, or use
`docker compose up`, which publishes 8010 already. A one-off override needs no
edit: `flutter run --dart-define=FUELO_API_BASE_URL=http://host:8010`.

### CORS applies to web only
A browser blocks a cross-origin call unless the API allows the origin, and the
web app is served from a different port than the API. `CORSMiddleware` in
`backend/app/main.py` permits any localhost port by default, configurable via
`CORS_ALLOW_ORIGINS` and `CORS_ALLOW_ORIGIN_REGEX`. Android sends no Origin
header, so none of this affects the phone.

## Style
- Backend: FastAPI + SQLAlchemy; pydantic schemas for every request/response; thin routers, logic in `services/`.
- App: Flutter + Riverpod; feature-first folder structure under `lib/features/`; fl_chart for stats; image_picker for capture+upload.
- Commit locally after each working step. Small, runnable increments.

## Testing

Three suites, each covering what the others cannot:

```bash
# Backend: the acceptance scenarios at API level, against its own seeded database
cd backend && PYTHONPATH=. .venv/bin/pytest -q

# App: client-side parsing and domain rules, no device needed
cd app && flutter test

# App: static analysis over the WHOLE project, not just lib/
cd app && flutter analyze
```

`flutter analyze` without a path matters. Scoping it to `lib` hides breakage in
`test/`, which is how the default scaffold counter test sat broken from M4 until
M7 was already finished.

The app tests deliberately cover parsing and domain mapping rather than widgets:
a parsing slip would show wrong numbers or log the wrong meal while every backend
test stayed green, which is the failure the Python suite structurally cannot see.

Beyond the suites:
- Test on a physical Android phone throughout (hot reload). Defer iOS to the end.
- Web runs the same scenarios in Chrome, see [deployment.md](deployment.md).
- Add a backend health route (`GET /`) and hit it from the phone before wiring
  real screens.

## Local ports and the firewall (found during M2)

Fuelo runs on **port 8010**, not 8000. Port 8000 on this Mac is held by an
unrelated SSH tunnel, so the backend moved off it. The port appears in exactly
two places: `app/lib/config.dart` and the uvicorn command.

```bash
# backend
backend/.venv/bin/uvicorn app.main:app --host 0.0.0.0 --port 8010   # from backend/
# classifier
ml/.venv/bin/uvicorn service:app --host 0.0.0.0 --port 8001         # from ml/
```

### The phone also needs a firewall exception
Binding to `0.0.0.0` is necessary but not sufficient. The macOS application
firewall blocks inbound connections to the Python binary, so loopback answers
while the LAN IP times out, and a phone sees the same timeout. Granting the
exception needs sudo:

```bash
FW=/usr/libexec/ApplicationFirewall/socketfilterfw
sudo "$FW" --add    "$(cd backend && .venv/bin/python -c 'import sys; print(sys.executable)')"
sudo "$FW" --unblock "$(cd backend && .venv/bin/python -c 'import sys; print(sys.executable)')"
```

Verify from the Mac before reaching for the phone, since this fails the same way
for both:

```bash
curl -s "http://$(ipconfig getifaddr en0):8010/"   # expect {"status":"ok"}
```
