---
type: concept
title: Nutrition rules
description: How Fuelo computes targets and where nutrition values come from.
tags: [nutrition, targets, mifflin-st-jeor, data-sources]
updated: 2026-09-16
links: [data-model.md, recommender-logic.md]
---

# Nutrition rules

## Daily target computation (deterministic — plain arithmetic)
1. **BMR — Mifflin-St Jeor:**
   - Male:  BMR = 10*weight_kg + 6.25*height_cm - 5*age + 5
   - Female: BMR = 10*weight_kg + 6.25*height_cm - 5*age - 161
2. **TDEE = BMR * activity_factor** (sedentary 1.2, light 1.375, moderate 1.55, active 1.725, very active 1.9).
3. **Goal adjustment:**
   - Lose weight: TDEE - ~15-20% (moderate deficit).
   - Maintain: TDEE.
   - Gain weight / build muscle: TDEE + ~10-15% (surplus).
4. **Macro split (starting defaults; tunable):** protein ~1.6-2.2 g/kg bodyweight (higher for muscle gain), fat ~25-30% of calories, remainder carbs. Keep the split in one config so it can be adjusted.

Show targets as calories + grams of protein/carbs/fat.

## Nutrition values (grounding — NEVER LLM-generated)
- Primary source: **USDA FoodData Central** (free). Secondary for Indian foods: **IFCT** (Indian Food Composition Tables, 2017).
- Store per-ingredient composition (per 100 g). A recipe's nutrition = sum over its ingredients (quantity-scaled), divided by servings for per-serving values.
- Photo path: classify dish -> look up that recipe's per-standard-serving nutrition -> present as an ESTIMATE. Do not claim exact grams from an image.

## Rationale
Grounding on a real composition database is what makes the numbers defensible in a viva and safe for a health context. This is also why an LLM is never the nutrition source.
