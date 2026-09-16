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
