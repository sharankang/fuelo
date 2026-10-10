---
type: spec
title: Build Plan
description: Ordered, spec-referenced implementation tasks with definitions of done.
tags: [spec, build, tasks, milestones]
updated: 2026-09-16
links: [00-overview.md, 01-requirements.md, 02-api.md, 03-screens.md, 04-acceptance.md, ../SETUP.md]
---

# 05 - Build Plan

Build in this order. Each task lists the specs it satisfies and its definition of done (DoD). Commit locally after each task. Keep the app runnable on the phone after each milestone. Do not use em dashes.

## M0 - Toolchain and scaffold
- T0.1 Install Android-only toolchain and scaffold repo per SETUP.md. DoD: `flutter doctor` green for Android and Flutter; empty app runs on the phone.
- T0.2 Backend skeleton with `GET /` health route; app hits it over the LAN. DoD: A phone shows "ok" from the backend. Satisfies API health, NFR-3.

## M1 - Data and schema
- T1.1 Define SQLAlchemy models and Alembic migrations for all entities in docs/data-model.md. DoD: migrations apply to a fresh `fuelo` db.
- T1.2 Load nutrition composition (USDA/IFCT) into the ingredients/nutrition tables. DoD: composition lookups return values. Satisfies NFR-1.
- T1.3 Seed 40-60 recipes tagged with ingredients, dietary category, and equipment (equipment tags derived per docs/equipment-tagging.md). DoD: recipes queryable with their tags. Satisfies FR-5, FR-8.
- T1.4 Catalog endpoints. DoD: `GET /catalog/ingredients` and `/catalog/equipment` return the lists. Satisfies FR-5.

## M2 - Core backend
- T2.1 Auth (signup/login, JWT). DoD: FR-1, FR-2 acceptance pass.
- T2.2 Profile + target computation. DoD: FR-3, FR-4 pass; targets match docs/nutrition-rules.md.
- T2.3 Pantry endpoints with tick/cross and the session-reset rule. DoD: FR-6, FR-7 pass (A3, A4).
- T2.4 Nutrition-from-ingredients. DoD: FR-11 pass (A7).
- T2.5 Recommender (filter, rank, gap-filler). DoD: FR-8, FR-9, FR-10 pass (A2, A5, A6).
- T2.6 Saved meals, logs, stats endpoints. DoD: FR-13..FR-16 pass (A9, A10, A11).
- T2.7 Classify stub endpoint with the final response shape. DoD: FR-12 pass (A8) with a stubbed label.

## M3 - ML stub and scaffold
- T3.1 Implement the classify stub in `ml/` (or inside backend) returning a plausible label, confidence, and per-serving nutrition via recipe_key. DoD: `POST /classify` returns a well-formed response. DONE.
- T3.2 Leave a training scaffold and a TODO for the real MobileNet transfer-learning model (labels map to recipe keys). DoD: documented, not trained. DONE, and superseded: the real model is trained. MobileNetV2 transfer learning on rajistics/indian_food_images, 20 classes, 84.91% top-1 and 93.62% top-3 on the held-out split. The stub remains as the automatic fallback when no weights are present. See docs/ml-model.md.

## M4 - Flutter app
- T4.1 App shell, navigation, API client with the base-URL config, auth flow. DoD: S0 works; token stored.
- T4.2 Onboarding/Profile and Home. DoD: S1, S2; A1.
- T4.3 Pantry screen with tick/cross and persistence UI. DoD: S3; A3, A4.
- T4.4 Recommendations list and detail, save-recommendation. DoD: S4; A2, A5, A6, A7, A10.
- T4.5 Scan screen (capture and upload) with estimate labelling and log. DoD: S5; A8.
- T4.6 Meals (My Meals with steps + Saved Recommendations). DoD: S6; A9, A10.
- T4.7 Stats with charts. DoD: S7; A11.
- T4.8 Settings (edit profile, manage crosses, sign out). DoD: S8.

