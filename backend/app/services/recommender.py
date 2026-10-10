"""Deterministic dish recommendation: filter, rank, gap-fill.

No model, no embedding, no similarity search. This is constraint filtering plus
arithmetic scoring over Postgres, exactly as docs/recommender-logic.md specifies.
Input is controlled-vocabulary ingredient and equipment ids, so nothing here
needs fuzzy matching.

Every weight and threshold sits in the TUNING block so the ranking can be
adjusted in one place, which is what the doc asks for.
"""

import random
from dataclasses import dataclass
from datetime import datetime, timedelta, timezone

from sqlalchemy import select
from sqlalchemy.orm import Session, selectinload

from app.models import (
    Equipment,
    MealLog,
    Profile,
    Recipe,
    UserEquipment,
    UserPantry,
)
from app.models.enums import DietaryCategory, DishType, PantryState
from app.services.nutrition import recipe_totals
from app.services.targets import compute_targets

# ----------------------------- TUNING -----------------------------
# Relative weight of the two ranking signals. They sum to 1.
WEIGHT_INGREDIENT_MATCH = 0.7
WEIGHT_GOAL_FIT = 0.3

# The share of the remaining daily calorie budget a single meal should ideally
# take. A recipe at exactly this share scores 1 for goal fit.
MEAL_SHARE_OF_REMAINING = 0.35

# Multiplier applied when a serving alone exceeds the whole remaining budget.
OVERSHOOT_PENALTY = 0.25

# How many missing ingredients still counts as a near miss worth surfacing.
GAP_MAX_MISSING = 2

DEFAULT_LIMIT = 20
# ------------------------------------------------------------------

# A preference admits its own category and every stricter one.
DIET_ALLOWS: dict[DietaryCategory, set[DietaryCategory]] = {
    DietaryCategory.vegan: {DietaryCategory.vegan},
    DietaryCategory.veg: {DietaryCategory.vegan, DietaryCategory.veg},
    DietaryCategory.egg: {DietaryCategory.vegan, DietaryCategory.veg, DietaryCategory.egg},
    DietaryCategory.non_veg: set(DietaryCategory),
}


@dataclass(frozen=True)
class ScoredRecipe:
    recipe: Recipe
    match_ratio: float
    score: float


@dataclass(frozen=True)
class GapFiller:
    ingredient_id: int
    ingredient_name: str
    unlocks: int


@dataclass(frozen=True)
class Recommendation:
    dishes: list[ScoredRecipe]
    gap_filler: GapFiller | None


@dataclass(frozen=True)
class FeasibleSet:
    """Everything the filter admitted, before any limit is applied.

    Kept separate from Recommendation because the list endpoint wants the top
    few and the surprise pick wants all of them. Both read this, so the two can
    never disagree about what the user can cook.
    """

    dishes: list[ScoredRecipe]
    near_misses: list[tuple[Recipe, set[int]]]


def _pantry_sets(db: Session, user_id: int) -> tuple[set[int], set[int]]:
    """Return (available ingredient ids, crossed ingredient ids).

    Available means ticked or marked a staple. The two differ only in how long
    they last: a tick is cleared at the next session boundary, a staple is not.
    Neither distinction means anything to the recommender, which is only asking
    what the user can cook with right now, so both read through
    PantryState.is_available rather than being compared to tick here.
    """
    rows = db.scalars(select(UserPantry).where(UserPantry.user_id == user_id)).all()
    available = {r.ingredient_id for r in rows if r.state.is_available}
    crossed = {r.ingredient_id for r in rows if r.state is PantryState.cross}
    return available, crossed


def _available_equipment(db: Session, user_id: int) -> set[int]:
    """Equipment the user has, which per docs/recommender-logic.md means ticked
    or kept as a staple.

    Crossed equipment is excluded by construction, since a crossed row is
    neither. Equipment the user has never touched is also not "has", so it is
    treated as unavailable.
    """
    rows = db.scalars(select(UserEquipment).where(UserEquipment.user_id == user_id)).all()
    return {r.equipment_id for r in rows if r.state.is_available}


def _remaining_calories(db: Session, user_id: int, profile: Profile | None) -> float | None:
    """Target calories minus what is already logged today. None when no profile,
    in which case goal fit cannot be scored and ranking falls back to match ratio."""
    if profile is None:
        return None
    targets = compute_targets(
        sex=profile.sex,
        age=profile.age,
        height_cm=profile.height_cm,
        weight_kg=profile.weight_kg,
        activity_level=profile.activity_level,
        goal=profile.goal,
    )
    start_of_day = datetime.now(timezone.utc).replace(hour=0, minute=0, second=0, microsecond=0)
    logged = db.scalars(
        select(MealLog).where(
            MealLog.user_id == user_id,
            MealLog.logged_at >= start_of_day,
            MealLog.logged_at < start_of_day + timedelta(days=1),
        )
    ).all()
    return targets.calories - sum(entry.calories for entry in logged)


def _goal_fit(per_serving_calories: float, remaining: float | None) -> float:
    """Score how well one serving fits the remaining budget, in [0, 1].

    Best when the serving is about MEAL_SHARE_OF_REMAINING of what is left.
    Falls off linearly either side, and is penalised hard when a single serving
    would blow the whole remaining budget.
    """
    if remaining is None or remaining <= 0:
        return 0.0
    share = per_serving_calories / remaining
    fit = 1.0 - abs(share - MEAL_SHARE_OF_REMAINING) / MEAL_SHARE_OF_REMAINING
    fit = max(0.0, min(1.0, fit))
    if per_serving_calories > remaining:
        fit *= OVERSHOOT_PENALTY
    return fit


