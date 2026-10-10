"""Recommendation endpoints (FR-8, FR-9, FR-10, FR-19)."""

from fastapi import APIRouter, Depends
from pydantic import BaseModel, Field
from sqlalchemy.orm import Session

from app.db import get_db
from app.deps import get_current_user
from app.models import User
from app.models.enums import DishType
from app.routers.nutrition import build_detail, to_out
from app.schemas.nutrition import RecipeDetail, RecipeSummary
from app.services.nutrition import recipe_totals
from app.services.recommender import DEFAULT_LIMIT, recommend, surprise

router = APIRouter(tags=["recommendations"])


class RecommendIn(BaseModel):
    # The ceiling has to stay above the size of the recipe catalog. At 100 it
    # sat below it, so a caller asking for "everything feasible" silently got a
    # truncated list and could not tell the difference between a dish being
    # excluded and a dish being cut off the end.
    limit: int = Field(default=DEFAULT_LIMIT, ge=1, le=500)
    # Narrow the ranked list to these courses. Omitted or empty means all of
    # them, which is the default the screen opens on. Validated against the
    # enum, so an unknown course is a 422 rather than a silently empty list.
    dish_types: list[DishType] | None = None


class GapFillerOut(BaseModel):
    ingredient_id: int
    ingredient_name: str
    unlocks: int


class RecommendationOut(BaseModel):
    dishes: list[RecipeSummary]
    gap_filler: GapFillerOut | None


@router.post("/recommendations", response_model=RecommendationOut)
def post_recommendations(
    body: RecommendIn | None = None,
    user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
) -> RecommendationOut:
    limit = body.limit if body is not None else DEFAULT_LIMIT
    dish_types = set(body.dish_types) if body is not None and body.dish_types else None
    result = recommend(db, user.id, limit=limit, dish_types=dish_types)
    dishes = []
    for scored in result.dishes:
        _, per_serving = recipe_totals(scored.recipe)
        dishes.append(
            RecipeSummary(
                id=scored.recipe.id,
                key=scored.recipe.key,
                name=scored.recipe.name,
                dietary_category=scored.recipe.dietary_category.value,
                dish_type=scored.recipe.dish_type.value,
                match_ratio=round(scored.match_ratio, 3),
                per_serving=to_out(per_serving),
            )
        )
    gap = result.gap_filler
    return RecommendationOut(
        dishes=dishes,
        gap_filler=(
            GapFillerOut(
                ingredient_id=gap.ingredient_id,
                ingredient_name=gap.ingredient_name,
                unlocks=gap.unlocks,
            )
            if gap is not None
            else None
        ),
    )


class SurpriseOut(BaseModel):
    """One feasible dish, picked at random, with its full recipe.

    `dish` is null when nothing is feasible. That is a normal answer, not an
    error, so this stays a 200 and the app renders the same empty state the
    recommendation list shows. A 404 here would read as "the endpoint is
    broken" when the real message is "tick a few more things in Pantry".
    """

    dish: RecipeDetail | None


class SurpriseIn(BaseModel):
    """Optionally narrow the draw to a set of courses.

    So "surprise me" on a screen filtered to desserts stays a surprise about
    desserts, rather than ignoring the filter the user is looking at.
    """

    dish_types: list[DishType] | None = None


@router.post("/recommendations/surprise", response_model=SurpriseOut)
def post_surprise(
    body: SurpriseIn | None = None,
    user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
) -> SurpriseOut:
    """Pick one dish at random from everything the user can actually cook.

    POST rather than GET because the result deliberately changes on every call,
    so it is neither safe nor cacheable in the way a GET promises to be.

    The pick comes from the same feasible set the list endpoint ranks, so the
    pantry, the crosses, the equipment and the dietary preference all apply
    exactly as they do there.
    """
    dish_types = set(body.dish_types) if body is not None and body.dish_types else None
    chosen = surprise(db, user.id, dish_types=dish_types)
    if chosen is None:
        return SurpriseOut(dish=None)
    return SurpriseOut(
        dish=build_detail(chosen.recipe, match_ratio=round(chosen.match_ratio, 3))
    )
