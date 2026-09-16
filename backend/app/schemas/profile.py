"""Profile request and response models, with the validation FR-3 requires."""

from pydantic import BaseModel, ConfigDict, Field

from app.models.enums import ActivityLevel, DietaryCategory, Goal, Sex


class ProfileIn(BaseModel):
    age: int = Field(ge=13, le=100)
    sex: Sex
    height_cm: float = Field(ge=100, le=250)
    weight_kg: float = Field(ge=25, le=300)
    activity_level: ActivityLevel
    goal: Goal
    dietary_preference: DietaryCategory | None = None


class ProfileOut(ProfileIn):
    model_config = ConfigDict(from_attributes=True)


class TargetOut(BaseModel):
    calories: int
    protein_g: int
    carbs_g: int
    fat_g: int


class ProfileEnvelope(BaseModel):
    """GET returns nulls before onboarding; PUT always returns both."""

    profile: ProfileOut | None
    targets: TargetOut | None
