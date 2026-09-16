# ml/ - the Fuelo dish classifier

The only machine-learning component in Fuelo. Targets, the recommender, and
nutrition-from-ingredients are all deterministic and live in `backend/`.

The classifier only ever names the dish. Its nutrition numbers come from the
recipe it maps onto, aggregated from USDA composition data by the backend, so no
figure originates from the model (NFR-1).

## Two serving modes

`service.py` picks its mode at startup:

| mode | when | confidence |
| --- | --- | --- |
| `trained` | `ml/model/mobilenetv2_fuelo.pt` is present | real softmax probability |
| `stub` | no weights on disk, or torch missing | fixed 0.35 |

Check which is live with `curl localhost:8001/` and read the `model` field.

The stub is the automatic fallback, not dead code. Weights are git-ignored, so a
fresh clone serves the stub and the app keeps working end to end until someone
trains or fetches a model.

## Reproducing the model

```bash
# 1. Download the dataset shards (about 1.5GB, git-ignored)
mkdir -p ml/dataset_raw && cd ml/dataset_raw
BASE=https://huggingface.co/datasets/rajistics/indian_food_images/resolve/main/data
curl -L -o train.parquet $BASE/train-00000-of-00001-dbae6752a5d31c49.parquet
curl -L -o test.parquet  $BASE/test-00000-of-00001-899c7c7e401d279b.parquet

# 2. Explode them into an ImageFolder tree
ml/.venv/bin/python ml/prepare_dataset.py

# 3. Train (Apple GPU via MPS is used automatically when available)
ml/.venv/bin/python ml/train.py
```

Outputs land in `ml/model/`: `mobilenetv2_fuelo.pt` (weights), `classes.json`
(the class order), and `metrics.json` (accuracy and run settings).

Accuracy, the dataset, and the full class-to-recipe mapping are recorded in
[`docs/ml-model.md`](../docs/ml-model.md).

## Run the service

```bash
ml/.venv/bin/uvicorn service:app --host 0.0.0.0 --port 8001 --app-dir ml
```

The backend reaches it at `ML_SERVICE_URL` (see `backend/.env`). The app never
calls this service directly; it always goes through the backend, which is what
lets the backend attach grounded nutrition to the prediction.

## The label contract

`labels.json` maps each `dataset_class` to a human `label` and a `recipe_key` in
`data/recipes.json`. Two invariants matter:

- **Order is the model's output order.** It is alphabetical by `dataset_class`,
  matching how `torchvision.ImageFolder` sorts class folders. Reordering this
  file after training would remap every prediction onto the wrong recipe.
- **Every `recipe_key` must exist.** `train.py` asserts the folder order against
  this file before training, and `service.py` prefers the `classes.json` written
  beside the weights over `labels.json`, so an edit after training degrades to
  the stub rather than silently mispredicting.
