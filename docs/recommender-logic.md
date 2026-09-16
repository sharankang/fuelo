---
type: concept
title: Recommender logic
description: The deterministic filter, ranking, and gap-filler for dish recommendations.
tags: [recommender, algorithm, deterministic]
updated: 2026-09-16
links: [data-model.md, nutrition-rules.md, equipment-tagging.md]
---

# Recommender logic

**Deterministic. No ML, no LLM, no vector search.** It is constraint filtering + scoring over Postgres.

## Inputs
- User's ticked ingredients (have), crossed ingredients (exclude; includes allergies).
- User's available equipment (ticked) and unavailable/crossed equipment.
- Dietary preference.
- Remaining daily budget (targets minus what's already logged today) from [nutrition-rules.md](nutrition-rules.md).

## Step 1 — Filter to the feasible set
Keep a recipe only if ALL hold:
- it requires no crossed/allergen ingredient;
- every appliance in its `recipe_equipment` is one the user has (subset check);
- its `dietary_category` is compatible with the user's preference.

## Step 2 — Rank the feasible set
Score each feasible recipe by a weighted combination of:
- **ingredient-match ratio** = (# recipe ingredients the user has) / (total recipe ingredients). Higher = less shopping.
- **goal fit** = how well the recipe's per-serving nutrition fits the remaining daily budget (closer without large overshoot = better).
Keep the weights in one config constant so they're tunable. Sort descending.

## Step 3 — Gap-filler (actionable extra)
Among near-miss recipes (feasible except for 1-2 missing ingredients), aggregate which single ingredient, if bought, unlocks the most dishes. Surface as: "Buy X to unlock N more dishes." Purely a count over the catalogue; deterministic.

## Notes
- Controlled-vocabulary input means exact ingredient/equipment IDs — no fuzzy/semantic matching needed here.
- ML-based personalisation (learning taste from history) is explicitly OUT of v1 (cold-start, no data). Revisit only if there's time and real usage data.
