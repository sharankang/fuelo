# Fuelo

A goal-aware, constraint-aware meal app. It works out your daily calorie and
macro targets, recommends dishes you can actually cook from the ingredients and
appliances you have right now (respecting allergies, diet and missing
equipment), estimates nutrition either from a dish's ingredients or from a
photo, keeps your own recipes separate from the ones it suggested, and charts
how your intake tracks against your targets.

Two things shape the whole design. **Nutrition numbers are grounded**, every
figure traces to a USDA FoodData Central row, never to a language model. And
**only one component is machine learning**, the food-photo classifier; targets,
the recommender and nutrition-from-ingredients are plain arithmetic and SQL.

Course project for Co-Op Module 1 (22AI026). Owner: Sharanpreet Kaur.

---

## Stack

| Part | Technology |
| --- | --- |
| App | Flutter (Dart), Riverpod, fl_chart, image_picker. Targets **Android and web** |
| Backend | Python, FastAPI, SQLAlchemy, Alembic |
| Database | PostgreSQL 16 |
| Classifier | PyTorch, MobileNetV2 transfer learning, served behind FastAPI |
| Nutrition data | USDA FoodData Central (SR Legacy) |
| Local deployment | Docker Compose |

iOS is scaffolded but deliberately not built.

## Repo layout

```
fuelo/
  app/        Flutter app (Android + web)
  backend/    FastAPI service: auth, targets, pantry, recommender, nutrition, stats
  ml/         The classifier: training pipeline and the serving stub/model
  data/       Committed datasets and the ETL scripts that produce them
  docs/       Conceptual rationale: formulas, algorithms, data model, deployment
  specs/      The implementation contract: requirements, API, screens, acceptance
```

Read `specs/` for what the system must do and `docs/` for why it does it that
way. `CLAUDE.md` holds the golden rules.

---

## Running it

### 1. Docker Compose (simplest, one command)

Starts Postgres, applies migrations, seeds the database, and serves both the API
and the classifier. Migrations and the seed are idempotent, so this is safe on
every start.

```bash
docker compose up --build
```

| Service | URL |
| --- | --- |
| Backend API | http://localhost:8010 |
| Classifier | http://localhost:8001 |

```bash
curl localhost:8010/      # {"status":"ok"}
curl localhost:8001/      # {"status":"ok","model":"trained"} or "stub"
```

Stop with `docker compose down`, or `down -v` to also drop the database volume.

### 2. Manual backend and Postgres

```bash
# Postgres (Homebrew example)
brew services start postgresql@16 && createdb fuelo

# Backend
python3.12 -m venv backend/.venv
backend/.venv/bin/pip install -r backend/requirements.txt
cp backend/.env.example backend/.env     # then set DATABASE_URL to your user
cd backend
.venv/bin/alembic upgrade head
.venv/bin/python -m app.seed
.venv/bin/uvicorn app.main:app --host 0.0.0.0 --port 8010

# Classifier, in a second terminal
python3.12 -m venv ml/.venv
ml/.venv/bin/pip install -r ml/requirements.txt
ml/.venv/bin/uvicorn service:app --host 0.0.0.0 --port 8001 --app-dir ml
```

Bind to `0.0.0.0` so a physical phone can reach it.

### 3. The app

```bash
cd app && flutter pub get

flutter run -d chrome     # web
flutter run               # Android emulator or a connected device
```

The API base URL is chosen by platform in `app/lib/config.dart`:

| Where | Address | Why |
| --- | --- | --- |
| web | `http://localhost:8010` | The browser reaches the backend directly |
| Android emulator | `http://10.0.2.2:8010` | The emulator's alias for the host's loopback |
| physical phone | `http://192.168.x.x:8010` | On a phone `localhost` is the phone |

Override for one run without editing anything:

```bash
flutter run --dart-define=FUELO_API_BASE_URL=http://192.168.1.50:8010
```

For a physical device, set `_mobileBaseUrl` to your Mac's LAN IP
(`ipconfig getifaddr en0`), with phone and Mac on the same Wi-Fi.

---

## Tests

```bash
cd backend && PYTHONPATH=. .venv/bin/pytest -q    # 27 acceptance tests at API level
cd app && flutter test                            # 11 client-side model tests
cd app && flutter analyze                         # static analysis, whole project
```

Run `flutter analyze` without a path. Scoping it to `lib` skips `test/`, which is
how a broken scaffold test once sat unnoticed for three milestones.

