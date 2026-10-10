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
- **users** - id, email, password_hash, created_at.
- **profiles** - user_id (FK, 1:1), age, sex, height_cm, weight_kg, activity_level, goal. Drives target computation ([nutrition-rules.md](nutrition-rules.md)).
- **ingredients** - id, name, food_composition_ref (link to USDA/IFCT item), category, dietary_category, proxy_note, grams_per_piece, density_g_per_ml. Controlled vocabulary, 242 rows. `proxy_note` is set only when the ingredient has no USDA row of its own and borrows a named stand-in, so a borrowed number is traceable from the database alone (NFR-1); it is null for the other 232.
- **equipment** - id, name (salad/no-cook, microwave, induction, kettle, oven, air_fryer). Controlled vocabulary.
- **recipes** - id, name, steps (text), dietary_category (veg/vegan/egg/non-veg), servings, key (stable slug; classifier labels map to this).
- **recipes** - also carries `dish_type`, the course the dish belongs to, from a fixed eight-value vocabulary. NOT NULL with no server default: a default would let an untyped recipe through and surface as a dish filed under the wrong course, which is exactly the failure grouping is meant to prevent. Authored per recipe, never inferred, because no rule over names or ingredients puts "Mixed fruit salad" in desserts or "jacket potato" in sides.
- **recipe_ingredients** - recipe_id, ingredient_id, quantity, unit.
- **recipe_equipment** - recipe_id, equipment_id (required appliances; derived, see [equipment-tagging.md](equipment-tagging.md)).
- **nutrition** (per ingredient/100g and/or per recipe/serving) - calories, protein_g, carbs_g, fat_g. Sourced from USDA/IFCT.
- **user_pantry** - user_id, ingredient_id, state ENUM('tick','cross'), updated_at. See state rules below.
- **user_equipment** - user_id, equipment_id, state ENUM('tick','cross'). Same rules.
- **saved_meals** - user_id, kind ENUM('own','recommended'), recipe_id (nullable for own), title, steps (for 'own'), created_at. 'own' and 'recommended' are the two SEPARATE collections in the UI.
- **meal_logs** - user_id, recipe_id or saved_meal_id, logged_at, computed calories/macros snapshot. Feeds stats.

## Tick / cross state rules (easy to get wrong)
- **tick = "I have it now"** - transient. Cleared automatically at the start of each new session (the ingredient may have been used up). Ticks on equipment can be treated the same, though equipment rarely changes.
- **staple = "I always have this"** - PERSISTS across sessions. Counts as available exactly like a tick, and the session reset leaves it alone. Only the user removes a staple.
- **cross = "exclude"** - PERSISTS across sessions. It usually encodes an allergy (ingredient) or a missing appliance (equipment). Only the user removes a cross.

### Why a staple, and not just a longer-lived tick
A tick is cleared because the ingredient may have been used up, which is true of
tomatoes and false of turmeric. Salt, oil, spices, flour and jars are not
consumed by one dish, so under tick-only semantics every session opened with the
user re-ticking twenty or thirty things that had not changed. The predictable
outcome is that they stop bothering, and the recommender then believes they own
almost nothing and recommends accordingly.

A staple says "this does not run out" once, and the reset respects it.

Availability and persistence are separate questions, and staple is what
separates them:

| state  | available to cook with | survives a new session |
| ---    | ---                    | ---                    |
| tick   | yes                    | no                     |
| staple | yes                    | yes                    |
| cross  | no                     | yes                    |
| unset  | no                     | n/a, no row exists     |

The recommender only ever asks the first column, through
`PantryState.is_available`, so a staple cannot be available in the dish list and
missing from the gap filler or the surprise pick.

A cross still beats a staple. Crossing an item that was a staple replaces the
row, and the pin control is disabled while an item is crossed, because pinning
from a cross would quietly undo an exclusion that is usually an allergy.
- Implementation: on session start, delete rows where state='tick'; keep rows where state='cross'.

## Stats
Aggregate `meal_logs` vs the profile's targets over weekly / monthly / custom windows for the progress charts.

## Session boundary: the chosen trigger (decided in M2)

`specs/02-api.md` allows either an inferred session boundary or an explicit
endpoint, and requires the choice to be documented. Fuelo uses the **explicit
`POST /me/session/start`**, which the app calls once per run.

Why explicit rather than inferred:
- A server cannot reliably observe an app relaunch. The token outlives the
  process, so "first authenticated request after a gap" would need an arbitrary
  idle threshold, and that threshold would be invisible to the user.
- An explicit call is directly testable. A3 and A4 assert against one endpoint
  instead of against a timing rule.
- It keeps the clearing rule in one place rather than spread across every
  authenticated route.

