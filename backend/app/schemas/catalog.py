"""Response models for the controlled ingredient and equipment vocabularies."""

from pydantic import BaseModel, ConfigDict

from app.models.enums import DietaryCategory


class IngredientOut(BaseModel):
    model_config = ConfigDict(from_attributes=True)

    id: int
    name: str
    category: str
    # The strictest diet that can eat it. The app uses this to stop offering a
    # vegetarian an ingredient they will never tick (FR-4).
    dietary_category: DietaryCategory


class EquipmentOut(BaseModel):
    model_config = ConfigDict(from_attributes=True)

    id: int
    name: str
