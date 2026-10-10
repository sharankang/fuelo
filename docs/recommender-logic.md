---
type: concept
title: Recommender logic
description: The deterministic filter, ranking, and gap-filler for dish recommendations.
tags: [recommender, algorithm, deterministic]
updated: 2026-10-10
links: [data-model.md, nutrition-rules.md, equipment-tagging.md]
---

# Recommender logic

**Deterministic. No ML, no LLM, no vector search.** It is constraint filtering + scoring over Postgres.

## Inputs
- User's available ingredients, meaning ticked (have now) or kept as a staple (always have). The two differ only in how long they last, which is not a question the recommender asks; both read through one `is_available` rule. Crossed ingredients are excluded, and a cross beats a staple.
- User's available equipment (ticked or stapled) and unavailable/crossed equipment.
- Dietary preference.
- Remaining daily budget (targets minus what's already logged today) from [nutrition-rules.md](nutrition-rules.md).

## Step 1 - Filter to the feasible set
Keep a recipe only if ALL hold:
- it requires no crossed/allergen ingredient;
- every appliance in its `recipe_equipment` is one the user has (subset check);
- its `dietary_category` is compatible with the user's preference.

## Step 2 - Rank the feasible set
Score each feasible recipe by a weighted combination of:
- **ingredient-match ratio** = (# recipe ingredients the user has) / (total recipe ingredients). Higher = less shopping.
- **goal fit** = how well the recipe's per-serving nutrition fits the remaining daily budget (closer without large overshoot = better).
Keep the weights in one config constant so they're tunable. Sort descending.

## Step 3 - Gap-filler (actionable extra)
Among near-miss recipes (feasible except for 1-2 missing ingredients), aggregate which single ingredient, if bought, unlocks the most dishes. Surface as: "Buy X to unlock N more dishes." Purely a count over the catalogue; deterministic.

## Step 4 - Surprise me (the one random thing here)
A single dish drawn uniformly at random from the step-1 feasible set, returned with its full recipe. Uniform rather than score-weighted on purpose: step 2 already surfaces the best matches, so a weighted draw would keep returning the same few dishes and stop being a surprise.

This is the only non-deterministic path in the recommender, and it is confined to the choice of row. Feasibility and ranking are untouched, so a dish that is unsafe to suggest (crossed ingredient, missing appliance, wrong dietary category) is unreachable here exactly as it is in the list. An empty feasible set returns nothing rather than relaxing a constraint to find something.

## Step 5 - Course filter (a view, not a constraint)
The caller may narrow the ranked list to a set of `dish_type` values. This is applied *after* steps 1 and 2, never inside them, and is the only thing in the recommender that is about what the user wants to look at rather than what they can cook.

Two consequences follow, and both are deliberate:
- Filtering cannot change the order. The filtered list is the ranked list with rows removed, so a dish never moves up because another was hidden.
- The gap filler does not narrow. "Buy X to unlock N more dishes" is a fact about the pantry, and looking only at desserts does not make the other dishes stop existing. Filtering it would move the number for no reason the user could see.

## Notes
- Controlled-vocabulary input means exact ingredient/equipment IDs - no fuzzy/semantic matching needed here.
- ML-based personalisation (learning taste from history) is explicitly OUT of v1 (cold-start, no data). Revisit only if there's time and real usage data.
