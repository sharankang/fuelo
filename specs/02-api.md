---
type: spec
title: API Contract
description: REST endpoints, request/response shapes, and error behavior.
tags: [spec, api, rest, fastapi]
updated: 2026-09-16
links: [01-requirements.md, ../docs/architecture.md]
---

# 02 - API Contract

Base URL: `http://<host>:8000`. JSON everywhere except image upload (multipart). Auth via `Authorization: Bearer <token>` (JWT). All timestamps ISO-8601 UTC. Errors use `{ "detail": "message" }` with appropriate HTTP status (400 validation, 401 auth, 404 not found, 409 conflict).

## Shared schemas
```
Target        { calories:int, protein_g:int, carbs_g:int, fat_g:int }
NutritionValue{ calories:int, protein_g:number, carbs_g:number, fat_g:number }
RecipeSummary { id:int, key:string, name:string, dietary_category:string, dish_type:string,
                match_ratio:number, per_serving:NutritionValue }
RecipeDetail  { ...RecipeSummary, servings:int, steps:string,
                ingredients:[{id,name,quantity,unit}], equipment:[{id,name}],
                total:NutritionDetail,
                breakdown:[{id, name, quantity, unit, grams,
                            food_composition_ref, source, proxy_note,
                            per_100g:NutritionDetail,
                            contribution:NutritionDetail}] }
NutritionDetail{ calories:number, protein_g:number, carbs_g:number, fat_g:number }
                 Working precision, one decimal. NutritionValue rounds calories
                 to a whole number, which stops a column of lines adding up.
Recommendation{ dishes:[RecipeSummary], gap_filler:{ingredient_id:int, ingredient_name:string, unlocks:int}|null }
```

## Auth
- `POST /auth/signup` body `{email, password}` -> 201 `{token, user:{id,email}}`; 409 if email exists. [FR-1]
- `POST /auth/login` body `{email, password}` -> 200 `{token, user}`; 401 on bad creds. [FR-2]

## Profile and targets
- `GET /me/profile` -> 200 `{profile:{...}|null, targets:Target|null}`. [FR-3, FR-4]
- `PUT /me/profile` body `{age,sex,height_cm,weight_kg,activity_level,goal}` -> 200 `{profile, targets:Target}`; 400 on validation. Targets are recomputed and returned. [FR-3, FR-4]

## Catalogs
- `GET /catalog/ingredients` -> 200 `[{id,name,category}]`. [FR-5]
  - Each item carries `dietary_category` (vegan, veg, egg, non_veg): the strictest diet that can eat it. The pantry uses it to stop offering a vegetarian an ingredient they will never tick. Same vocabulary and same admits-stricter rule as recipe categories.
- `GET /catalog/equipment` -> 200 `[{id,name}]`. [FR-5]

## Pantry
- `GET /me/pantry` -> 200 `{ingredients:[{ingredient_id,state}], equipment:[{equipment_id,state}]}`. Reflects persistence rules (ticks already cleared if a new session started; staples and crosses still present). [FR-7]
- `PUT /me/pantry/ingredient/{id}` body `{state:"tick"|"staple"|"cross"|"unset"}` -> 200 updated entry. An unrecognised state is rejected, so the vocabulary stays controlled. [FR-6, FR-7]
- `PUT /me/pantry/equipment/{id}` body `{state:"tick"|"staple"|"cross"|"unset"}` -> 200 updated entry. The vocabulary is shared with ingredients, so equipment accepts "staple" too, though the app only offers the control on ingredients. [FR-6, FR-7]
- Session-start behavior: on first authenticated request of a new session (or an explicit `POST /me/session/start`), delete pantry rows with state="tick" and nothing else; "staple" and "cross" survive by construction rather than by a second rule. The response counts only the deleted ticks. Document which trigger is used. [FR-7]

