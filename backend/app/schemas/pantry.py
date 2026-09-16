"""Pantry request and response models.

The wire vocabulary has three states while the database stores only two. "unset"
means no row exists, so setting an item to "unset" deletes its row rather than
storing a third enum value. See docs/data-model.md.
"""

import enum

from pydantic import BaseModel


class PantryStateIn(str, enum.Enum):
    tick = "tick"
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
    cleared_ingredient_ticks: int
    cleared_equipment_ticks: int
