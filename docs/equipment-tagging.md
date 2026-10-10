---
type: concept
title: Equipment tagging
description: How each recipe's required-equipment field is derived at data-prep time.
tags: [data-prep, equipment, etl]
updated: 2026-09-16
links: [data-model.md, recommender-logic.md]
---

# Equipment tagging

The `recipe_equipment` field is NOT authored by the user and NOT set at runtime. It is derived once, at data-prep time, when loading the recipe dataset.

## Method (deterministic keyword rules over the recipe steps)
Scan each recipe's instruction text and map cooking verbs/nouns to the controlled equipment list:
- "bake", "preheat", "oven", "roast" -> oven
- "microwave" -> microwave
- "air fry", "air-fryer" -> air_fryer
- "boil water", "kettle", "steep" -> kettle
- "saute", "fry", "simmer", "stovetop", "pan", "cook on" -> induction (stovetop)
- no heat verbs ("toss", "assemble", "mix", "no-cook", "salad") -> salad/no-cook
A recipe can require more than one appliance. Default to the most specific match; when uncertain, tag conservatively (include the heat source it clearly needs).

## Optional
An LLM MAY be used at BUILD time to bulk-tag a large recipe set faster - this is offline data prep, never a runtime dependency, and results should be spot-checked. For a curated few-hundred-recipe seed, the keyword rules are enough.

## Output
Populates `recipe_equipment` so the recommender's subset check ([recommender-logic.md](recommender-logic.md)) works.

## Ingredient names that look like instructions
The rules match words, and some ingredient names contain one. "Baking soda" is
an ingredient, not a direction to use an oven, so phrases like it are masked out
of the text before any rule runs. This surfaced when dhokla, a steamed dish,
started reporting as oven-baked the moment baking soda was added to its
ingredient list, which would have hidden it from anyone without an oven.

Adding an ingredient whose name contains a heat verb means adding it to
`INGREDIENT_PHRASES` in `data/scripts/tag_equipment.py`.
