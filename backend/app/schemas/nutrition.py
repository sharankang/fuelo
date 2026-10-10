"""Nutrition request and response models."""

from pydantic import BaseModel, Field

from app.models.enums import MeasurementUnit


class NutritionValueOut(BaseModel):
    calories: int
    protein_g: float
    carbs_g: float
    fat_g: float


class IngredientQuantity(BaseModel):
    ingredient_id: int
    quantity: float = Field(gt=0)
    unit: MeasurementUnit


class EstimateIn(BaseModel):
    ingredients: list[IngredientQuantity] = Field(min_length=1)
    servings: int = Field(ge=1)


class EstimateOut(BaseModel):
    per_serving: NutritionValueOut
    total: NutritionValueOut


class RecipeIngredientOut(BaseModel):
    id: int
    name: str
    quantity: float
    unit: MeasurementUnit


class RecipeEquipmentOut(BaseModel):
    id: int
    name: str


class RecipeSummary(BaseModel):
    id: int
    key: str
    name: str
    dietary_category: str
    # The course this dish belongs to. Carried on every summary so the client
    # can group and filter the ranked list without a second request per dish.
    dish_type: str
    match_ratio: float
    per_serving: NutritionValueOut


class RecipeOption(BaseModel):
    """A dish the user can name for themselves.

    Lighter than RecipeSummary, which carries a match_ratio that only means
    something inside a recommendation. Picking a dish by hand has no pantry
    context, so there is no ratio to report.
    """

    id: int
    key: str
    name: str
    dietary_category: str
    dish_type: str
    per_serving: NutritionValueOut


class RecipeDetail(RecipeSummary):
    servings: int
    steps: str
    ingredients: list[RecipeIngredientOut]
    equipment: list[RecipeEquipmentOut]
