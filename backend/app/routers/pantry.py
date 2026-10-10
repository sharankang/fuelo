"""Pantry state: tick, staple, cross, and the session reset.

The three are asymmetric on purpose (docs/data-model.md):
  tick   = "I have it now", transient, cleared when a new session starts,
           because the ingredient may have been used up.
  staple = "I always have this", persistent. Available exactly like a tick and
           untouched by the reset, for the things a tick models badly: salt,
           oil, spices, jars. Only the user removes it.
  cross  = "exclude this", persistent, because it usually encodes an allergy or
           a missing appliance. Only the user clears it.

The reset deletes rows whose state is tick and nothing else, so staples and
crosses survive by construction rather than by a second rule that could drift
from this one.

Session boundary: an explicit POST /me/session/start, which the app calls once on
launch. 02-api.md allows either that or an inferred boundary and asks which is
used to be documented. The explicit call is the one implemented, because a server
cannot observe an app relaunch reliably and an inferred rule would not be
testable. A3 and A4 both check against this trigger.
"""

from fastapi import APIRouter, Depends, HTTPException, status
from sqlalchemy import delete, select
from sqlalchemy.orm import Session

from app.db import get_db
from app.deps import get_current_user
from app.models import Equipment, Ingredient, User, UserEquipment, UserPantry
from app.models.enums import PantryState
from app.schemas.pantry import (
    EquipmentState,
    IngredientState,
    PantryOut,
    PantryStateIn,
    SessionStartOut,
    StateUpdate,
)

router = APIRouter(prefix="/me", tags=["pantry"])


@router.get("/pantry", response_model=PantryOut)
def read_pantry(
    user: User = Depends(get_current_user), db: Session = Depends(get_db)
) -> PantryOut:
    ingredient_rows = db.scalars(select(UserPantry).where(UserPantry.user_id == user.id))
    equipment_rows = db.scalars(select(UserEquipment).where(UserEquipment.user_id == user.id))
    return PantryOut(
        ingredients=[
            IngredientState(ingredient_id=row.ingredient_id, state=PantryStateIn(row.state.value))
            for row in ingredient_rows
        ],
        equipment=[
            EquipmentState(equipment_id=row.equipment_id, state=PantryStateIn(row.state.value))
            for row in equipment_rows
        ],
    )


def _set_state(
    db: Session,
    model: type[UserPantry] | type[UserEquipment],
    owner_column,
    user_id: int,
    item_id: int,
    requested: PantryStateIn,
):
    row = db.scalar(
        select(model).where(model.user_id == user_id, owner_column == item_id)
    )
    if requested is PantryStateIn.unset:
        if row is not None:
            db.delete(row)
        db.commit()
        return None

    if row is None:
        row = model(user_id=user_id, state=PantryState(requested.value))
        setattr(row, owner_column.key, item_id)
        db.add(row)
    else:
        row.state = PantryState(requested.value)
    db.commit()
    return row


@router.put("/pantry/ingredient/{ingredient_id}", response_model=IngredientState)
def set_ingredient_state(
    ingredient_id: int,
    body: StateUpdate,
    user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
) -> IngredientState:
    if db.get(Ingredient, ingredient_id) is None:
        raise HTTPException(status_code=status.HTTP_404_NOT_FOUND, detail="That ingredient is not in the catalog.")
    _set_state(db, UserPantry, UserPantry.ingredient_id, user.id, ingredient_id, body.state)
    return IngredientState(ingredient_id=ingredient_id, state=body.state)


@router.put("/pantry/equipment/{equipment_id}", response_model=EquipmentState)
def set_equipment_state(
    equipment_id: int,
    body: StateUpdate,
    user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
) -> EquipmentState:
    if db.get(Equipment, equipment_id) is None:
        raise HTTPException(status_code=status.HTTP_404_NOT_FOUND, detail="That equipment is not in the catalog.")
    _set_state(db, UserEquipment, UserEquipment.equipment_id, user.id, equipment_id, body.state)
    return EquipmentState(equipment_id=equipment_id, state=body.state)


@router.post("/session/start", response_model=SessionStartOut)
def start_session(
    user: User = Depends(get_current_user), db: Session = Depends(get_db)
) -> SessionStartOut:
    """Begin a new session: drop every tick, keep staples and crosses
    (FR-7, A3, A4, A25)."""
    ingredients = db.execute(
        delete(UserPantry).where(
            UserPantry.user_id == user.id, UserPantry.state == PantryState.tick
        )
    ).rowcount
    equipment = db.execute(
        delete(UserEquipment).where(
            UserEquipment.user_id == user.id, UserEquipment.state == PantryState.tick
        )
    ).rowcount
    db.commit()
    return SessionStartOut(
        cleared_ingredient_ticks=ingredients, cleared_equipment_ticks=equipment
    )