def feasible(db: Session, user_id: int) -> FeasibleSet:
    """Step 1 and step 2 of docs/recommender-logic.md: filter, then rank.

    Returns every dish that passed, ranked, with no limit applied. Callers slice
    it or sample from it as they need.
    """
    available, crossed = _pantry_sets(db, user_id)
    available_equipment = _available_equipment(db, user_id)
    profile = db.get(Profile, user_id)
    preference = (
        DietaryCategory(profile.dietary_preference)
        if profile is not None and profile.dietary_preference
        else None
    )
    allowed = DIET_ALLOWS[preference] if preference is not None else set(DietaryCategory)
    remaining = _remaining_calories(db, user_id, profile)

    recipes = db.scalars(
        select(Recipe).options(
            selectinload(Recipe.ingredients),
            selectinload(Recipe.equipment),
        )
    ).all()

    scored: list[ScoredRecipe] = []
    near_misses: list[tuple[Recipe, set[int]]] = []

    for recipe in recipes:
        recipe_ingredients = {link.ingredient_id for link in recipe.ingredients}

        # Step 1, the feasibility filter. All three must hold.
        if recipe_ingredients & crossed:
            continue
        if not {link.equipment_id for link in recipe.equipment} <= available_equipment:
            continue
        if recipe.dietary_category not in allowed:
            continue

        missing = recipe_ingredients - available
        match_ratio = (
            (len(recipe_ingredients) - len(missing)) / len(recipe_ingredients)
            if recipe_ingredients
            else 0.0
        )

        # Step 2, ranking.
        _, per_serving = recipe_totals(recipe)
        score = (
            WEIGHT_INGREDIENT_MATCH * match_ratio
            + WEIGHT_GOAL_FIT * _goal_fit(per_serving.calories, remaining)
        )
        scored.append(ScoredRecipe(recipe=recipe, match_ratio=match_ratio, score=score))

        if 1 <= len(missing) <= GAP_MAX_MISSING:
            near_misses.append((recipe, missing))

    # Sort by score, then by key so equal scores keep a stable, reproducible order.
    scored.sort(key=lambda s: (-s.score, s.recipe.key))

    return FeasibleSet(dishes=scored, near_misses=near_misses)


def _of_type(
    dishes: list[ScoredRecipe], dish_types: set[DishType] | None
) -> list[ScoredRecipe]:
    """Keep only dishes of the requested courses, in the order they arrived.

    Applied after ranking, never during it. A course is the user narrowing what
    they want to look at, not a statement about what they can cook, so it must
    not disturb the scores or the order the scores produced. An empty or absent
    set means no narrowing.
    """
    if not dish_types:
        return dishes
    return [d for d in dishes if d.recipe.dish_type in dish_types]


def recommend(
    db: Session,
    user_id: int,
    limit: int = DEFAULT_LIMIT,
    dish_types: set[DishType] | None = None,
) -> Recommendation:
    """The ranked list, trimmed to the top `limit`, with the gap-filler banner.

    The gap filler is deliberately computed from the whole feasible set, not
    from the filtered one. "Buy X to unlock N more dishes" is a fact about the
    pantry, and narrowing the view to desserts does not make the other dishes
    stop existing. Filtering it too would make the number change for no reason
    the user could see.
    """
    result = feasible(db, user_id)
    return Recommendation(
        dishes=_of_type(result.dishes, dish_types)[:limit],
        gap_filler=_gap_filler(db, result.near_misses),
    )


def surprise(
    db: Session,
    user_id: int,
    rng: random.Random | None = None,
    dish_types: set[DishType] | None = None,
) -> ScoredRecipe | None:
    """One dish picked at random from the feasible set, or None if it is empty.

    Uniform over every feasible dish rather than weighted by score, which is the
    whole point: the ranked list already shows the best matches, so a surprise
    that kept returning the same top dish would be no surprise at all. The pick
    is the only random thing in the recommender. Feasibility and ranking are
    untouched, so a dish that is unsafe to suggest stays unreachable here too.

    `dish_types` narrows the draw to those courses, so "surprise me with a
    dessert" is the same feature rather than a second one. An empty set means
    no narrowing.

    `rng` is injectable so a test can pin the draw.
    """
    dishes = _of_type(feasible(db, user_id).dishes, dish_types)
    if not dishes:
        return None
    return (rng or random).choice(dishes)


def _gap_filler(
    db: Session, near_misses: list[tuple[Recipe, set[int]]]
) -> GapFiller | None:
    """Step 3. Find the single ingredient that unlocks the most dishes.

    Candidates are drawn from recipes short by up to GAP_MAX_MISSING ingredients,
    but the unlock count only counts recipes short by exactly that one ingredient,
    since buying one item cannot complete a recipe that is short by two. That
    keeps the number the banner shows literally true.
    """
    unlock_counts: dict[int, int] = {}
    for _, missing in near_misses:
        if len(missing) == 1:
            only = next(iter(missing))
            unlock_counts[only] = unlock_counts.get(only, 0) + 1

    if not unlock_counts:
        return None

    # Highest count wins; ties break on the lowest id so the result is deterministic.
    best_id = min(unlock_counts, key=lambda i: (-unlock_counts[i], i))
    from app.models import Ingredient  # local import keeps the module's imports flat

    ingredient = db.get(Ingredient, best_id)
    return GapFiller(
        ingredient_id=best_id,
        ingredient_name=ingredient.name if ingredient else str(best_id),
        unlocks=unlock_counts[best_id],
    )


__all__ = [
    "DishType",
    "Equipment",
    "FeasibleSet",
    "GapFiller",
    "Recommendation",
    "ScoredRecipe",
    "feasible",
    "recommend",
    "surprise",
]
