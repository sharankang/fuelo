---
type: spec
title: Acceptance Scenarios
description: End-to-end scenarios that double as the test plan and demo script.
tags: [spec, acceptance, e2e, test]
updated: 2026-09-16
links: [01-requirements.md, 02-api.md, 03-screens.md]
---

# 04 - Acceptance Scenarios

End-to-end flows in Given/When/Then. All must pass on a physical Android phone against the local backend and
seeded database, and all must pass in Chrome against the same backend. These also serve as the viva demo script.

Where the two differ: A8's capture path needs a camera, which a desktop browser may not expose. On web A8 is
verified by file upload, which FR-12 already lists as an equivalent entry point.

## A1 - New user to targets
- Given a fresh install, when the user signs up and completes the profile with valid data, then daily calorie and macro targets are shown on Home and match the documented formula.

## A2 - Pantry to recommendations
- Given a user with ticked ingredients and available equipment, when they open Recommend, then only feasible dishes appear, ranked, each showing a match ratio and per-serving calories.

## A3 - Allergy exclusion persists
- Given the user crosses an ingredient (for example peanuts), when recommendations are generated, then no dish containing peanuts appears; and when the app is reopened in a new session, then peanuts remain crossed.

## A4 - Ticks clear on a new login, not on navigation
- Given the user ticked several ingredients, when they log in again, then those ticks are cleared while crosses remain.
- Given the user ticked several ingredients, when they switch tabs, refresh a screen or reload the page in the same browser tab, then every tick is still there.
- See docs/data-model.md for what counts as a new session and why a browser reload does not.

## A5 - Gap-filler
- Given the pantry is one ingredient short of several dishes, when recommendations are generated, then a gap-filler banner names one ingredient to buy and how many dishes it unlocks.

## A6 - Equipment constraint
- Given the user crosses "oven", when recommendations are generated, then no dish that requires an oven appears.

## A7 - Nutrition from a recipe
- Given a recommended dish, when its detail is opened, then per-serving calories and macros are shown and equal the aggregated, serving-scaled sum of its ingredients.

## A8 - Photo estimate (stub)
- Given the user takes or uploads a food photo, when it is submitted, then a dish label and a per-serving nutrition estimate are shown, clearly labelled an estimate, and the user can log it.

## A9 - Save own recipe with steps
- Given the user adds an own recipe with a title and steps, when saved, then it appears under My Meals with its steps, and it does not appear under Saved Recommendations.

## A10 - Save a recommendation separately
- Given a recommended dish, when the user saves it, then it appears under Saved Recommendations and not under My Meals.

## A11 - Log and see stats
- Given the user logs meals across several days, when they open Stats for the week, then intake versus targets is charted and the adherence summary reflects the logs; and for a period with no logs, an empty state is shown rather than an error.

## A12 - Grounded, offline
- Given no external network, when the user gets recommendations and views recipe nutrition, then both work from the local seeded database (only the photo classifier stub and any external data refresh may require the backend process, not the internet).
