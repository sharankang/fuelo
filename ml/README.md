# ml/ - the Fuelo dish classifier

The only machine-learning component in Fuelo. Targets, the recommender, and
nutrition-from-ingredients are all deterministic and live in `backend/`.

## Current state: STUB

`service.py` serves `POST /classify` with the final response shape but does not
look at image content. It hashes the uploaded bytes and picks a label
deterministically, so the same image always returns the same dish. Confidence is
a fixed low value, because a stub has not earned any.

This exists so the app can be built and demoed end to end before a model does.
Swapping in the trained model changes `service.py` only.

## Run it

```bash
ml/.venv/bin/uvicorn service:app --host 0.0.0.0 --port 8001 --app-dir ml
```

The backend reaches it at `ML_SERVICE_URL` (see `backend/.env`). The app never
calls this service directly; it always goes through the backend.

## The label contract

`labels.json` maps each classifier label to a `recipe_key` in `data/recipes.json`.
The trained model must emit exactly these labels in this order, because the
service maps a predicted index straight onto a recipe key, and the backend then
looks up that recipe's per-serving nutrition.

## Training

`train.py` is a scaffold, not a trained model. See its docstring for the intended
MobileNetV2 transfer-learning pipeline and what is still needed. A trained CNN is
explicitly out of scope for the MVP (`specs/00-overview.md`).
