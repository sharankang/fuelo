"""Saved meals, meal logs, and progress statistics (FR-13 to FR-16)."""

from datetime import date, datetime, time, timedelta, timezone

from fastapi import APIRouter, Depends, HTTPException, Query, status
from sqlalchemy import select
from sqlalchemy.orm import Session

from app.db import get_db
from app.deps import get_current_user
from app.models import MealLog, Recipe, SavedMeal, User
from app.models.enums import SavedMealKind
from app.routers.nutrition import to_out
from app.routers.profile import targets_for
from app.schemas.meals import (
    Adherence,
    DayIntake,
    LogIn,
    LogOut,
    SavedMealIn,
    SavedMealOut,
    StatsOut,
)
from app.schemas.nutrition import NutritionValueOut
from app.services.nutrition import NutritionValue, recipe_totals

router = APIRouter(prefix="/me", tags=["meals"])


def _as_out(meal: SavedMeal) -> SavedMealOut:
    return SavedMealOut(
        id=meal.id,
        kind=meal.kind,
        title=meal.title,
        recipe_id=meal.recipe_id,
        steps=meal.steps,
        created_at=meal.created_at,
    )


@router.get("/meals", response_model=list[SavedMealOut])
def list_meals(
    kind: SavedMealKind = Query(...),
    user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
) -> list[SavedMealOut]:
    """Always filtered by kind, so the two collections never bleed into each other."""
    meals = db.scalars(
        select(SavedMeal)
        .where(SavedMeal.user_id == user.id, SavedMeal.kind == kind)
        .order_by(SavedMeal.created_at.desc(), SavedMeal.id.desc())
    ).all()
    return [_as_out(m) for m in meals]


@router.post("/meals", response_model=SavedMealOut, status_code=status.HTTP_201_CREATED)
def save_meal(
    body: SavedMealIn,
    user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
) -> SavedMealOut:
    if body.kind is SavedMealKind.own:
        meal = SavedMeal(
            user_id=user.id, kind=body.kind, title=body.title.strip(), steps=body.steps.strip()
        )
    else:
        recipe = db.get(Recipe, body.recipe_id)
        if recipe is None:
            raise HTTPException(status_code=status.HTTP_404_NOT_FOUND, detail="That recipe no longer exists.")
        # The title is copied from the recipe so the list renders without a join.
        meal = SavedMeal(
            user_id=user.id, kind=body.kind, title=recipe.name, recipe_id=recipe.id, steps=None
        )
    db.add(meal)
    db.commit()
    db.refresh(meal)
    return _as_out(meal)


@router.delete("/meals/{meal_id}", status_code=status.HTTP_204_NO_CONTENT)
def delete_meal(
    meal_id: int, user: User = Depends(get_current_user), db: Session = Depends(get_db)
) -> None:
    meal = db.scalar(
        select(SavedMeal).where(SavedMeal.id == meal_id, SavedMeal.user_id == user.id)
    )
    if meal is None:
        raise HTTPException(status_code=status.HTTP_404_NOT_FOUND, detail="That saved meal no longer exists.")
    db.delete(meal)
    db.commit()


def _snapshot_for(db: Session, body: LogIn) -> tuple[str, NutritionValue, int | None, int | None]:
    """Resolve what is being logged into a nutrition snapshot taken right now.

    An own meal has no ingredient list, so it logs as zeroes with its title kept.
    That is honest: Fuelo does not invent numbers for a recipe it cannot cost out.
    """
    if body.recipe_id is not None:
        recipe = db.get(Recipe, body.recipe_id)
        if recipe is None:
            raise HTTPException(status_code=status.HTTP_404_NOT_FOUND, detail="That recipe no longer exists.")
        _, per_serving = recipe_totals(recipe)
        return recipe.name, per_serving, recipe.id, None

    meal = db.get(SavedMeal, body.saved_meal_id)
    if meal is None:
        raise HTTPException(status_code=status.HTTP_404_NOT_FOUND, detail="That saved meal no longer exists.")
    if meal.recipe_id is not None:
        recipe = db.get(Recipe, meal.recipe_id)
        _, per_serving = recipe_totals(recipe)
        return meal.title, per_serving, recipe.id, meal.id
    return meal.title, NutritionValue(0.0, 0.0, 0.0, 0.0), None, meal.id


@router.post("/logs", response_model=LogOut, status_code=status.HTTP_201_CREATED)
def create_log(
    body: LogIn,
    user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
) -> LogOut:
    label, snapshot, recipe_id, saved_meal_id = _snapshot_for(db, body)
    entry = MealLog(
        user_id=user.id,
        recipe_id=recipe_id,
        saved_meal_id=saved_meal_id,
        label=label,
        calories=snapshot.calories,
        protein_g=snapshot.protein_g,
        carbs_g=snapshot.carbs_g,
        fat_g=snapshot.fat_g,
        logged_at=body.logged_at or datetime.now(timezone.utc),
    )
    db.add(entry)
    db.commit()
    db.refresh(entry)
    return LogOut(
        id=entry.id,
        label=entry.label,
        snapshot=to_out(snapshot),
        logged_at=entry.logged_at,
    )