## M6 - Polish and local deployment
- M6.1 Polish. DONE. Friendly user-facing copy replaces raw pydantic and validation text across the stack, including the reserved-TLD email case, behind one error-display pattern in the app (ErrorBanner plus shared snack helpers). Empty, loading and error states swept on all eight screens, see the commit for the list of defects fixed.
- M6.2 Local Docker. DONE. `docker compose up --build` starts Postgres, migrates, seeds idempotently, and serves the backend on host port 8010 and the classifier on 8001. The trained model is bind-mounted and falls back to the stub when absent. See docs/deployment.md.

## M7 - Web target
- T7.1 Record web as a supported target in CLAUDE.md and the specs. DoD: Android-first no longer reads as Android-only.
- T7.2 Enable the web platform and select the API base URL by platform. DoD: web uses localhost, mobile keeps the emulator and LAN constants.
- T7.3 CORS on the backend, configurable. DoD: the browser can call the API; origins come from settings.
- T7.4 Cross-platform image upload. DoD: classify works from bytes on both web and mobile (XFile.readAsBytes).
- T7.5 Responsiveness pass. DoD: every screen usable at desktop browser width, mobile layout unchanged.
- T7.6 Verify A1 to A12 in Chrome. DoD: all pass, with A8 upload-verified where the camera is unavailable.

## M5 - Integrate and verify
- T5.1 Run every scenario in 04-acceptance.md on the phone. DoD: all pass or gaps are logged as issues.
- T5.2 Handle camera/gallery permissions and error states. DoD: A8 permission paths work.

## Deferred (post-MVP, do not start without owner say-so)
- iOS/Xcode build. Docker/AWS deploy. Conversational assistant.
- (Training the real classifier was moved out of Deferred and completed, see T3.2.)

## F - Fixes from user testing (web)

Found by the owner testing the web app, not by the build plan. Each one is a
separate commit.

- [x] **F1 Session-scoped pantry ticks.** `POST /me/session/start` fired on every
      browser reload, so refreshing the page emptied the pantry. It now fires
      once per run of the app, and always on a new login. A4 restated.
- [x] **F2 Ingredient search.** Filter box over the loaded ingredient catalog.
      Matching results show flat with their category, since keeping the
      collapsed categories would hide every match. No filter on equipment: that
      list is eight items and fits on one screen.
- [x] **F3 Honest low-confidence handling.** An explicit unsure state rather than
      presenting a weak prediction as an identification. Threshold raised from
      0.60 to 0.75, chosen from the validation set in `ml/threshold.py`, and
      moved to the backend so the policy has one home. Adds `GET /recipes` and a
      dish picker so the user can name the dish. A13.
- [x] **F4 Assumed ingredients on the scan result.** Fetched via the existing
      `GET /recipes/{id}`, labelled as the recipe's ingredients rather than as
      anything detected in the photo. A14.
- [x] **F5 Dietary preference applied to ingredients and dishes.** Adds
      `ingredients.dietary_category` with a migration and backfill. The dish
      half already worked and now has tests. A15.
- [x] **F6 Surface logged meals.** "Today's meals" on Home, with removal.
      `LogOut` now returns the `label` it already stored, and `DELETE /me/logs/{id}`
      is new. A16.
- [x] **F7 Daily period in Stats.** A Day segment with its own date control,
      built on the existing custom single-day range so no new endpoint or
      second set of totals exists. A17.

## G - Second round of fixes from user testing (web)

Same origin as the F section: the owner testing the web app. Each one is a
separate commit.

- [x] **G1 Surprise me.** `POST /recommendations/surprise` returns one dish drawn
      uniformly from the feasible set, with its full recipe, or null when the set
      is empty. The recommender's filter and rank are extracted into `feasible()`
      so the list and the pick read one definition. Buttons on Recommend and
      Home. A18.
- [x] **G2 Ingredient catalog expanded, 107 -> 242.** 135 new rows, every one
      resolved against the local USDA SR Legacy index by `resolve_usda.py`, none
      authored. 10 documented proxies, up from 7. Two candidates dropped rather
      than proxied (fresh methi, dry pinto) because no close stand-in exists.
      `ingredients.proxy_note` added by migration so a borrowed figure is
      traceable from the database. A19.