## Recommendations
- `POST /recommendations` body optional `{limit?:int, dish_types?:[string]}`, limit default 20, maximum 500 (uses the caller's stored profile and pantry) -> 200 `Recommendation`. The maximum must stay above the size of the recipe catalogue, otherwise a caller asking for everything feasible gets a silently truncated list. Deterministic per docs/recommender-logic.md. `dish_types` narrows the ranked list to those courses, applied after ranking so the relative order is untouched; omitted or empty means all of them. An unrecognised course is rejected with "Choose a valid dish type." rather than silently matching nothing. The gap filler is computed from the whole feasible set and does not narrow with the filter. [FR-8, FR-9, FR-10, FR-21]
- `POST /recommendations/surprise` body optional `{dish_types?:[string]}` -> 200 `{dish: RecipeDetail|null}`. A course filter narrows the draw, so a surprise on a filtered screen stays within what the user is looking at. One dish drawn uniformly at random from the same feasible set `POST /recommendations` ranks. `dish` is null when nothing is feasible, which is a normal answer and not an error, so the client renders its empty state rather than a failure. POST rather than GET because the result changes on every call. [FR-19]
- `GET /recipes/{id}` -> 200 `RecipeDetail` including per-serving nutrition and the `breakdown` behind it, one line per ingredient, each naming the source row its composition came from. The contributions sum to `total`, and `total / servings` is `per_serving`. 404 if unknown. [FR-11, FR-22]

## Nutrition
- `POST /nutrition/estimate` body `{ingredients:[{ingredient_id,quantity,unit}], servings:int}` -> 200 `{per_serving:NutritionValue, total:NutritionValue}`. Aggregated from composition data. [FR-11]
- `GET /recipes` -> 200 `[{id, key, name, dietary_category, dish_type, per_serving}]`, sorted by name. Every dish in the database, for naming one by hand when `POST /classify` comes back unsure. Not pantry filtered: a dish already eaten has nothing to do with what the user can cook. [FR-12]
- `POST /classify` multipart `image` (file) -> 200 `{label:string, recipe_id:int|null, recipe_key:string|null, confidence:number, confident:bool, margin:number, candidates:[{label, recipe_id, recipe_key, confidence, per_serving}], per_serving:NutritionValue, estimate:true}`. [FR-12]
  - `candidates` is the model's top three, highest first, each already resolved to a recipe and priced, so the choice can be made without a request per option. The first entry always matches the top-level fields. A candidate whose recipe key is missing from the database is dropped rather than offered; if none resolve, 404.
  - `confident` is true only when `confidence >= 0.75` AND `margin >= 0.50`, where `margin` is the gap to the second candidate. Both are returned so the decision can be audited from the response rather than inferred. See docs/ml-model.md for why the second condition cannot bind at the current threshold and is kept anyway.
  - The ML service returns the same candidate list in both trained and stub modes, so the pick-a-dish path is exercised on a fresh clone.
  - `confident` is `confidence >= 0.75`. The threshold lives on the server because it is a property of the model, not of any one screen, and it was chosen from the validation set rather than by feel: above it the model is right 98.7% of the time, and it clears the 90th percentile of wrong predictions, which sits at 0.662. See `ml/threshold.py` and the comment on `LOW_CONFIDENCE_THRESHOLD`.
  - When `confident` is false the client must not present the label as an identification. The model knows twenty dishes, but softmax always sums to one, so a photo of anything else still returns a confident-looking number.
  - `recipe_id` is the recipe the prediction resolved to. The backend already looks the recipe up to compute `per_serving`, so returning its id costs nothing and saves the client from resolving `recipe_key` itself. Without it a client that wants to log the scanned dish has no lookup available, since there is no key-based recipe endpoint.

## Saved meals
- `GET /me/meals?kind=own|recommended` -> 200 `[{id,kind,title,recipe_id?,steps?,created_at}]`. [FR-13, FR-14]
- `POST /me/meals` body `{kind:"own", title, steps}` OR `{kind:"recommended", recipe_id}` -> 201 saved meal. The two kinds are stored and listed separately. [FR-13, FR-14]
- `DELETE /me/meals/{id}` -> 204.

## Logs and stats
- `POST /me/logs` body `{recipe_id?:int, saved_meal_id?:int, logged_at?:datetime}` -> 201 `{id, label, snapshot:NutritionValue, logged_at}`. Snapshot is computed at log time. [FR-15]
- `GET /me/logs?from&to` -> 200 `[{id, label, snapshot, logged_at}]`, newest first. [FR-15]
  - `label` is the dish name as it stood when logged. It was always stored, for the same reason the snapshot is: editing a recipe later must not rewrite what someone already ate. Returning it is what lets a client list a day's meals rather than only total them.
- `DELETE /me/logs/{id}` -> 204, or 404 if it is not there or belongs to someone else. Logging is one tap and easy to do twice or against the wrong dish, so it needs one tap back. The row is deleted rather than marked, since the snapshot exists only to feed the charts. [FR-15]
- `GET /me/stats?period=week|month|custom&from&to` -> 200 `{period, days:[{date, intake:NutritionValue}], targets:Target, adherence:{calories_pct,protein_pct,...}}`. Empty period returns empty `days`, not an error. [FR-16]

## Health
- `GET /` -> 200 `{status:"ok"}` (used to verify the phone reaches the backend).
