"""Photo nutrition path (FR-12, A8).

Flow, per docs/architecture.md: the app uploads an image, the backend forwards it
to the ML service, maps the returned recipe_key onto a recipe, and looks up that
recipe's per-serving nutrition from the composition tables.

The nutrition never comes from the classifier. The classifier only names the
dish; the numbers come from the same grounded aggregation every other path uses
(NFR-1). That is also why the response is flagged estimate=true: the dish label
is a guess and the serving is a standard one, so the figures describe a standard
serving of the predicted dish, not the food in the photo.

If the ML service is unreachable the request still succeeds, using the same
deterministic fallback the service itself implements. The photo path is meant to
degrade gracefully rather than fail the whole screen.
"""

import hashlib
import json
import pathlib

import httpx
from fastapi import APIRouter, Depends, File, HTTPException, UploadFile, status
from pydantic import BaseModel
from sqlalchemy import select
from sqlalchemy.orm import Session

from app.config import settings
from app.db import get_db
from app.deps import get_current_user
from app.models import Recipe, User
from app.routers.nutrition import to_out
from app.schemas.nutrition import NutritionValueOut
from app.services.nutrition import recipe_totals

router = APIRouter(tags=["classify"])

_LABELS_PATH = pathlib.Path(__file__).resolve().parents[3] / "ml" / "labels.json"
_LABELS = json.loads(_LABELS_PATH.read_text())["labels"]

CLASSIFY_TIMEOUT_SECONDS = 8.0
MAX_IMAGE_BYTES = 10 * 1024 * 1024

# Below this, the prediction is reported as unsure rather than as the dish.
#
# The model knows twenty dishes and nothing else, but softmax always sums to
# one, so a photo of something it has never seen still comes back with a
# confident-looking number. A salad scored 0.69 and was presented as an
# identification. The threshold is what stops that.
#
# Chosen from the validation set, not picked by feel (ml/threshold.py):
#
#   threshold   accuracy of what it keeps   share sent to unsure
#     0.60              96.9%                      28.9%
#     0.70              98.3%                      38.4%
#     0.75              98.7%                      43.0%
#     0.80              98.8%                      47.9%
#     0.90              99.4%                      64.3%
#
# 0.75 is the knee. Accuracy above it is 98.7%, and it sits clear of the 90th
# percentile of wrong predictions, which is 0.662, so most mistakes fall below
# it. Going higher buys almost no accuracy and sends far more honest
# predictions to the unsure path, which would make the feature feel broken.
#
# This lives here rather than in the app so the policy has one home, and the
# app renders what it is told.
LOW_CONFIDENCE_THRESHOLD = 0.75


class ClassifyOut(BaseModel):
    label: str
    # The recipe the prediction resolved to. The lookup happens here anyway to
    # compute per_serving, so returning the id spares every client from
    # rediscovering it; there is no key-based recipe endpoint to do that with.
    recipe_id: int | None
    recipe_key: str | None
    confidence: float
    # Whether the prediction is strong enough to show as an identification.
    # False means "this may not be a dish Fuelo knows", and the app says so
    # instead of naming the dish as if it were sure.
    confident: bool
    per_serving: NutritionValueOut
    estimate: bool = True


def _local_fallback(payload: bytes) -> tuple[str, str, float]:
    """Mirror of the stub in ml/service.py, used when that service is unreachable."""
    index = int(hashlib.sha256(payload).hexdigest(), 16) % len(_LABELS)
    chosen = _LABELS[index]
    return chosen["label"], chosen["recipe_key"], 0.35


async def _predict(payload: bytes, filename: str, content_type: str) -> tuple[str, str, float]:
    url = f"{settings.ml_service_url.rstrip('/')}/classify"
    try:
        async with httpx.AsyncClient(timeout=CLASSIFY_TIMEOUT_SECONDS) as client:
            response = await client.post(
                url, files={"image": (filename, payload, content_type)}
            )
            response.raise_for_status()
            body = response.json()
            return body["label"], body["recipe_key"], float(body["confidence"])
    except (httpx.HTTPError, KeyError, ValueError):
        return _local_fallback(payload)


@router.post("/classify", response_model=ClassifyOut)
async def classify(
    image: UploadFile = File(...),
    user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
) -> ClassifyOut:
    payload = await image.read()
    if not payload:
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST, detail="That photo came through empty. Take or choose another one."
        )
    if len(payload) > MAX_IMAGE_BYTES:
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST, detail="That photo is too large. Try one under 10MB."
        )

    label, recipe_key, confidence = await _predict(
        payload, image.filename or "upload.jpg", image.content_type or "image/jpeg"
    )

    recipe = db.scalar(select(Recipe).where(Recipe.key == recipe_key))
    if recipe is None:
        # The label set and the recipe table have drifted apart. Say so rather
        # than inventing numbers for a dish that is not in the database.
        raise HTTPException(
            status_code=status.HTTP_404_NOT_FOUND,
            detail=f"Fuelo recognised this as {label}, but that dish is not in the recipe list yet, so it cannot estimate its nutrition.",
        )

    _, per_serving = recipe_totals(recipe)
    return ClassifyOut(
        label=label,
        recipe_id=recipe.id,
        recipe_key=recipe.key,
        confidence=confidence,
        confident=confidence >= LOW_CONFIDENCE_THRESHOLD,
        per_serving=to_out(per_serving),
        estimate=True,
    )
