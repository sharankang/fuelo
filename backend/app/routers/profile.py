"""Profile capture and the derived daily targets (FR-3, FR-4)."""

from fastapi import APIRouter, Depends
from sqlalchemy.orm import Session

from app.db import get_db
from app.deps import get_current_user
from app.models import Profile, User
from app.schemas.profile import ProfileEnvelope, ProfileIn, ProfileOut, TargetOut
from app.services.targets import compute_targets

router = APIRouter(prefix="/me", tags=["profile"])


def targets_for(profile: Profile) -> TargetOut:
    computed = compute_targets(
        sex=profile.sex,
        age=profile.age,
        height_cm=profile.height_cm,
        weight_kg=profile.weight_kg,
        activity_level=profile.activity_level,
        goal=profile.goal,
    )
    return TargetOut(**computed.__dict__)


@router.get("/profile", response_model=ProfileEnvelope)
def read_profile(user: User = Depends(get_current_user)) -> ProfileEnvelope:
    if user.profile is None:
        return ProfileEnvelope(profile=None, targets=None)
    return ProfileEnvelope(
        profile=ProfileOut.model_validate(user.profile),
        targets=targets_for(user.profile),
    )


@router.put("/profile", response_model=ProfileEnvelope)
def save_profile(
    body: ProfileIn,
    user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
) -> ProfileEnvelope:
    profile = user.profile
    if profile is None:
        profile = Profile(user_id=user.id)
        db.add(profile)
    for field, value in body.model_dump().items():
        setattr(profile, field, value)
    db.commit()
    db.refresh(profile)
    # Targets are always recomputed from the profile just saved, so changing the
    # goal changes the targets in the same response (FR-4).
    return ProfileEnvelope(
        profile=ProfileOut.model_validate(profile), targets=targets_for(profile)
    )
