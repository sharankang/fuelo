"""Daily calorie and macro targets.

Plain arithmetic, no model involved, exactly as docs/nutrition-rules.md sets out:
Mifflin-St Jeor for BMR, an activity factor for TDEE, a goal adjustment, then a
macro split. Every tunable number lives in this module so the split can be
adjusted in one place.
"""

from dataclasses import dataclass

from app.models.enums import ActivityLevel, Goal, Sex

ACTIVITY_FACTORS: dict[ActivityLevel, float] = {
    ActivityLevel.sedentary: 1.2,
    ActivityLevel.light: 1.375,
    ActivityLevel.moderate: 1.55,
    ActivityLevel.active: 1.725,
    ActivityLevel.very_active: 1.9,
}

# Multiplier applied to TDEE per goal. docs/nutrition-rules.md gives ranges
# (a 15-20% deficit, a 10-15% surplus); these are the midpoints of those ranges.
GOAL_FACTORS: dict[Goal, float] = {
    Goal.lose: 0.825,
    Goal.maintain: 1.0,
    Goal.gain: 1.125,
    Goal.build_muscle: 1.125,
}

# Protein in grams per kg of bodyweight, higher when building muscle.
PROTEIN_G_PER_KG: dict[Goal, float] = {
    Goal.lose: 2.0,
    Goal.maintain: 1.6,
    Goal.gain: 1.8,
    Goal.build_muscle: 2.2,
}

# Share of total calories coming from fat. Carbs take whatever is left.
FAT_CALORIE_SHARE = 0.27

CALORIES_PER_G_PROTEIN = 4
CALORIES_PER_G_CARB = 4
CALORIES_PER_G_FAT = 9


@dataclass(frozen=True)
class Targets:
    calories: int
    protein_g: int
    carbs_g: int
    fat_g: int


def basal_metabolic_rate(sex: Sex, weight_kg: float, height_cm: float, age: int) -> float:
    """Mifflin-St Jeor."""
    base = 10 * weight_kg + 6.25 * height_cm - 5 * age
    return base + 5 if sex is Sex.male else base - 161


def compute_targets(
    *,
    sex: Sex,
    age: int,
    height_cm: float,
    weight_kg: float,
    activity_level: ActivityLevel,
    goal: Goal,
) -> Targets:
    bmr = basal_metabolic_rate(sex, weight_kg, height_cm, age)
    tdee = bmr * ACTIVITY_FACTORS[activity_level]
    calories = tdee * GOAL_FACTORS[goal]

    protein_g = PROTEIN_G_PER_KG[goal] * weight_kg
    fat_g = (calories * FAT_CALORIE_SHARE) / CALORIES_PER_G_FAT
    remaining = calories - protein_g * CALORIES_PER_G_PROTEIN - fat_g * CALORIES_PER_G_FAT
    carbs_g = max(remaining, 0) / CALORIES_PER_G_CARB

    return Targets(
        calories=round(calories),
        protein_g=round(protein_g),
        carbs_g=round(carbs_g),
        fat_g=round(fat_g),
    )
