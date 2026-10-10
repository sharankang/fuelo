"""Pantry request and response models.

The wire vocabulary has four states while the database stores three. "unset"
means no row exists, so setting an item to "unset" deletes its row rather than
storing a fourth enum value. See docs/data-model.md.
"""

import enum

from pydantic import BaseModel


class PantryStateIn(str, enum.Enum):
    tick = "tick"
    staple = "staple"
    cross = "cross"
    unset = "unset"


class StateUpdate(BaseModel):
    state: PantryStateIn


class IngredientState(BaseModel):
    ingredient_id: int
    state: PantryStateIn


class EquipmentState(BaseModel):
    equipment_id: int
    state: PantryStateIn


class PantryOut(BaseModel):
    ingredients: list[IngredientState]
    equipment: list[EquipmentState]


class SessionStartOut(BaseModel):
    """Counts of what the reset removed. Staples and crosses are never in it."""

    cleared_ingredient_ticks: int
    cleared_equipment_ticks: int
