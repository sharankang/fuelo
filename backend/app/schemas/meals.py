"""Saved meals, logs, and stats models.

"My Meals" (kind own, carries steps) and "Saved Recommendations" (kind
recommended, points at a recipe) are two separate collections, which is why
every read is filtered by kind rather than returning one merged list (FR-13, FR-14).
"""

from datetime import date, datetime
from typing import Literal

from pydantic import BaseModel, Field, model_validator

from app.models.enums import SavedMealKind
from app.schemas.nutrition import NutritionValueOut
from app.schemas.profile import TargetOut


class SavedMealIn(BaseModel):
    kind: SavedMealKind
    title: str | None = Field(default=None, max_length=160)
    steps: str | None = None
    recipe_id: int | None = None

    @model_validator(mode="after")
    def check_shape_for_kind(self) -> "SavedMealIn":
        """Each kind needs a different payload, so validate them separately."""
        if self.kind is SavedMealKind.own:
            if not (self.title or "").strip():
                raise ValueError("an own meal needs a title")
            if not (self.steps or "").strip():
                raise ValueError("an own meal needs steps")
        else:
            if self.recipe_id is None:
                raise ValueError("a recommended meal needs a recipe_id")
        return self


class SavedMealOut(BaseModel):
    id: int
    kind: SavedMealKind
    title: str
    recipe_id: int | None
    steps: str | None
    created_at: datetime


class LogIn(BaseModel):
    recipe_id: int | None = None
    saved_meal_id: int | None = None
    logged_at: datetime | None = None

    @model_validator(mode="after")
    def check_one_source(self) -> "LogIn":
        if (self.recipe_id is None) == (self.saved_meal_id is None):
            raise ValueError("provide exactly one of recipe_id or saved_meal_id")
        return self


class LogOut(BaseModel):
    id: int
    snapshot: NutritionValueOut
    logged_at: datetime


class DayIntake(BaseModel):
    date: date
    intake: NutritionValueOut


class Adherence(BaseModel):
    calories_pct: float
    protein_pct: float
    carbs_pct: float
    fat_pct: float


class StatsOut(BaseModel):
    period: Literal["week", "month", "custom"]
    days: list[DayIntake]
    targets: TargetOut | None
    adherence: Adherence | None
