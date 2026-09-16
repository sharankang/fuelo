---
type: concept
title: Architecture
description: Fuelo components and how a request flows through them.
tags: [architecture, backend, ml, flutter]
updated: 2026-09-16
links: [data-model.md, recommender-logic.md, nutrition-rules.md, conventions.md]
---

# Architecture

## Components
- **Flutter app** (`app/`) — the only client. Talks to the backend over REST/JSON. State via Riverpod; charts via fl_chart; images via image_picker.
- **FastAPI backend** (`backend/`) — all business logic: auth, profile+targets, ingredient/equipment catalogs, the recommender, nutrition-from-ingredients, saved meals, logs, stats. Talks to Postgres via SQLAlchemy.
- **ML service** (`ml/`) — a separate Python service exposing `POST /classify` (image -> dish label + confidence). Start as a STUB; swap in the real MobileNet model later. The backend calls it; the app never calls it directly.
- **PostgreSQL** — single source of truth for all runtime data (see [data-model.md](data-model.md)).

## Request flows (examples)
- **Recommendations:** app sends the user's ticked/crossed ingredients + equipment + goal budget -> backend runs the deterministic filter+rank ([recommender-logic.md](recommender-logic.md)) against Postgres -> returns ranked dishes with per-serving nutrition.
- **Photo nutrition:** app uploads an image (captured or picked) -> backend stores it, calls the ML service `POST /classify` -> maps the returned label to a recipe key -> looks up per-serving nutrition ([nutrition-rules.md](nutrition-rules.md)) -> returns a labelled estimate.
- **Nutrition from ingredients:** pure backend lookup+aggregate over the food-composition tables; no ML.

## Key boundaries
- The ONLY ML in the system is the classifier. Targets, recommendation, and ingredient-nutrition are deterministic.
- No RAG/OKF/LLM/vector-search at runtime. Input is controlled-vocabulary, so no fuzzy matching is needed on user input.
- API base URL is a single config constant in the app (emulator vs physical phone); see [conventions.md](conventions.md).

## Suggested backend module layout
```
backend/app/
  main.py            # FastAPI app + router include
  config.py          # settings (DATABASE_URL, ML_SERVICE_URL) via pydantic-settings
  db.py              # SQLAlchemy engine/session
  models/            # ORM models (see data-model.md)
  schemas/           # pydantic request/response models
  routers/           # auth, profile, catalog, recommend, nutrition, meals, stats, classify
  services/          # targets.py, recommender.py, nutrition.py
```
