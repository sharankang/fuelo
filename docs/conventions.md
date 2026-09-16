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

## API base URL (the physical-phone gotcha)
- Android **emulator** reaches the Mac's localhost at `http://10.0.2.2:8000`.
- A **physical phone** must use the Mac's LAN IP, e.g. `http://192.168.x.x:8000` (find via `ipconfig getifaddr en0`); phone + Mac on the same Wi-Fi.
- Keep this as one switchable constant so moving between emulator and real device is a one-line change. Run uvicorn with `--host 0.0.0.0` so the phone can connect.

## Style
- Backend: FastAPI + SQLAlchemy; pydantic schemas for every request/response; thin routers, logic in `services/`.
- App: Flutter + Riverpod; feature-first folder structure under `lib/features/`; fl_chart for stats; image_picker for capture+upload.
- Commit locally after each working step. Small, runnable increments.

## Testing
- Test on a physical Android phone throughout (hot reload). Defer iOS to the end.
- Add a backend health route (`GET /`) and hit it from the phone before wiring real screens.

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
