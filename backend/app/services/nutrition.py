"""Aggregate a set of ingredients into a nutrition total.

Deterministic lookup and arithmetic over the composition table, no model and no
estimation (docs/nutrition-rules.md). Each ingredient contributes
composition_per_100g * grams / 100, and per-serving is the total divided by the
serving count. That identity is what A7 checks.
"""

from dataclasses import dataclass
from collections.abc import Iterable

from sqlalchemy.orm import Session

from app.models import Ingredient, Recipe
from app.models.enums import MeasurementUnit
from app.services.units import to_grams


@dataclass(frozen=True)
class NutritionValue:
    calories: float
    protein_g: float
    carbs_g: float
    fat_g: float

    def __add__(self, other: "NutritionValue") -> "NutritionValue":
        return NutritionValue(
            calories=self.calories + other.calories,
            protein_g=self.protein_g + other.protein_g,
            carbs_g=self.carbs_g + other.carbs_g,
            fat_g=self.fat_g + other.fat_g,
        )

    def scaled(self, factor: float) -> "NutritionValue":
        return NutritionValue(
            calories=self.calories * factor,
            protein_g=self.protein_g * factor,
            carbs_g=self.carbs_g * factor,
            fat_g=self.fat_g * factor,
        )

    def rounded(self) -> "NutritionValue":
        """Round for display: calories to whole numbers, macros to one decimal."""
        return NutritionValue(
            calories=round(self.calories),
            protein_g=round(self.protein_g, 1),
            carbs_g=round(self.carbs_g, 1),
            fat_g=round(self.fat_g, 1),
        )


ZERO = NutritionValue(0.0, 0.0, 0.0, 0.0)


def contribution(ingredient: Ingredient, quantity: float, unit: MeasurementUnit) -> NutritionValue:
    """What this much of one ingredient contributes. Composition is per 100 g."""
    composition = ingredient.nutrition
    if composition is None:
        raise ValueError(f"{ingredient.name} has no composition row")
    grams = to_grams(ingredient, quantity, unit)
    factor = grams / 100.0
    return NutritionValue(
        calories=composition.calories * factor,
        protein_g=composition.protein_g * factor,
        carbs_g=composition.carbs_g * factor,
        fat_g=composition.fat_g * factor,
    )


@dataclass(frozen=True)
class Line:
    """One ingredient's row of the arithmetic behind a total.

    Carries everything needed to check the number by hand: how much went in,
    what that is in grams, which source row the composition came from, that
    row's per-100g figures, and the product. Nothing here is computed any
    differently from how the total is computed; it is the same multiplication,
    kept instead of discarded.
    """

    ingredient: Ingredient
    quantity: float
    unit: MeasurementUnit
    grams: float
    contribution: NutritionValue


def breakdown(
    items: Iterable[tuple[Ingredient, float, MeasurementUnit]]
) -> tuple[list[Line], NutritionValue]:
    """Every ingredient's contribution, and their sum.

    The sum is taken over the unrounded contributions, which is what makes the
    total correct rather than the total of what happens to be on screen.
    Display rounding is the caller's problem and is one decimal place, so a
    reader adding the visible lines lands within half a calorie of the visible
    total.
    """
    lines: list[Line] = []
    total = ZERO
    for ingredient, quantity, unit in items:
        value = contribution(ingredient, quantity, unit)
        lines.append(
            Line(
                ingredient=ingredient,
                quantity=quantity,
                unit=unit,
                grams=to_grams(ingredient, quantity, unit),
                contribution=value,
            )
        )
        total = total + value
    return lines, total


def recipe_breakdown(recipe: Recipe) -> tuple[list[Line], NutritionValue]:
    """The arithmetic behind a recipe's total, in ingredient order."""
    return breakdown(
        (link.ingredient, link.quantity, link.unit) for link in recipe.ingredients
    )


def aggregate(
    db: Session, items: Iterable[tuple[int, float, MeasurementUnit]]
) -> NutritionValue:
    """Sum (ingredient_id, quantity, unit) triples into one total."""
    total = ZERO
    for ingredient_id, quantity, unit in items:
        ingredient = db.get(Ingredient, ingredient_id)
        if ingredient is None:
            raise ValueError(f"Unknown ingredient id {ingredient_id}")
        total = total + contribution(ingredient, quantity, unit)
    return total


def recipe_totals(recipe: Recipe) -> tuple[NutritionValue, NutritionValue]:
    """Return (total, per_serving) for a recipe from its ingredient rows."""
    total = ZERO
    for link in recipe.ingredients:
        total = total + contribution(link.ingredient, link.quantity, link.unit)
    servings = max(recipe.servings, 1)
    return total, total.scaled(1.0 / servings)
