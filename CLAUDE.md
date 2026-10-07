# CLAUDE.md - Fuelo

> Primary memory file for Claude Code. Read this first, then `docs/index.md` (the OKF knowledge bundle) and `SETUP.md`. Full feature spec is in `spec.md`.

## What Fuelo is (one line)
A goal-aware, constraint-aware meal recommendation and nutrition-estimation app: it computes the user's daily calorie/macro targets, recommends dishes they can actually cook from the ingredients and appliances they currently have (respecting allergies and diet), estimates nutrition (from ingredients or a food photo), lets them save meals, and charts their nutrition progress over time.

## Owner / context
Sharanpreet Kaur (Roll 2310993929). This is a Co-Op Module-1 course project (course 22AI026), also meant as transferable learning for work at GeekyAnts. It does NOT need to be production-scale - it needs to be correct, demoable, and defensible in a viva.

## Golden rules for building this
1. **Android-first, and web is now a supported target too.** Android (physical phone via USB, hot reload) stays the primary device and the one acceptance is signed off on. Web is a real target, not a someday: it runs in Chrome against the same backend and the same acceptance scenarios. iOS/Xcode remains deferred and unbuilt. Android-first never meant Android-only.
2. **Only ONE machine-learning component exists: the food-photo classifier.** Everything else (targets, recommender, nutrition-from-ingredients) is deterministic - plain arithmetic and SQL queries. Do not introduce ML, RAG, LLMs, or vector search into those paths. See `docs/recommender-logic.md`.
3. **No RAG / OKF inside the shipped app.** The app's data is structured (a Postgres database). OKF is used only as *this* dev-time knowledge bundle (`docs/`).
4. **Nutrition numbers must be grounded**, never guessed by an LLM. They come from a food-composition database (USDA FoodData Central + IFCT). See `docs/nutrition-rules.md`.
5. **Controlled vocabulary for input.** Users tick/cross ingredients and equipment from fixed lists - no free-text ingredient typing. So no fuzzy/semantic matching is needed on the user input path.
6. Keep changes small and runnable. After each milestone, the app should still launch on the Android phone.

## Finalised tech stack (do not swap without asking the owner)
- **App:** Flutter (Dart). One codebase targeting **Android and web**; iOS later. State mgmt: Riverpod. Charts: fl_chart. Image input: image_picker (camera + gallery/upload on Android, file upload on web).
- **Backend:** Python + FastAPI (REST). Uvicorn dev server.
- **ML service:** Python; CNN via transfer learning (start with MobileNetV2). Served behind a FastAPI endpoint. Classifier labels map directly to recipe keys.
- **Database:** PostgreSQL. Migrations via Alembic. ORM: SQLAlchemy.
- **Nutrition data:** USDA FoodData Central (free API/bulk) + IFCT for Indian foods.
- **Recipes:** curated local dataset (seed from a Kaggle recipe set), equipment tags derived from instructions (see `docs/equipment-tagging.md`).
- **Deploy (late, optional):** Docker + AWS. Not needed for the demo.
- **VCS:** git locally (init + commit as you go). No remote during the build; the owner pushes to GitHub from another machine later.

## Target repo layout
```
fuelo/
  app/            # Flutter app (created with: flutter create)
  backend/        # FastAPI service (app logic, recommender, nutrition, auth, stats)
  ml/             # model training + the classify service (+ a stub to start)
  data/           # datasets + seed/ETL scripts (nutrition + recipes + equipment tags)
  docs/           # OKF knowledge bundle (this project's dev-time context)
  CLAUDE.md  SETUP.md  spec.md  .gitignore
```

## Build order (milestones) - do these roughly in sequence
- **M0** Toolchain + scaffold. Follow `SETUP.md`. End state: empty Flutter app runs on the Android phone; FastAPI "hello" responds.
- **M1** Data + schema. Load nutrition data; clean + tag a recipe subset; define Postgres schema + migrations; seed. See `docs/data-model.md`.
- **M2** Backend API. Endpoints: auth, profile+targets, ingredient/equipment catalogs, recommend, nutrition-from-ingredients, saved meals, logs, stats, classify (calls ML). See `docs/architecture.md`.
- **M3** ML classifier. Start with a STUB endpoint returning a fixed/most-likely dish so the app integrates early; train the real MobileNet model afterwards. Map labels to recipe keys.
- **M4** Flutter app. Screens: onboarding/profile, pantry (tick/cross ingredients + equipment), recommendations list + detail, scan (capture/upload) + result, My Meals + Saved Recommendations, stats, settings. Wire to API.
- **M5** Integrate + test on Android (permissions for camera/gallery; the LAN-IP backend gotcha below).
- **M6** Polish; Dockerize; (optional) AWS; record a demo video as a backup.
- **M7** Web target. Enable the web platform, platform-aware API base URL, CORS, cross-platform image upload, and a desktop-width responsiveness pass. iOS/Xcode stays deferred.

## How to run (dev)
- Backend: from `backend/`, `uvicorn app.main:app --reload --host 0.0.0.0 --port 8000` (bind 0.0.0.0 so a physical phone can reach it).
- App on a physical Android phone: enable Developer Options + USB debugging, plug in, `flutter run` from `app/`.
- **Web:** `flutter run -d chrome` from `app/`. A browser on this Mac reaches the backend at `localhost` directly, so the LAN-IP gotcha below does not apply on web, and no firewall exception is needed.
- **LAN-IP gotcha (mobile only):** on a physical phone, `localhost` is the PHONE, not the Mac. The app's API base URL must be the Mac's LAN IP (e.g. `http://192.168.x.x:8000`), phone + Mac on the same Wi-Fi. Keep this in one config constant (see `docs/conventions.md`) so it's a one-line switch between emulator (`10.0.2.2`) and real device.

## Domain rules that are easy to get wrong
- **Tick/cross semantics:** a TICK (have it) is transient and clears next session; a CROSS (exclude) PERSISTS across sessions because it usually means an allergy or a missing appliance. The user removes a cross manually. Applies to both ingredients and equipment. See `docs/data-model.md`.
- **Recommendation = deterministic filter + rank.** Feasible dish = uses no crossed/allergen ingredient AND needs no unavailable appliance. Rank by ingredient-match ratio + goal fit. Gap-filler surfaces dishes 1-2 ingredients short. See `docs/recommender-logic.md`.
- **Photo path degrades gracefully:** capture OR upload an existing image; classifier runs server-side; result is shown as an *estimate* per standard serving.

## When in doubt
Prefer the simplest deterministic solution. Ask the owner before adding a dependency, changing the stack, or introducing any AI/ML beyond the photo classifier.

## Writing style (applies to everything you produce)
- **Do not use em dashes (—) anywhere.** Use hyphens or commas / restructure the sentence instead. This applies to code comments, docs, commit messages, and all user-facing UI copy and strings.
- Keep prose plain and direct.

## Specs are the contract (spec-driven build)
- `specs/` is the authoritative implementation contract. Build to it and verify against its acceptance criteria. Read order: `specs/00-overview.md`, `01-requirements.md`, `02-api.md`, `03-screens.md`, `04-acceptance.md`, `05-build-plan.md`.
- `docs/` is conceptual rationale (formulas, algorithm design). Specs reference it; when a formula or rule is needed, docs is its home.
- Work milestone by milestone through `specs/05-build-plan.md`. A task is done only when its referenced requirements (FR-#) and acceptance scenarios (A#) pass on a physical Android phone.
- If a spec is ambiguous or looks wrong, stop and ask the owner. Do not silently deviate from the contract.
