"""Seed the database from the committed data files.

Run with: backend/.venv/bin/python -m app.seed   (from the backend directory)

Everything it loads is committed under data/, so seeding needs no network. That
is what makes the offline demo requirement (NFR-2) hold, and it keeps the
nutrition numbers pinned to the USDA rows recorded in
data/nutrition_composition.csv rather than fetched afresh each time (NFR-1).

Idempotent: re-running updates existing rows instead of duplicating them.
"""

import csv
import json
import pathlib
import sys

from sqlalchemy import select
from sqlalchemy.orm import Session

from app.db import SessionLocal
from app.models import (
    Equipment,
    Ingredient,
    IngredientNutrition,
    Recipe,
    RecipeEquipment,
    RecipeIngredient,
)
from app.models.enums import DietaryCategory, DishType, MeasurementUnit

DATA_DIR = pathlib.Path(__file__).resolve().parents[2] / "data"
sys.path.insert(0, str(DATA_DIR / "scripts"))

from tag_equipment import tag as derive_equipment  # noqa: E402


def _optional_float(value: str) -> float | None:
    value = (value or "").strip()
    return float(value) if value else None


def seed_equipment(db: Session) -> dict[str, Equipment]:
    names = [r["name"] for r in csv.DictReader((DATA_DIR / "equipment.csv").open())]
    existing = {e.name: e for e in db.scalars(select(Equipment))}
    for name in names:
        if name not in existing:
            item = Equipment(name=name)
            db.add(item)
            existing[name] = item
    db.flush()
    return existing


def seed_ingredients(db: Session) -> dict[str, Ingredient]:
    rows = list(csv.DictReader((DATA_DIR / "nutrition_composition.csv").open()))
    existing = {i.name: i for i in db.scalars(select(Ingredient))}
    for row in rows:
        ingredient = existing.get(row["name"])
        if ingredient is None:
            ingredient = Ingredient(name=row["name"])
            db.add(ingredient)
            existing[row["name"]] = ingredient
        ingredient.category = row["category"]
        ingredient.dietary_category = DietaryCategory(row["dietary_category"])
        ingredient.food_composition_ref = row["food_composition_ref"]
        ingredient.proxy_note = row["proxy_note"] or None
        ingredient.grams_per_piece = _optional_float(row["grams_per_piece"])
        ingredient.density_g_per_ml = _optional_float(row["density_g_per_ml"])
        db.flush()

        nutrition = db.get(IngredientNutrition, ingredient.id)
        if nutrition is None:
            nutrition = IngredientNutrition(ingredient_id=ingredient.id)
            db.add(nutrition)
        nutrition.calories = float(row["calories"])
        nutrition.protein_g = float(row["protein_g"])
        nutrition.carbs_g = float(row["carbs_g"])
        nutrition.fat_g = float(row["fat_g"])
        nutrition.source = row["source"]
    db.flush()
    return existing


def seed_recipes(
    db: Session, ingredients: dict[str, Ingredient], equipment: dict[str, Equipment]
) -> int:
    recipes = json.loads((DATA_DIR / "recipes.json").read_text())
    existing = {r.key: r for r in db.scalars(select(Recipe))}

    for entry in recipes:
        recipe = existing.get(entry["key"])
        if recipe is None:
            recipe = Recipe(key=entry["key"])
            db.add(recipe)
            existing[entry["key"]] = recipe
        recipe.name = entry["name"]
        recipe.steps = entry["steps"]
        recipe.dietary_category = DietaryCategory(entry["dietary_category"])
        # No default. A recipe without a course is a data error, not something
        # to paper over with "main_course" and discover on the Recommend screen.
        if "dish_type" not in entry:
            raise SystemExit(f"Recipe {entry['key']} has no dish_type in data/recipes.json")
        recipe.dish_type = DishType(entry["dish_type"])
        recipe.servings = entry["servings"]
        db.flush()

        # Replace the join rows outright so a re-seed reflects the data files exactly.
        for link in list(recipe.ingredients):
            db.delete(link)
        for link in list(recipe.equipment):
            db.delete(link)
        db.flush()

        for item in entry["ingredients"]:
            ingredient = ingredients.get(item["name"])
            if ingredient is None:
                raise SystemExit(
                    f"Recipe {entry['key']} uses '{item['name']}', which is not in the "
                    f"ingredient catalog. Add it to data/ingredients.csv and re-resolve."
                )
            db.add(
                RecipeIngredient(
                    recipe_id=recipe.id,
                    ingredient_id=ingredient.id,
                    quantity=float(item["quantity"]),
                    unit=MeasurementUnit(item["unit"]),
                )
            )

        # Equipment is derived from the steps, never authored, per docs/equipment-tagging.md.
        for name in derive_equipment(entry["steps"]):
            db.add(RecipeEquipment(recipe_id=recipe.id, equipment_id=equipment[name].id))
        db.flush()

    return len(recipes)


def main() -> None:
    with SessionLocal() as db:
        equipment = seed_equipment(db)
        ingredients = seed_ingredients(db)
        recipe_count = seed_recipes(db, ingredients, equipment)
        db.commit()
    print(
        f"seeded {len(equipment)} equipment, {len(ingredients)} ingredients, "
        f"{recipe_count} recipes"
    )


if __name__ == "__main__":
    main()
