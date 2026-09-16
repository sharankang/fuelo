"""Recommendation endpoint (FR-8, FR-9, FR-10)."""

from fastapi import APIRouter, Depends
from pydantic import BaseModel, Field
from sqlalchemy.orm import Session

from app.db import get_db
from app.deps import get_current_user
from app.models import User
from app.routers.nutrition import to_out
from app.schemas.nutrition import RecipeSummary
from app.services.nutrition import recipe_totals
from app.services.recommender import DEFAULT_LIMIT, recommend

router = APIRouter(tags=["recommendations"])


class RecommendIn(BaseModel):
    limit: int = Field(default=DEFAULT_LIMIT, ge=1, le=100)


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
    result = recommend(db, user.id, limit=limit)
    dishes = []
    for scored in result.dishes:
        _, per_serving = recipe_totals(scored.recipe)
        dishes.append(
            RecipeSummary(
                id=scored.recipe.id,
                key=scored.recipe.key,
                name=scored.recipe.name,
                dietary_category=scored.recipe.dietary_category.value,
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
