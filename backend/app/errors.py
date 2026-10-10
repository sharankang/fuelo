"""Turn validation failures into copy a person can act on.

pydantic writes for developers. Left alone it produces messages like
"value is not a valid email address: The part after the @-sign is a special-use
or reserved name that cannot be used with email", which is accurate, useless to
the person typing, and leaks the library into the product.

This module maps each field to a human name and each failure to a sentence that
says what to do about it. Anything unmapped falls back to a generic sentence
naming the field rather than exposing the raw text, so a new field added later
degrades to plain rather than to jargon.
"""

from typing import Any

# Wire field name to what the user actually sees on the screen.
FIELD_LABELS: dict[str, str] = {
    "email": "Email",
    "password": "Password",
    "age": "Age",
    "sex": "Sex",
    "height_cm": "Height",
    "weight_kg": "Weight",
    "activity_level": "Activity level",
    "goal": "Goal",
    "dietary_preference": "Diet",
    "state": "State",
    "title": "Title",
    "steps": "Steps",
    "kind": "Kind",
    "recipe_id": "Recipe",
    "saved_meal_id": "Saved meal",
    "servings": "Servings",
    "quantity": "Quantity",
    "unit": "Unit",
    "ingredients": "Ingredients",
    "limit": "Limit",
    "dish_types": "Dish type",
    "period": "Period",
    "from": "From date",
    "to": "To date",
}

# Units shown alongside a range, so "between 100 and 250" reads as a length.
FIELD_UNITS: dict[str, str] = {
    "height_cm": " cm",
    "weight_kg": " kg",
    "age": " years",
}


def field_label(field: str) -> str:
    return FIELD_LABELS.get(field, field.replace("_", " ").capitalize())


def _range_sentence(field: str, error: dict[str, Any]) -> str | None:
    """Build "Age must be between 13 and 100 years" from pydantic's constraint."""
    context = error.get("ctx") or {}
    unit = FIELD_UNITS.get(field, "")
    label = field_label(field)
    kind = error["type"]
    if kind in ("greater_than_equal", "greater_than"):
        bound = context.get("ge", context.get("gt"))
        return f"{label} must be at least {bound:g}{unit}." if bound is not None else None
    if kind in ("less_than_equal", "less_than"):
        bound = context.get("le", context.get("lt"))
        return f"{label} must be at most {bound:g}{unit}." if bound is not None else None
    return None


def humanise(error: dict[str, Any]) -> str:
    """One readable sentence for one pydantic error."""
    # List indices are part of the path, not the name of anything. Without
    # dropping them, a bad value in dish_types[0] produced "Choose a valid 0."
    location = [
        str(part) for part in error["loc"][1:] if not isinstance(part, int)
    ]
    field = location[-1] if location else "request"
    label = field_label(field)
    kind = error["type"]

    if kind == "missing":
        return f"{label} is required."

    if field == "email":
        # Every email failure lands here, including the reserved-TLD case, so the
        # user is told what to do instead of what the RFC says.
        return "Enter a valid email address, for example you@example.com."

    if field == "password":
        if kind == "string_too_short":
            return "Password must be at least 8 characters."
        if kind == "string_too_long":
            return "Password must be 72 characters or fewer."
        return "Enter a valid password."

    ranged = _range_sentence(field, error)
    if ranged is not None:
        return ranged

    if kind == "enum":
        # Deliberately not listing the allowed values. They are internal wire
        # strings like "very_active", and every enum field is a picker in the
        # app, so the user can only reach this by calling the API directly.
        return f"Choose a valid {label.lower()}."

    if kind in ("int_parsing", "float_parsing", "int_type", "float_type"):
        return f"{label} must be a number."

    if kind == "string_too_short":
        return f"{label} cannot be empty."

    if kind == "value_error":
        # Raised by our own model validators, which are already written for people.
        message = str(error.get("msg", "")).removeprefix("Value error, ").strip()
        return message[:1].upper() + message[1:] + ("" if message.endswith(".") else ".")

    return f"{label} is not valid."


def summarise(errors: list[dict[str, Any]]) -> str:
    """Join the sentences, keeping order and dropping duplicates."""
    seen: list[str] = []
    for error in errors:
        sentence = humanise(error)
        if sentence not in seen:
            seen.append(sentence)
    return " ".join(seen)
