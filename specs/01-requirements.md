---
type: spec
title: Functional Requirements
description: Numbered, testable requirements with acceptance criteria.
tags: [spec, requirements, acceptance]
updated: 2026-09-16
links: [../docs/data-model.md, ../docs/recommender-logic.md, ../docs/nutrition-rules.md]
---

# 01 - Functional Requirements

Each requirement has an ID and acceptance criteria (AC) in Given/When/Then form. "The system" means backend plus app unless stated.

## Auth
- **FR-1 Sign up.** A new user registers with email and password.
  - AC: Given a valid unused email and a password, when the user submits sign up, then an account is created and the user is authenticated.
  - AC: Given an email already registered, when the user submits sign up, then the system returns a clear "email already in use" error and no account is created.
- **FR-2 Log in.** A registered user logs in and receives an auth token used for subsequent requests.
  - AC: Given correct credentials, when the user logs in, then a token is returned and protected endpoints accept it.
  - AC: Given wrong credentials, when the user logs in, then a 401 is returned.

## Profile and targets
- **FR-3 Capture profile.** The user provides age, sex, height, weight, activity level, and goal.
  - AC: Given all fields valid, when saved, then the profile persists and is retrievable.
  - AC: Given a missing or out-of-range field, when saved, then a validation error names the field and nothing persists.
- **FR-4 Compute targets.** The system computes daily calorie and macro targets from the profile using Mifflin-St Jeor (docs/nutrition-rules.md).
  - AC: Given a saved profile, when targets are requested, then calories, protein_g, carbs_g, fat_g are returned and match the documented formula for that input.
  - AC: Given the goal changes, when the profile is re-saved, then targets recompute accordingly (deficit for lose, surplus for gain).

## Pantry and constraints
- **FR-5 Catalogs.** The app shows fixed lists of ingredients and equipment; the user does not type ingredient names.
  - AC: Given the pantry screen, when opened, then ingredient and equipment lists load from the catalog endpoints.
- **FR-6 Tick/staple/cross.** The user ticks (have now), pins as a staple (always have), or crosses (exclude) ingredients and equipment.
  - AC: Given an item, when ticked, then its state is stored as "tick".
  - AC: Given an item, when pinned, then its state is stored as "staple".
  - AC: Given an item, when crossed, then its state is stored as "cross".
- **FR-7 Persistence rules (per docs/data-model.md).** Crosses and staples persist across sessions; ticks clear at the start of a new session; the user removes a cross or a staple manually.
  - AC: Given an item crossed in one session, when a new session starts, then it is still crossed.
  - AC: Given an item ticked in one session, when a new session starts, then it is no longer ticked.
  - AC: Given an item kept as a staple, when a new session starts, then it is still a staple.
  - AC: Given a crossed item, when the user removes the cross, then it becomes unset.
- **FR-20 Staples count as available.** A staple is as good as a tick to anything that asks what the user can cook with.
  - AC: Given a pantry of staples, when recommendations are generated, then the result is identical to the same pantry ticked, including match ratios and the gap filler.
  - AC: Given a staple, when the user later crosses the same item, then the exclusion wins and the item is not available.

## Recommender
- **FR-8 Feasibility filter (per docs/recommender-logic.md).** Only feasible dishes are recommended.
  - AC: Given a dish that needs a crossed or allergen ingredient, when recommendations are generated, then that dish is excluded.
  - AC: Given a dish that needs an appliance the user does not have, when recommendations are generated, then that dish is excluded.
  - AC: Given a dish incompatible with the user's dietary preference, when recommendations are generated, then it is excluded.
- **FR-9 Ranking.** Feasible dishes are ranked by ingredient-match ratio and goal fit.
  - AC: Given two feasible dishes, when ranked, then the one with a higher weighted score appears first, per the documented scoring.
- **FR-10 Gap-filler.** The system surfaces a single ingredient that, if bought, unlocks the most additional feasible dishes.
  - AC: Given near-miss dishes short by one or two ingredients, when recommendations are generated, then the top gap-filler suggestion names an ingredient and the count of dishes it unlocks.

## Nutrition estimation
- **FR-11 From ingredients.** The system estimates a dish's nutrition by aggregating its ingredients' composition (grounded in USDA/IFCT).
  - AC: Given a recipe with known ingredients and quantities, when its nutrition is requested, then per-serving calories and macros are returned and equal the aggregated, serving-scaled sum.
