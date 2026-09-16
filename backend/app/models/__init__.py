"""SQLAlchemy ORM models. Importing this package registers every table on Base."""

from app.models.catalog import (
    Equipment,
    Ingredient,
    IngredientNutrition,
    Recipe,
    RecipeEquipment,
    RecipeIngredient,
)
from app.models.user import (
    MealLog,
    Profile,
    SavedMeal,
    User,
    UserEquipment,
    UserPantry,
)

__all__ = [
    "Equipment",
    "Ingredient",
    "IngredientNutrition",
    "MealLog",
    "Profile",
    "Recipe",
    "RecipeEquipment",
    "RecipeIngredient",
    "SavedMeal",
    "User",
    "UserEquipment",
    "UserPantry",
]