Behaviour: delete this user's `user_pantry` and `user_equipment` rows whose state
is `tick`; leave every `cross` row untouched. The response reports how many rows
of each kind were cleared, which is what makes the effect assertable in a test.

### What counts as a new session (revised after web testing)

The endpoint is the trigger. The remaining question is when the app calls it,
and the first answer, "on launch", turned out to be wrong on web.

A browser reload is a launch. Every refresh re-ran the whole startup path, so a
user who ticked twenty-five ingredients and then refreshed lost all of them, and
opening the app in a second tab wiped the first tab's pantry. That is not a
session boundary in any sense the user would recognise, and it made the pantry
feel like it was losing data at random.

The rule now is that a session belongs to a **run of the app**, and the app asks
one question before clearing: has this run already started a session?

| Event | New session? | Why |
|---|---|---|
| Log in or sign up | Yes, always | A new sitting, possibly a different user. |
| Cold start: first load of a tab, or an app process launch | Yes | Nothing is carried over from before. |
| Page reload in the same tab | No | Same run, same sitting. |
| Switching tabs, pulling to refresh, a provider rebuilding | No | Not a launch at all. |
| Returning from the background | No | A backgrounded app is the same session. |

`SessionMarker` (`app/lib/state/session_marker.dart`) answers the question. It
is scoped to the run on both platforms: `sessionStorage` on web, which survives
a reload of the tab and dies with it, and a static field on mobile, where a
process launch is already a clean slate. Signing out clears it, so the next
login is unambiguously a new session.

A login clears ticks whether or not the marker is set, which is what keeps A4
true no matter how the user got to the login screen.

### Why "unset" is not a stored state
The wire vocabulary has three values (`tick`, `cross`, `unset`) but the database
enum has two. `unset` means no row exists, so setting an item to `unset` deletes
its row. This keeps "has the user expressed an opinion about this item" a single
question about row existence rather than a value check.

## Dietary preference reaches ingredients, not just dishes

Recipes carried a `dietary_category` from the start, and the recommender used it
to keep a lamb curry away from a vegetarian. Ingredients did not, so the same
user was still shown lamb, chicken, fish and prawns to tick in the pantry. The
dishes were filtered, the shopping list was not.

`ingredients.dietary_category` closes that, using the same four-value vocabulary
and the same rule: a preference admits its own category and every stricter one.

| Category | Count | Examples |
|---|---|---|
| vegan | 92 | vegetables, grains, pulses, nuts, spices, tofu, soya chunks |
| veg | 9 | milk, yogurt, paneer, butter, ghee, cream, cheeses, honey |
| egg | 2 | egg, mayonnaise |
| non_veg | 4 | chicken breast, fish fillet, lamb, prawns |

Two of these are worth stating because they are easy to get wrong. Honey is an
animal product, so vegetarian but not vegan. Mayonnaise is made with egg, so a
vegan cannot eat it even though it sits under condiments. Tofu and soya chunks
are the mirror image: they live in the protein category and are entirely vegan.

The data is authored, in `data/ingredients.csv`, and flows into the generated
`nutrition_composition.csv` through `data/scripts/resolve_usda.py`. Whether milk
is vegan is a fact about the food, not something to infer at runtime.

### Why an excluded ingredient is not stored as a cross

The app draws these struck through and untickable, but it does **not** write a
`cross` row for them. A cross is the user's own decision and only the user
removes it (above), so a cross written on their behalf would outlive the
preference that caused it: switch back from vegetarian to eating everything, and
chicken would still be excluded with nothing on screen explaining why.

The exclusion is derived from the profile every time the list is drawn. Changing
the preference in Settings takes effect immediately and leaves nothing behind.

Ticks on now-excluded ingredients are left alone for the same reason. They are
harmless, because no dish a vegetarian can be recommended contains chicken, so
a stale chicken tick can never affect a match ratio. If the user switches back,
their pantry is as they left it.

## The session reset, exactly
`POST /me/session/start` deletes pantry and equipment rows whose state is
`tick`. It does not enumerate what to keep. Staples and crosses therefore
survive because they are not ticks, not because a second rule says so, and
adding a fourth state later would inherit the same protection without an edit
here. The response reports only how many ticks were deleted.

## The pantry summary is a view, not a new state
The Pantry screen lists the user's current staples, ticks and crosses in a panel above
the catalog. It is worth being explicit that this adds no state: it reads the
same pantry rows the catalog rows read, and removing an item from it issues the
same write as tapping that item's control in the list, namely setting it to
unset.

So the rules above are untouched. Ticks still clear when a new session starts;
staples and crosses still persist until the user removes them. The panel makes
those behaviours visible by labelling each group with its consequence, "Clears
next session" against the ticks and "Stays until you remove it" against the
other two, which is the part of this screen users most often get wrong.

