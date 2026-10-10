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

# The second auto-accept condition: the top prediction must also be clearly
# ahead of the runner up.
#
# Measured on the validation set before being chosen, and the honest result is
# that at the current threshold this cannot bind. If the top score is at least
# 0.75 then the second is at most 0.25, so the gap is at least 0.50 by
# arithmetic, not by luck. Of the 9 wrong predictions that clear 0.75, the
# smallest gap is 0.597 and none is below 0.30. Raising the bar to 0.60 removes
# 1 wrong answer and 3 right ones, which is a worse trade.
#
# It is kept at the boundary anyway, for two reasons. It states the rule the
# accept decision is meant to follow rather than leaving it implied by a
# coincidence of the threshold. And it starts doing real work the moment anyone
# lowers LOW_CONFIDENCE_THRESHOLD below 0.50, which is exactly when close calls
# would otherwise start being auto-accepted.
MIN_MARGIN_OVER_SECOND = 0.50

# How many candidates to offer when the top one is not accepted outright.
TOP_CANDIDATES = 3


class CandidateOut(BaseModel):
    """One dish the model was weighing, resolved to a recipe.

    Carries per-serving nutrition so the choice can be made on screen without a
    request per option. Three lookups is cheaper than three round trips, and the
    calories are often what tells two candidates apart.
    """

    label: str
    recipe_id: int
    recipe_key: str
    confidence: float
    per_serving: NutritionValueOut


class ClassifyOut(BaseModel):
    label: str
    # The recipe the prediction resolved to. The lookup happens here anyway to
    # compute per_serving, so returning the id spares every client from
    # rediscovering it; there is no key-based recipe endpoint to do that with.
    recipe_id: int | None
    recipe_key: str | None
    confidence: float
    # Whether the prediction is strong enough to accept without asking. Both
    # conditions have to hold: above the threshold, and clearly ahead of the
    # runner up.
    confident: bool
    # How far ahead of the second candidate the top one was. Returned so the
    # accept decision can be audited from the response rather than inferred.
    margin: float
    # Every candidate the model offered, highest first, the first being the one
    # named above. Present whether or not the prediction was accepted: a user
    # looking at a confident wrong answer needs somewhere to go too.
    candidates: list[CandidateOut]
    per_serving: NutritionValueOut
    estimate: bool = True


def _local_fallback(payload: bytes) -> list[tuple[str, str, float]]:
    """Mirror of the stub in ml/service.py, used when that service is unreachable.

    Returns the same shape a real prediction does, candidates included, so the
    degraded path lands the user on the same pick-a-dish screen rather than on
    a different one that only exists when the ML service is down.
    """
    digest = int(hashlib.sha256(payload).hexdigest(), 16)
    picks = [_LABELS[(digest + offset) % len(_LABELS)] for offset in range(TOP_CANDIDATES)]
    return [
        (entry["label"], entry["recipe_key"], round(0.35 / (rank + 1), 4))
        for rank, entry in enumerate(picks)
    ]


async def _predict(
    payload: bytes, filename: str, content_type: str
) -> list[tuple[str, str, float]]:
    """Candidates from the ML service, highest confidence first."""
    url = f"{settings.ml_service_url.rstrip('/')}/classify"
    try:
        async with httpx.AsyncClient(timeout=CLASSIFY_TIMEOUT_SECONDS) as client:
            response = await client.post(
                url, files={"image": (filename, payload, content_type)}
            )
            response.raise_for_status()
            body = response.json()
            candidates = body.get("candidates")
            if not candidates:
                # An older ML service that only returns a single prediction.
                # One candidate is still a candidate list; the screen degrades
                # to offering the search rather than breaking.
                candidates = [
                    {
                        "label": body["label"],
                        "recipe_key": body["recipe_key"],
                        "confidence": body["confidence"],
                    }
                ]
            return [
                (c["label"], c["recipe_key"], float(c["confidence"]))
                for c in candidates
            ]
    except (httpx.HTTPError, KeyError, ValueError, TypeError):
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

    predictions = await _predict(
        payload, image.filename or "upload.jpg", image.content_type or "image/jpeg"
    )

    # Resolve each candidate to a recipe. One that does not resolve is dropped
    # rather than shown: offering a dish the database cannot price would hand
    # the user a dead end.
    candidates: list[CandidateOut] = []
    for label, recipe_key, confidence in predictions:
        recipe = db.scalar(select(Recipe).where(Recipe.key == recipe_key))
        if recipe is None:
            continue
        _, per_serving = recipe_totals(recipe)
        candidates.append(
            CandidateOut(
                label=label,
                recipe_id=recipe.id,
                recipe_key=recipe.key,
                confidence=confidence,
                per_serving=to_out(per_serving),
            )
        )

    if not candidates:
        # Every label the model offered is missing from the recipe table, so the
        # two have drifted apart. Say so rather than inventing numbers.
        named = predictions[0][0] if predictions else "that dish"
        raise HTTPException(
            status_code=status.HTTP_404_NOT_FOUND,
            detail=f"Fuelo recognised this as {named}, but that dish is not in the recipe list yet, so it cannot estimate its nutrition.",
        )

    best = candidates[0]
    # With only one candidate there is no runner up to be ahead of, so the
    # margin is the whole of the confidence.
    runner_up = candidates[1].confidence if len(candidates) > 1 else 0.0
    margin = best.confidence - runner_up
    confident = (
        best.confidence >= LOW_CONFIDENCE_THRESHOLD
        and margin >= MIN_MARGIN_OVER_SECOND
    )

    return ClassifyOut(
        label=best.label,
        recipe_id=best.recipe_id,
        recipe_key=best.recipe_key,
        confidence=best.confidence,
        confident=confident,
        margin=round(margin, 4),
        candidates=candidates,
        per_serving=best.per_serving,
        estimate=True,
    )