def _log_value(entry: MealLog) -> NutritionValue:
    return NutritionValue(entry.calories, entry.protein_g, entry.carbs_g, entry.fat_g)


@router.get("/logs", response_model=list[LogOut])
def list_logs(
    from_: datetime | None = Query(default=None, alias="from"),
    to: datetime | None = Query(default=None),
    user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
) -> list[LogOut]:
    query = select(MealLog).where(MealLog.user_id == user.id)
    if from_ is not None:
        query = query.where(MealLog.logged_at >= from_)
    if to is not None:
        query = query.where(MealLog.logged_at <= to)
    entries = db.scalars(query.order_by(MealLog.logged_at.desc())).all()
    return [
        LogOut(
            id=e.id,
            label=e.label,
            snapshot=to_out(_log_value(e)),
            logged_at=e.logged_at,
        )
        for e in entries
    ]


@router.delete("/logs/{log_id}", status_code=status.HTTP_204_NO_CONTENT)
def delete_log(
    log_id: int,
    user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
) -> None:
    """Remove a logged meal.

    Logging is one tap and easy to do twice, or to the wrong dish, and until now
    there was no way back: the entry only showed up as a slightly taller bar on
    a chart. A log the user cannot correct is a log they stop trusting.

    Deletes the row rather than marking it, because the snapshot exists to feed
    the charts and a soft-deleted one would just be a row every query has to
    remember to skip.
    """
    entry = db.get(MealLog, log_id)
    if entry is None or entry.user_id != user.id:
        # Same answer either way, so a wrong id cannot be used to find out
        # whether someone else's log exists.
        raise HTTPException(
            status_code=status.HTTP_404_NOT_FOUND,
            detail="That logged meal is no longer there.",
        )
    db.delete(entry)
    db.commit()


def _window(period: str, from_: date | None, to: date | None) -> tuple[date, date]:
    today = datetime.now(timezone.utc).date()
    if period == "week":
        return today - timedelta(days=6), today
    if period == "month":
        return today - timedelta(days=29), today
    if from_ is None or to is None:
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail="Choose both a start and an end date for a custom period.",
        )
    if from_ > to:
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST, detail="The start date must come before the end date."
        )
    return from_, to


@router.get("/stats", response_model=StatsOut)
def read_stats(
    period: str = Query(default="week", pattern="^(week|month|custom)$"),
    from_: date | None = Query(default=None, alias="from"),
    to: date | None = Query(default=None),
    user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
) -> StatsOut:
    start, end = _window(period, from_, to)
    start_dt = datetime.combine(start, time.min, tzinfo=timezone.utc)
    end_dt = datetime.combine(end, time.max, tzinfo=timezone.utc)

    entries = db.scalars(
        select(MealLog).where(
            MealLog.user_id == user.id,
            MealLog.logged_at >= start_dt,
            MealLog.logged_at <= end_dt,
        )
    ).all()

    totals: dict[date, NutritionValue] = {}
    for entry in entries:
        day = entry.logged_at.astimezone(timezone.utc).date()
        totals[day] = totals.get(day, NutritionValue(0.0, 0.0, 0.0, 0.0)) + _log_value(entry)

    # Every day in the window appears, so a chart has a continuous x axis and an
    # empty period returns empty intake rather than an error (FR-16).
    days: list[DayIntake] = []
    cursor = start
    while cursor <= end:
        value = totals.get(cursor, NutritionValue(0.0, 0.0, 0.0, 0.0))
        days.append(DayIntake(date=cursor, intake=to_out(value)))
        cursor += timedelta(days=1)

    targets = targets_for(user.profile) if user.profile is not None else None
    adherence = None
    if targets is not None and days:
        day_count = len(days)
        mean = NutritionValue(
            sum(d.intake.calories for d in days) / day_count,
            sum(d.intake.protein_g for d in days) / day_count,
            sum(d.intake.carbs_g for d in days) / day_count,
            sum(d.intake.fat_g for d in days) / day_count,
        )

        def pct(actual: float, target: int) -> float:
            return round(actual / target * 100, 1) if target else 0.0

        adherence = Adherence(
            calories_pct=pct(mean.calories, targets.calories),
            protein_pct=pct(mean.protein_g, targets.protein_g),
            carbs_pct=pct(mean.carbs_g, targets.carbs_g),
            fat_pct=pct(mean.fat_g, targets.fat_g),
        )

    return StatsOut(period=period, days=days, targets=targets, adherence=adherence)
