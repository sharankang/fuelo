"""Derive each recipe's required equipment from its instruction text.

This runs once at data-prep time, never at runtime, per docs/equipment-tagging.md.
The rules are the keyword mappings from that document, matched on word boundaries
so that "pan" does not fire inside "paneer" and "fry" does not fire inside "fryer".

Most specific match wins: air-fryer phrases are matched and then masked out of the
text before the stovetop rules run, so "air fry" does not also tag induction.

A recipe with no heat verb at all is tagged no_cook.

Ingredient names that happen to contain a cooking verb are masked out before any
rule runs. "Baking soda" is an ingredient, not an instruction to use an oven,
and tagging dhokla as oven-baked because its batter calls for soda would have
made the recipe unreachable for anyone without an oven ticked.
"""

import re

# Ordered most specific first. Each entry is (equipment name, list of patterns).
RULES: list[tuple[str, list[str]]] = [
    ("air_fryer", [r"air[ -]fry", r"air[ -]fryer"]),
    ("oven", [r"\bbake[sd]?\b", r"\bbaking\b", r"\bpreheat\b", r"\boven\b", r"\broast(ed|ing)?\b"]),
    ("microwave", [r"\bmicrowave[sd]?\b"]),
    ("kettle", [r"\bboil water\b", r"\bkettle\b", r"\bsteep\b"]),
    ("induction", [
        r"\bsaute\b", r"\bfry\b", r"\bfried\b", r"\bfrying\b", r"\bsimmer\b",
        r"\bstovetop\b", r"\bpan\b", r"\bcook on\b", r"\bflame\b", r"\bscramble\b",
        r"\bblanch\b", r"\bchar\b", r"\bhard boil\b",
    ]),
]

# Ingredient names containing a word that a rule below would otherwise fire on.
# Masked out of the text first, so they can never be read as an instruction.
INGREDIENT_PHRASES = [r"baking soda", r"baking powder"]

NO_COOK = "no_cook"


def tag(steps: str) -> list[str]:
    """Return the sorted list of equipment names a recipe's steps imply."""
    text = steps.lower()
    for phrase in INGREDIENT_PHRASES:
        text = re.sub(phrase, " ", text)
    found: list[str] = []
    for name, patterns in RULES:
        matched = False
        for pattern in patterns:
            if re.search(pattern, text):
                matched = True
        if matched:
            found.append(name)
            # Mask this rule's matches so a less specific rule cannot re-fire on
            # the same words, for example "air fry" also looking like "fry".
            for pattern in patterns:
                text = re.sub(pattern, " ", text)
    return sorted(found) if found else [NO_COOK]


if __name__ == "__main__":
    import json
    import pathlib

    recipes = json.loads(pathlib.Path("data/recipes.json").read_text())
    for recipe in recipes:
        print(f"{recipe['key']:34} {', '.join(tag(recipe['steps']))}")
