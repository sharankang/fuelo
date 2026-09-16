---
type: concept
title: Data model
description: Postgres entities, relationships, and the tick/cross persistence rules.
tags: [database, schema, postgres]
updated: 2026-09-16
links: [recommender-logic.md, equipment-tagging.md, architecture.md]
---

# Data model

Relational (PostgreSQL). SQLAlchemy models + Alembic migrations. Names are indicative.

## Entities
- **users** — id, email, password_hash, created_at.
- **profiles** — user_id (FK, 1:1), age, sex, height_cm, weight_kg, activity_level, goal. Drives target computation ([nutrition-rules.md](nutrition-rules.md)).
- **ingredients** — id, name, food_composition_ref (link to USDA/IFCT item), category. Controlled vocabulary.
- **equipment** — id, name (salad/no-cook, microwave, induction, kettle, oven, air_fryer). Controlled vocabulary.
- **recipes** — id, name, steps (text), dietary_category (veg/vegan/egg/non-veg), servings, key (stable slug; classifier labels map to this).
- **recipe_ingredients** — recipe_id, ingredient_id, quantity, unit.
- **recipe_equipment** — recipe_id, equipment_id (required appliances; derived, see [equipment-tagging.md](equipment-tagging.md)).
- **nutrition** (per ingredient/100g and/or per recipe/serving) — calories, protein_g, carbs_g, fat_g. Sourced from USDA/IFCT.
- **user_pantry** — user_id, ingredient_id, state ENUM('tick','cross'), updated_at. See state rules below.
- **user_equipment** — user_id, equipment_id, state ENUM('tick','cross'). Same rules.
- **saved_meals** — user_id, kind ENUM('own','recommended'), recipe_id (nullable for own), title, steps (for 'own'), created_at. 'own' and 'recommended' are the two SEPARATE collections in the UI.
- **meal_logs** — user_id, recipe_id or saved_meal_id, logged_at, computed calories/macros snapshot. Feeds stats.

## Tick / cross state rules (easy to get wrong)
- **tick = "I have it"** — transient. Cleared automatically at the start of each new session (the ingredient may have been used up). Ticks on equipment can be treated the same, though equipment rarely changes.
- **cross = "exclude"** — PERSISTS across sessions. It usually encodes an allergy (ingredient) or a missing appliance (equipment). Only the user removes a cross.
- Implementation: on session start, delete rows where state='tick'; keep rows where state='cross'.

## Stats
Aggregate `meal_logs` vs the profile's targets over weekly / monthly / custom windows for the progress charts.
