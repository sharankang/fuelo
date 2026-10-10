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


class NutritionDetail(BaseModel):
    """Nutrition carried at working precision rather than display precision.

    NutritionValueOut rounds calories to a whole number, which is right for a
    headline figure and wrong for a line of arithmetic: twenty rows each off by
    up to half a calorie do not add up to the total any more. One decimal place
    keeps the sum checkable.
    """

    calories: float
    protein_g: float
    carbs_g: float
    fat_g: float


class IngredientBreakdown(BaseModel):
    """One line of the sum behind a recipe's nutrition.

    Everything needed to check the figure without trusting the app: the amount,
    what it weighs, the exact source row it was looked up in, that row's
    per-100g values, and the product of the two.
    """

    id: int
    name: str
    quantity: float
    unit: MeasurementUnit
    # What the quantity converts to. The conversion is where a plausible number
    # can quietly go wrong, so it is shown rather than folded into the result.
    grams: float
    # "USDA:168877". The row this ingredient's composition was read from.
    food_composition_ref: str | None
    source: str
    # Set only when the ingredient borrows another food's figures. Null is the
    # normal case, and showing it here is the point: a borrowed number is the
    # one a reader most needs to know about.
    proxy_note: str | None
    per_100g: NutritionDetail
    contribution: NutritionDetail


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
    # The arithmetic behind per_serving, line by line, so the figure can be
    # checked rather than taken on trust (NFR-1).
    breakdown: list[IngredientBreakdown]
    # Sum of every contribution above, before dividing by servings.
    total: NutritionDetail
