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


class DishType(str, enum.Enum):
    """The course a dish belongs to. A fixed vocabulary, authored per recipe.

    Not derived from the name or the ingredients. "Mixed fruit salad" is a
    dessert and "jacket potato" is a side, and no rule over the text would get
    either right. Tagged by reading each recipe's quantities, servings and
    method, which is also why it is stored rather than computed.

    Independent of dietary_category and of equipment: a dish has a course, a
    diet and an appliance, and none of the three implies another.
    """

    main_course = "main_course"
    breakfast = "breakfast"
    salad = "salad"
    soup = "soup"
    snack = "snack"
    side = "side"
    dessert = "dessert"
    beverage = "beverage"


class PantryState(str, enum.Enum):
    """What the user has said about an item. See docs/data-model.md.

    tick    "I have it right now", transient, cleared when a new session starts,
            because the ingredient may have been used up.
    staple  "I always have this", persistent. Counts as available exactly like a
            tick, and survives the session reset. For the things a tick models
            badly: salt, oil, jam, spices. Nobody runs out of turmeric between
            Tuesday and Wednesday, and re-ticking thirty of them every session
            was the price of pretending otherwise.
    cross   "exclude this", persistent, because it usually encodes an allergy or
            a missing appliance. Only the user clears it.

    Absence of a row is the fourth state, unset, which is not stored.
    """

    tick = "tick"
    staple = "staple"
    cross = "cross"

    @property
    def is_available(self) -> bool:
        """Whether the user has this to cook with right now.

        The recommender, the gap filler and the surprise pick all read this
        rather than comparing to tick, so a staple can never be available in one
        of them and missing from another.
        """
        return self in (PantryState.tick, PantryState.staple)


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