- [x] **G3 Recipes expanded and rewritten, 80 -> 111.** All 80 existing recipes
      rewritten from one-paragraph summaries into numbered multi-step
      instructions, with equipment tags verified unchanged for every one. 31 new
      dishes drawing on the expanded ingredient catalogue. Five recipes whose
      declared diet was more permissive than their ingredients allow corrected.
      A20.
- [x] **G4 Day chart label.** The lone bar was labelled "10/10", which reads as a
      fraction. It now names the day, sharing one date helper with the date
      control above it, and a single bar is centred and widened. A21.
- [x] **G5 Nutrient selector on the progress chart.** Calories, Protein, Carbs
      and Fat, each with its own target line, units and axis scale, across all
      three periods. The fixed 500 axis step is replaced by one chosen to suit
      the nutrient. A22.
- [x] **G6 Expanded data verified end to end.** Backend image rebuilt and
      reseeded (242 ingredients, 111 recipes). Recommender 77 -> 108 feasible for
      the demo pantry, gap-filler and crosses still correct, Surprise me drawing
      12 distinct dishes from 108 with the peanut allergy respected. Demo seed
      fixed: it asked for 100 recommendations and walked recipe ids to 120, both
      of which were below the new catalogue. Preflight prints DEMO READY.
      Verified in Chrome: Surprise me (dish and empty states), the Day label and
      the nutrient selector.

## H - Third round of fixes from user testing (web)

- [x] **H1 Week and Month axis dates.** The numeric day/month ticks read as
      scores out of ten. All three periods now use the same written-date helper,
      and ticks are counted back from the most recent bar so today is always
      labelled. A23, A21 retitled.
- [x] **H2 Pantry selection summary.** A collapsible "Your selections" panel
      above the ingredient catalog, listing ticked and crossed items in separate
      labelled groups, each removable in place, derived from pantry state on
      every build. No new state and no change to tick/cross or session rules.
      Equipment deliberately excluded: six rows, all visible already. A24.
- [x] **H3 Pantry staples.** A third stored state, `staple`, for things that do
      not get used up. Available exactly like a tick, untouched by the session
      reset, removed only by the user. Postgres enum extended by migration with
      a tested downgrade; no existing row reclassified. Pin control and badge on
      the row, own group in the selection panel. A25, FR-6, FR-7 and FR-20
      updated.
- [x] **H4 Dish type on recipes.** A `dish_type` column from a fixed eight-value
      vocabulary, authored per recipe for all 111 and verified against each
      recipe's ingredients and method rather than its name. NOT NULL with no
      default; the seed raises on an untyped recipe. Exposed on every recipe
      summary, with an optional course filter on the recommendation list and on
      Surprise me. Ranking, feasibility and the gap filler are untouched. A26.- [x] **H5 Grouped and filterable Recommend screen.** Dish-type headers over the
      ranked list, with the gap-filler banner above the grouping, and filter
      chips defaulting to "All". Grouping and filtering are client side over the
      one ranked response; Surprise me passes the active courses to the server,
      which is the only place the draw can happen. A26 extended.
- [x] **I1 Verifiable nutrition breakdown.** `GET /recipes/{id}` returns the
      arithmetic behind its total, line by line, with the USDA id, the per-100g
      row and the grams each quantity converted to. Shown collapsed on recipe
      detail and on the scan result. Tested to reconcile across all 111
      recipes. A27, FR-22.
- [x] **I2 Scan offers candidates.** The ML service returns its top three in
      both trained and stub modes. The backend resolves each to a recipe, prices
      it, and accepts the top one only when it clears 0.75 and leads the second
      by 0.50. The screen offers the three as a choice with a search behind
      them, and a confident result can be reopened. Model untouched: same
      weights, same twenty classes, same preprocessing. A28, A13 restated.

