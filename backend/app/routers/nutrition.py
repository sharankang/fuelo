"""Nutrition estimation from ingredients, and recipe detail (FR-11, A7)."""

from fastapi import APIRouter, Depends, HTTPException, status
from sqlalchemy import select
from sqlalchemy.orm import Session

from app.db import get_db
from app.models import Recipe
from app.schemas.nutrition import (
    EstimateIn,
    EstimateOut,
    IngredientBreakdown,
    NutritionDetail,
    NutritionValueOut,
    RecipeDetail,
    RecipeEquipmentOut,
    RecipeIngredientOut,
    RecipeOption,
)
from app.services.nutrition import (
    NutritionValue,
    aggregate,
    recipe_breakdown,
    recipe_totals,
)
from app.services.units import UnitConversionError

router = APIRouter(tags=["nutrition"])


def to_detail(value: NutritionValue) -> NutritionDetail:
    """Working precision: one decimal everywhere, so lines still sum to totals."""
    return NutritionDetail(
        calories=round(value.calories, 1),
        protein_g=round(value.protein_g, 1),
        carbs_g=round(value.carbs_g, 1),
        fat_g=round(value.fat_g, 1),
    )


def to_out(value: NutritionValue) -> NutritionValueOut:
    rounded = value.rounded()
    return NutritionValueOut(
        calories=int(rounded.calories),
        protein_g=rounded.protein_g,
        carbs_g=rounded.carbs_g,
        fat_g=rounded.fat_g,
    )


@router.post("/nutrition/estimate", response_model=EstimateOut)
def estimate(body: EstimateIn, db: Session = Depends(get_db)) -> EstimateOut:
    try:
        total = aggregate(
            db, [(i.ingredient_id, i.quantity, i.unit) for i in body.ingredients]
        )
    except (UnitConversionError, ValueError) as error:
        raise HTTPException(status_code=status.HTTP_400_BAD_REQUEST, detail=str(error))
    return EstimateOut(
        per_serving=to_out(total.scaled(1.0 / body.servings)), total=to_out(total)
    )


def build_detail(recipe: Recipe, match_ratio: float = 0.0) -> RecipeDetail:
    lines, total = recipe_breakdown(recipe)
    _, per_serving = recipe_totals(recipe)
    return RecipeDetail(
        id=recipe.id,
        key=recipe.key,
        name=recipe.name,
        dietary_category=recipe.dietary_category.value,
        dish_type=recipe.dish_type.value,
        match_ratio=match_ratio,
        per_serving=to_out(per_serving),
        servings=recipe.servings,
        steps=recipe.steps,
        ingredients=[
            RecipeIngredientOut(
                id=link.ingredient_id,
                name=link.ingredient.name,
                quantity=link.quantity,
                unit=link.unit,
            )
            for link in recipe.ingredients
        ],
        equipment=[
            RecipeEquipmentOut(id=link.equipment_id, name=link.equipment_item.name)
            for link in recipe.equipment
        ],
        breakdown=[
            IngredientBreakdown(
                id=line.ingredient.id,
                name=line.ingredient.name,
                quantity=line.quantity,
                unit=line.unit,
                grams=round(line.grams, 1),
                food_composition_ref=line.ingredient.food_composition_ref,
                source=line.ingredient.nutrition.source,
                proxy_note=line.ingredient.proxy_note,
                per_100g=NutritionDetail(
                    calories=line.ingredient.nutrition.calories,
                    protein_g=line.ingredient.nutrition.protein_g,
                    carbs_g=line.ingredient.nutrition.carbs_g,
                    fat_g=line.ingredient.nutrition.fat_g,
                ),
                contribution=to_detail(line.contribution),
            )
            for line in lines
        ],
        total=to_detail(total),
    )


@router.get("/recipes", response_model=list[RecipeOption])
def list_recipes(db: Session = Depends(get_db)) -> list[RecipeOption]:
    """Every dish Fuelo knows, for when the user names one themselves.

    The scan screen needs this when the classifier is not confident: the model
    knows twenty dishes, the database holds every recipe, and a user looking at
    a wrong guess has to be able to say what the dish actually was. No pantry
    filtering, because naming a dish you already ate has nothing to do with what
    you can cook.

    Declared before /recipes/{recipe_id} so the literal path wins the match.
    """
    recipes = db.scalars(select(Recipe).order_by(Recipe.name)).all()
    options = []
    for recipe in recipes:
        _, per_serving = recipe_totals(recipe)
        options.append(
            RecipeOption(
                id=recipe.id,
                key=recipe.key,
                name=recipe.name,
                dietary_category=recipe.dietary_category.value,
                dish_type=recipe.dish_type.value,
                per_serving=to_out(per_serving),
            )
        )
    return options


@router.get("/recipes/{recipe_id}", response_model=RecipeDetail)
def read_recipe(recipe_id: int, db: Session = Depends(get_db)) -> RecipeDetail:
    recipe = db.get(Recipe, recipe_id)
    if recipe is None:
        raise HTTPException(status_code=status.HTTP_404_NOT_FOUND, detail="That recipe no longer exists.")
    return build_detail(recipe)