The backend suite covers the acceptance scenarios in `specs/04-acceptance.md`
against its own seeded `fuelo_test` database. The app tests cover parsing and
domain mapping, where a slip would show wrong numbers while every backend test
stayed green.

---

## Model weights

The classifier runs in one of two modes, chosen at startup:

| Mode | When | Confidence |
| --- | --- | --- |
| `trained` | `ml/model/mobilenetv2_fuelo.pt` is present | real softmax probability |
| `stub` | no weights on disk | fixed 0.35 |

**Weights are not committed.** A fresh clone therefore serves the stub, and the
app still works end to end. `GET localhost:8001/` reports which mode is live.

To get the real model, reproduce it (about 11 minutes on an Apple Silicon GPU,
longer on CPU):

```bash
# 1. Dataset shards, about 1.5GB, git-ignored
mkdir -p ml/dataset_raw && cd ml/dataset_raw
BASE=https://huggingface.co/datasets/rajistics/indian_food_images/resolve/main/data
curl -L -o train.parquet $BASE/train-00000-of-00001-dbae6752a5d31c49.parquet
curl -L -o test.parquet  $BASE/test-00000-of-00001-899c7c7e401d279b.parquet
cd ../..

# 2. Explode into an ImageFolder tree
ml/.venv/bin/python ml/prepare_dataset.py

# 3. Train, writing ml/model/
ml/.venv/bin/python ml/train.py

# 4. Per-class accuracy
ml/.venv/bin/python ml/evaluate.py
```

Or drop an existing `mobilenetv2_fuelo.pt` plus its `classes.json` into
`ml/model/` and restart the service. Docker bind-mounts that directory, so no
rebuild is needed.

Reference run: **84.91% top-1, 93.62% top-3** on the 941-image held-out split,
20 classes. Full method, per-class breakdown and the class-to-recipe mapping are
in [`docs/ml-model.md`](docs/ml-model.md).

---

## Running on a physical Android phone (T5.1, open)

Everything is verified on an Android emulator and in Chrome. Signing off the
acceptance scenarios on a physical phone needs two one-time steps on the host:

1. **Port.** Fuelo serves on **8010**, not 8000, because port 8000 was already
   taken on the development machine. The app config already points at 8010.

2. **Firewall.** macOS blocks inbound connections to the serving binary, so the
   LAN IP times out while `localhost` works. Granting the exception needs sudo:

   ```bash
   FW=/usr/libexec/ApplicationFirewall/socketfilterfw
   sudo "$FW" --add     "$(cd backend && .venv/bin/python -c 'import sys; print(sys.executable)')"
   sudo "$FW" --unblock "$(cd backend && .venv/bin/python -c 'import sys; print(sys.executable)')"
   ```

   Under Docker the binary to allow is Docker, not Python. Verify from the host
   before reaching for the phone, since it fails identically for both:

   ```bash
   curl -s "http://$(ipconfig getifaddr en0):8010/"   # expect {"status":"ok"}
   ```

Web needs none of this, so it is the quickest way to demo the full app today.

---

## Documentation

**The contract**, build to it and verify against it:

- [`specs/00-overview.md`](specs/00-overview.md) scope and non-goals
- [`specs/01-requirements.md`](specs/01-requirements.md) numbered requirements with acceptance criteria
- [`specs/02-api.md`](specs/02-api.md) REST contract
- [`specs/03-screens.md`](specs/03-screens.md) screen-by-screen UI spec
- [`specs/04-acceptance.md`](specs/04-acceptance.md) end-to-end scenarios, also the demo script
- [`specs/05-build-plan.md`](specs/05-build-plan.md) ordered tasks and their status

**The rationale**, why it works the way it does:

- [`docs/architecture.md`](docs/architecture.md) components and request flows
- [`docs/data-model.md`](docs/data-model.md) schema and the tick/cross rules
- [`docs/nutrition-rules.md`](docs/nutrition-rules.md) target formulas and data sourcing
- [`docs/recommender-logic.md`](docs/recommender-logic.md) the deterministic filter, ranking and gap-filler
- [`docs/equipment-tagging.md`](docs/equipment-tagging.md) how equipment is derived from recipe steps
- [`docs/ml-model.md`](docs/ml-model.md) the classifier, its accuracy and its limits
- [`docs/deployment.md`](docs/deployment.md) local Docker deployment
- [`docs/conventions.md`](docs/conventions.md) config, base URLs, CORS, testing
- [`SETUP.md`](SETUP.md) the original toolchain runbook
