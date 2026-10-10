---
type: concept
title: Nutrition rules
description: How Fuelo computes targets and where nutrition values come from.
tags: [nutrition, targets, mifflin-st-jeor, data-sources]
updated: 2026-09-16
links: [data-model.md, recommender-logic.md]
---

# Nutrition rules

## Daily target computation (deterministic - plain arithmetic)
1. **BMR - Mifflin-St Jeor:**
   - Male:  BMR = 10*weight_kg + 6.25*height_cm - 5*age + 5
   - Female: BMR = 10*weight_kg + 6.25*height_cm - 5*age - 161
2. **TDEE = BMR * activity_factor** (sedentary 1.2, light 1.375, moderate 1.55, active 1.725, very active 1.9).
3. **Goal adjustment:**
   - Lose weight: TDEE - ~15-20% (moderate deficit).
   - Maintain: TDEE.
   - Gain weight / build muscle: TDEE + ~10-15% (surplus).
4. **Macro split (starting defaults; tunable):** protein ~1.6-2.2 g/kg bodyweight (higher for muscle gain), fat ~25-30% of calories, remainder carbs. Keep the split in one config so it can be adjusted.

Show targets as calories + grams of protein/carbs/fat.

## Nutrition values (grounding - NEVER LLM-generated)
- Primary source: **USDA FoodData Central** (free). Secondary for Indian foods: **IFCT** (Indian Food Composition Tables, 2017).
- Store per-ingredient composition (per 100 g). A recipe's nutrition = sum over its ingredients (quantity-scaled), divided by servings for per-serving values.
- Photo path: classify dish -> look up that recipe's per-standard-serving nutrition -> present as an ESTIMATE. Do not claim exact grams from an image.

## Rationale
Grounding on a real composition database is what makes the numbers defensible in a viva and safe for a health context. This is also why an LLM is never the nutrition source.

## Composition sourcing as built (M1)

The catalog's 242 ingredients are pinned to USDA **SR Legacy (2018-04)** rows. The
pipeline is three committed scripts under `data/scripts/`:

1. `build_usda_index.py` reduces the USDA bulk JSON to a per-100g index. The bulk
   file lives in the git-ignored `data/raw/`, so it is a regenerable input, not a
   committed artifact.
2. `resolve_usda.py` matches each catalog row's search query against that index
   and writes `data/nutrition_composition.csv`, which IS committed. Seeding
   therefore needs no network, which is what makes NFR-2 hold.
3. `tag_equipment.py` derives `recipe_equipment` from the recipe steps using the
   keyword rules in [equipment-tagging.md](equipment-tagging.md).

Matching rule: every pipe-separated term of the query must appear in the USDA
description, and the shortest matching description wins. SR Legacy descriptions
grow as they get more specific, so the shortest full match is the plainest form
of the food.

### Documented proxies (the IFCT gap)

IFCT 2017 is named as the secondary source for Indian foods, but ifct2017.com was
unreachable at build time and IFCT publishes no free bulk download. Rather than
recite figures from memory, which is exactly what NFR-1 forbids, eight Indian
items use a real USDA food as a **documented proxy**. The substitution is recorded
per row in the `proxy_note` column of `data/ingredients.csv` and
`data/nutrition_composition.csv`, so it stays visible instead of silent:

| Ingredient | USDA proxy | Why |
| --- | --- | --- |
| Paneer | Cheese, ricotta, whole milk | Closest fresh unripened whole-milk cheese |
| Flattened rice (poha) | Rice, white, long-grain, raw | Poha is parboiled flattened rice |
| Jaggery | Sugars, brown | Both are unrefined cane sugar |
| Soya chunks | Soy protein concentrate | Closest defatted soy product |
| Vermicelli | Noodles, japanese, somen, dry | Closest thin dried wheat noodle |
| Curry leaves | Coriander (cilantro) leaves, raw | Fresh-herb proxy, used in pinches |
| Garam masala | Spices, curry powder | Closest ground mixed-spice blend |
| Asafoetida | Wheat flour, white, all-purpose | Compounded hing is mostly wheat flour, used in pinches |
| Star anise | Spices, anise seed | No star anise row; closest aniseed-flavoured spice |
| Carom seeds (ajwain) | Spices, thyme, dried | Closest thymol-dominant dried spice |
| Chilli flakes | Spices, pepper, red or cayenne | The same dried red chilli, differing only in grind |

Bottle gourd needed no proxy: USDA carries it as "Gourd, white-flowered (calabash)".

Ten of 242 is the whole of it. Two candidates were **dropped rather than proxied**,
because a proxy is only honest when the stand-in is nutritionally close:

- **Fresh fenugreek leaf (methi)** would have had to borrow fenugreek *seed*, at
  323 kcal against the leaf's roughly 49. A sevenfold error is not a proxy, it is
  a wrong number, so the leaf is not in the catalog. The seed is, under its own name.
- **Dry pinto beans** have no raw row with complete macros in SR Legacy. The only
  "raw" match is the *sprouted* bean at 62 kcal, a different food from the 340 kcal
  dry bean, so pinto was dropped. Black, navy, lima, adzuki and kidney beans all
  resolve properly and cover the same cooking role.

The substitution is also stored on the ingredient row itself, in
`ingredients.proxy_note`, so a borrowed figure stays traceable from the database
alone and not only from the repo.

Every number in the database therefore traces to a real USDA row. If verified IFCT
values are supplied later, replace the affected rows and set `source` to `IFCT2017`.
No other change is needed.

### Added for the classifier recipes (M6)

`Gram flour` was added to the catalog to support the pakode and dhokla recipes
written for the image classes. It resolves to USDA 174288 "Chickpea flour
(besan)", a direct match rather than a proxy, so the catalog is now 107
ingredients with the same 8 documented proxies as before.

The 17 recipes authored for the classifier classes use only catalog ingredients
and follow the same rules as the rest: composition from USDA, equipment derived
from the steps. See [ml-model.md](ml-model.md) for the class-to-recipe mapping.

## Checking a figure from inside the app
Every claim on this page is only worth as much as a reader's ability to test it,
so the app exposes the arithmetic rather than just the result. `GET /recipes/{id}`
returns a `breakdown`: one line per ingredient carrying the quantity, the grams
it converts to, the `food_composition_ref` its composition was read from, that
row's per-100g values, and the product. The lines sum to `total`, and
`total / servings` is the per-serving figure the screen leads with.

Two details matter for that to be honest rather than decorative:

- **The sum is taken before rounding.** Lines are shown to one decimal place, so
  adding the visible numbers by hand can land a fraction off the visible total.
  The screen says so. Rounding each line first and summing those would make the
  column add up perfectly and the total slightly wrong, which is the worse trade.
- **Unit conversions are shown, not folded in.** A quantity in millilitres or
  pieces reaches grams through a density or a per-piece weight, and that step is
  where a plausible number can go wrong without looking wrong. The grams appear
  on the line.

Proxy substitutions appear on the line they affect. A borrowed figure is the one
a reader most needs flagged, and expecting them to find it in this file instead
would defeat the purpose.

