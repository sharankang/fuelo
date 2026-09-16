"""Catalog endpoints. These are the fixed lists the app renders on the pantry
screen, which is why users never type an ingredient name (FR-5)."""

from fastapi import APIRouter, Depends
from sqlalchemy import select
from sqlalchemy.orm import Session

from app.db import get_db
from app.models import Equipment, Ingredient
from app.schemas.catalog import EquipmentOut, IngredientOut

router = APIRouter(prefix="/catalog", tags=["catalog"])


@router.get("/ingredients", response_model=list[IngredientOut])
def list_ingredients(db: Session = Depends(get_db)) -> list[Ingredient]:
    return list(db.scalars(select(Ingredient).order_by(Ingredient.category, Ingredient.name)))


@router.get("/equipment", response_model=list[EquipmentOut])
def list_equipment(db: Session = Depends(get_db)) -> list[Equipment]:
    return list(db.scalars(select(Equipment).order_by(Equipment.id)))