- **FR-12 From a photo (stub).** The user captures or uploads an image and receives a dish label and a per-serving nutrition estimate, clearly labelled an estimate.
  - AC: Given an image, when submitted to classify, then a dish label, a confidence, and a per-serving nutrition estimate are returned.
  - AC: Given the result is shown, when displayed, then it is labelled as an estimate (not an exact measurement).
  - AC: Given the classifier is a stub, when called, then it still returns a well-formed response so the app integrates end to end.
  - AC: Given any image, when classified, then the response carries the model's top three candidates with their confidences, each resolved to a real recipe, whether or not the top one was accepted.
  - AC: Given the top candidate clears the confidence threshold and is clearly ahead of the second, when the result is shown, then the dish is named. Otherwise the candidates are offered as a choice, alongside a search over every recipe.
  - AC: Given the user picks a candidate or searches out a dish, when the result redraws, then its nutrition is resolved from that recipe by the ordinary grounded path, with nothing model-derived in the numbers.

## Save and track
- **FR-13 My Meals.** The user saves their own recipe with steps.
  - AC: Given a title and steps, when saved as an own meal, then it persists in the "My Meals" collection with its steps.
- **FR-14 Saved Recommendations.** The user saves a recommended dish.
  - AC: Given a recommended dish, when saved, then it persists in the "Saved Recommendations" collection, which is separate from "My Meals".
- **FR-15 Meal logging.** The user logs a meal they ate.
  - AC: Given a dish or saved meal, when logged, then a log entry with a nutrition snapshot and timestamp is stored.

- **FR-19 Surprise me.** The user asks for one dish to be chosen for them.
  - AC: Given a feasible set, when the user asks to be surprised, then exactly one dish is returned at random from that set, with its full recipe.
  - AC: Given the pick, when it is made, then it honours the same pantry, crosses, equipment and dietary constraints the recommendation list honours.
  - AC: Given nothing is feasible, when the user asks to be surprised, then the same empty state the recommendation list uses is shown, not an error.

- **FR-21 Dish type.** Every recipe belongs to one course from a fixed set: main course, breakfast, salad, soup, snack or starter, bread and sides, dessert, beverage.
  - AC: Given any recipe, when it is read, then it carries exactly one dish type from that set, and none is untyped.
  - AC: Given recommendations, when they are returned, then each dish carries its type, so a client can group and filter without a further request.
  - AC: Given a dish-type filter, when recommendations are generated, then only dishes of those types are returned, in the same relative order they had unfiltered.
  - AC: Given a dish-type filter, when the gap filler is computed, then it is unchanged, because it describes the pantry and not the current view.

- **FR-22 Verifiable nutrition.** Any nutrition figure the app shows can be checked line by line inside the app.
  - AC: Given a recipe or a scan result, when the breakdown is opened, then every ingredient shows its quantity, the grams it converts to, its source row identifier, that row's per-100g values and its contribution.
  - AC: Given the breakdown, when the contributions are added, then they equal the stated total, and the total divided by the servings is the per-serving figure.
  - AC: Given an ingredient whose figures are borrowed from a stand-in food, when its line is read, then the substitution is stated on that line.

## Statistics
- **FR-16 Progress stats.** The system shows nutrition fulfilment over weekly and monthly windows.
  - AC: Given logged meals over a period, when stats are requested for that period, then aggregated intake versus targets is returned and charted.
  - AC: Given no logs in a period, when stats are requested, then an empty state is shown, not an error.

## Non-functional
- **NFR-1 Grounded nutrition.** All nutrition values derive from USDA/IFCT data, never generated by an LLM.
- **NFR-2 Offline-capable demo.** The recommender and nutrition-from-ingredients work with the local seeded database and no external network.
- **NFR-3 Android physical-device support.** The app runs on a physical Android phone reaching the backend over the LAN (docs/conventions.md).
- **NFR-5 Web support.** The same codebase runs in a desktop browser against the same backend. The browser reaches it on `localhost`, so no LAN IP or firewall exception applies. The backend permits the web dev origin via CORS, and every screen is usable at desktop width. Live camera capture may be unavailable in the browser; file upload is the supported photo path there (FR-12 already allows either).
- **NFR-4 No em dashes** in any UI copy, code comment, commit, or doc.
