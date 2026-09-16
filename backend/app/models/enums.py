"""Controlled vocabularies shared by the ORM models and the pydantic schemas."""

import enum


class Sex(str, enum.Enum):
    male = "male"
    female = "female"


class ActivityLevel(str, enum.Enum):
    """Maps to the activity factors in docs/nutrition-rules.md."""

    sedentary = "sedentary"
    light = "light"
    moderate = "moderate"
    active = "active"
    very_active = "very_active"


class Goal(str, enum.Enum):
    lose = "lose"
    maintain = "maintain"
    gain = "gain"
    build_muscle = "build_muscle"


class DietaryCategory(str, enum.Enum):
    """Ordered from most to least restrictive. A user preference admits its own
    category and every stricter one, see services/recommender.py."""

    vegan = "vegan"
    veg = "veg"
    egg = "egg"
    non_veg = "non_veg"


class PantryState(str, enum.Enum):
    """tick means "I have it" and is transient. cross means "exclude" and persists.
    See docs/data-model.md."""

    tick = "tick"
    cross = "cross"


class MeasurementUnit(str, enum.Enum):
    """Controlled units. Conversion to grams lives in services/units.py."""

    g = "g"
    ml = "ml"
    piece = "piece"
    tbsp = "tbsp"
    tsp = "tsp"
    cup = "cup"


class SavedMealKind(str, enum.Enum):
    own = "own"
    recommended = "recommended"
