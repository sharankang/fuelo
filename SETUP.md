# SETUP.md - Fuelo build runbook (Android-first)

This is the step-by-step an agent (or a human) follows to go from an empty folder to a running app on a physical Android phone. macOS assumed. iOS/Xcode is intentionally deferred to the very end (see M6 in CLAUDE.md).

## Interactive touchpoints (a human must do these)
- `sudo` commands will prompt for the Mac password.
- Xcode (only needed much later for iOS) installs from the App Store, or via `xcodes` with an Apple ID login.
- Plugging in the Android phone + tapping "Allow USB debugging" on the phone.
Everything else can be scripted.

## M0.1 - Toolchain (Android-only for now)
```bash
# Homebrew (if missing)
/bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)"

# Core tools
brew install git python postgresql@16
brew install --cask flutter
brew install --cask android-studio     # provides the Android SDK + emulator
brew services start postgresql@16
```
Open Android Studio once to run its SDK setup wizard (installs the Android SDK + platform tools). Then:
```bash
flutter doctor                 # work down the list until Android + Flutter are green
flutter doctor --android-licenses   # accept all (pipe `yes` if scripting)
```
Do NOT install Xcode yet. `flutter doctor` will show iOS/Xcode as unavailable - that is fine for Android-first development.

## M0.2 - Verify
```bash
flutter --version
python3 --version   # 3.11+
psql --version
git --version
```

## M0.3 - Scaffold the repo
From the project root (`fuelo/`):
```bash
# Flutter app
flutter create --org com.fuelo --platforms=android,ios app

# Backend
python3 -m venv backend/.venv
source backend/.venv/bin/activate
pip install fastapi "uvicorn[standard]" sqlalchemy alembic psycopg2-binary pydantic-settings python-dotenv
# create backend/app/main.py with a GET / -> {"status":"ok"} route (see docs/architecture.md)

# ML (stub first)
python3 -m venv ml/.venv

# git (local only; no remote yet)
git init && git add -A && git commit -m "chore: scaffold Fuelo (Flutter app + FastAPI backend)"
```

## M0.4 - Database
```bash
createdb fuelo            # local Postgres db
# configure backend/.env with: DATABASE_URL=postgresql+psycopg2://<mac-user>@localhost:5432/fuelo
```
Schema + migrations come in M1 (see docs/data-model.md).

## M0.5 - Run "hello world" on the Android phone
1. On the phone: Settings -> About -> tap "Build number" 7x to unlock Developer Options; enable **USB debugging**.
2. Plug the phone into the Mac; approve the "Allow USB debugging" prompt on the phone.
3. Confirm it's seen: `flutter devices` (the phone should be listed).
4. Backend (bind to all interfaces so the phone can reach it):
   ```bash
   source backend/.venv/bin/activate
   uvicorn app.main:app --reload --host 0.0.0.0 --port 8000
   ```
5. Find the Mac's LAN IP: `ipconfig getifaddr en0` (Wi-Fi). Put `http://<that-ip>:8000` in the app's API base-URL config (see docs/conventions.md). Phone + Mac must be on the same Wi-Fi.
6. App: `cd app && flutter run`. It builds and installs onto the phone with hot reload.

End state of M0: the Flutter starter app runs on the phone and can hit the FastAPI `/` endpoint over the LAN.

## Running the backend with Docker (optional, entirely local)

Everything above runs the backend and classifier directly from their virtualenvs,
which is the fastest loop while developing. If you would rather not think about
Postgres, migrations and seeding, Docker does the whole lot in one command:

```bash
docker compose up --build
```

That starts Postgres, waits for it, applies migrations, seeds the database, and
serves both the API (host port **8010**) and the classifier (host port 8001).
Migrations and the seed are idempotent, so this is safe on every start.

```bash
curl localhost:8010/     # {"status":"ok"}
curl localhost:8001/     # {"status":"ok","model":"trained"} or "stub"
```

The app needs no change: the container publishes on 8010, the same port
`app/lib/config.dart` already points at. Stop with `docker compose down`, or
`docker compose down -v` to also wipe the database volume.

The trained model is bind-mounted rather than baked into the image. If
`ml/model/` is empty, which is the case on a fresh clone since weights are
git-ignored, the classifier serves the documented stub and the app still works
end to end.

Nothing in this touches a cloud or paid service. Full detail in
[docs/deployment.md](docs/deployment.md).

## Running on web

```bash
cd app && flutter run -d chrome
```

The browser reaches the backend at `http://localhost:8010` directly, so there is
no LAN IP to find and no macOS firewall exception needed. That is the whole
difference from the phone path; everything else is the same build.

If the web platform files are ever missing from a fresh clone, recreate them
with `flutter create --platforms=web .` from `app/`.

## After M0
Proceed through M1..M6 in CLAUDE.md. Keep the app runnable on the phone after each milestone. Commit locally after each working step.
