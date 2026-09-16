# Fuelo — Feature Spec

*Owner: Sharanpreet Kaur (2310993929). Co-Op Module-1 (22AI026). This is the source of truth for WHAT Fuelo does; docs/ explains HOW.*

## Concept
Fuelo derives a user's daily calorie/macro targets, recommends dishes they can actually cook from what they have (respecting allergies, diet, and available appliances), estimates nutrition (from ingredients or a food photo), lets them save meals, and charts nutrition progress over time.

## Core features
1. **Profile & targets** — inputs: age, sex, height, weight, activity level, goal (lose / gain / build muscle / maintain). Output: daily calorie + macronutrient targets (see docs/nutrition-rules.md).
2. **Pantry + constraints** — user ticks ingredients they have and crosses ones to exclude; same tick/cross for equipment (no-cook/salad, microwave, induction, kettle, oven, air-fryer). All from controlled lists — no free typing.
3. **Constrained recommender** — feasible dishes only (no excluded/allergen ingredient, no unavailable appliance), ranked by ingredient-match ratio + goal fit. Gap-filler: "1-2 items short -> buy X to unlock N dishes".
4. **Nutrition estimation** — (a) from a dish's ingredients: lookup + aggregate over the food-composition DB; (b) from a ready item: photo (capture OR upload) -> CNN classifies the dish -> per-standard-serving nutrition, shown as a labelled estimate.
5. **Save & track** — "My Meals" (the user's own recipes, WITH steps) and "Saved Recommendations" (dishes the app suggested) kept as SEPARATE collections; daily meal logging.
6. **Progress statistics** — weekly / monthly / longer trends of nutrition fulfilment (charts).
7. **Persistent constraints** — crosses persist across sessions (allergy / missing appliance); ticks reset each session (ingredient may be used up); user removes a cross manually.

## Explicit scope decisions
- Portion-size-from-photo is NOT attempted (open research problem). The photo path classifies the dish and reports nutrition per standard serving, clearly labelled an estimate.
- No clinical/medical dietary prescription. Fuelo is decision-support, not medical advice.
- Optional future stretch (not v1): a conversational nutrition assistant (would use an LLM + a small OKF/RAG knowledge base). Keep out of the core.

## Non-negotiable data grounding
All nutrition figures come from USDA FoodData Central + IFCT. Never LLM-generated.
