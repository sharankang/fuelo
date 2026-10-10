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

## A13 - A weak prediction is shown as unsure, not as the dish
- Given a photo of something outside the classifier's twenty classes (for example a green salad), when it is scanned, then the screen says it is not sure, offers the model's candidates as a choice rather than naming one, offers no nutrition and no log action, and provides a search over every recipe for when none of them fit.
- Given the user then picks a dish from the list, when the result redraws, then it shows that dish, its grounded per-serving nutrition and a log action, and says the user named it.
- Verified in Chrome against the trained model: the salad scores 0.68 and is reported unsure; dal makhani scores 0.97 and is reported as the dish. The threshold is 0.75, chosen from validation data (specs/02-api.md).

## A14 - The scan result says what the estimate assumed
- Given a scan resolves to a dish, when the result is shown, then it lists that recipe's ingredients, labelled as the assumed ingredients of the predicted dish rather than as items detected in the photo.

## A15 - Dietary preference applies to ingredients as well as dishes
- Given the user's preference is vegetarian, when they open the Pantry, then chicken, fish, lamb, prawns, egg and mayonnaise are shown struck through as "Not in your diet" with no tick or cross controls, and a banner says how many are excluded and why.
- Given the user changes the preference in Settings, when they return to the Pantry, then the list updates immediately without a reload, and nothing is left stored against the excluded items.
- Given a fully stocked pantry and a vegetarian preference, when recommendations are generated, then every dish returned is categorised vegan or veg. Vegan is stricter still and admits only vegan dishes.

## A16 - Logged meals are visible and removable
- Given the user logs a meal from a recipe or a scan, when they return to Home, then that meal appears under "Today's meals" with its name, the time and its per-serving nutrition.
- Given a mislogged meal, when the user removes it and confirms, then it disappears from the list and today's totals drop by exactly its contribution.
- Given a log id belonging to another user, when deletion is attempted, then it returns 404 and the owner's entry is untouched.

## A17 - Stats has a daily view
- Given the Stats screen, when the user selects Day, then it shows the selected day's intake against the same daily targets, in the same chart and adherence style as week and month.
- Given the day view, when the user moves back a day, then the chart and the adherence figures change to that day, and the forward control is disabled once the selection reaches today.
- Given a day with nothing logged, when it is selected, then a friendly empty state says so rather than an error.

## A18 - Surprise me picks one feasible dish
- Given a stocked pantry, when the user asks to be surprised, then exactly one dish is shown with its full recipe: ingredients, steps, equipment and per-serving nutrition.
- Given repeated asks, when the pick is made, then it varies across the feasible set rather than returning the same dish every time.
- Given a crossed ingredient or a dietary preference, when the user asks to be surprised, then the pick never contains that ingredient and never breaks the preference, exactly as the recommendation list behaves.
- Given no feasible dishes, when the user asks to be surprised, then the same "Nothing feasible yet" empty state the recommendation list uses is shown, and the request is not an error.

## A19 - The ingredient catalog is broad and every row is grounded
- Given the catalog, when it is listed, then it holds at least 214 ingredients (double the original 107) with unique names.
- Given any ingredient, when its composition is read, then it carries a USDA source reference and a per-100g row, and no value was authored by hand.
- Given an ingredient with no USDA row of its own, when it is seeded, then the stand-in food and the reason are recorded on the ingredient row, not only in the CSV.
- Given the seed is run twice, when the catalog is listed again, then the ingredient and recipe counts and every source reference are unchanged.

## A20 - Recipes are broader and properly written
- Given the recipe catalogue, when it is listed, then it holds at least 110 dishes with unique keys, and every appliance has at least five dishes needing only it.
- Given any recipe, when its detail is read, then its instructions are a consecutively numbered sequence of at least four steps, not a paragraph.
- Given the twenty classifier labels, when each is looked up, then every one resolves to a recipe that exists.
- Given any recipe, when its declared dietary category is compared to its ingredients, then no recipe claims to be more permissive than its least permissive ingredient allows.
- Given any recipe, when its ingredients are re-aggregated through the nutrition endpoint, then the result matches the per-serving figures the recipe reports. Nutrition comes from the ingredients, never from the prose.

## A21 - Chart axes name dates, never slash-separated pairs
- Given the Day view on the current day, when the chart is drawn, then the bar is labelled "Today", not a date and never a slash-separated pair.
- Given the Day view on the previous day, when the chart is drawn, then the bar is labelled "Yesterday".
- Given any older day, when the chart is drawn, then the bar carries a short written date such as "9 Mar", and the date control above it names the same day in full.
- Given the Day view, when the chart is drawn, then the single bar is centred and wide enough to read as a deliberate single value.

## A22 - The progress chart can plot any of the four nutrients
- Given the Progress screen, when the user selects Protein, Carbs or Fat, then the chart re-plots that nutrient and the heading names it.
- Given a selected nutrient, when the chart is drawn, then the dashed target line is that nutrient's target and the tooltip carries its unit, kcal for calories and grams for the macros.
- Given a macro is selected, when the chart is drawn, then the y axis is scaled to that macro rather than to calories, so the bars fill the plot instead of being crushed at the bottom.
- Given a nutrient is selected, when the user switches between Day, Week and Month, then the nutrient stays selected.
- Given any selection, when the adherence section is read, then it still reports all four nutrients unchanged.

## A23 - Week and Month axes are unambiguous dates
- Given the Week view, when the chart is drawn, then every x-axis tick is a written date such as "6 Oct" or the word "Today", and none contains a slash.
- Given the Month view, when the chart is drawn, then the ticks carry the month as well as the day, so a window spanning two months reads correctly.
- Given any period, when the chart is drawn, then the most recent bar always carries a label.
- Given any period, when the chart is drawn, then the number of labels stays readable rather than one per bar.

## A24 - The pantry shows what is currently selected
- Given a pantry with staples, ticks and crosses, when the Ingredients tab is opened, then a panel above the catalog lists all three, in separate groups labelled with what each means, without the user opening any category.
- Given the panel, when an item is removed from it, then that item returns to unset, the panel updates at once, and the catalog row below reflects the same state. The write is the same one the catalog row performs.
- Given a new session starts, when the pantry is read, then the ticked group is empty and the staple and excluded groups are unchanged. The panel displays that rule; it does not alter it.
- Given nothing is selected, when the Ingredients tab is opened, then no panel is shown.
- Given an item ticked before the dietary preference changed, when the panel is read, then it still appears under the ticked group and can be cleared there.

## A25 - A staple persists where a tick does not
- Given an ingredient ticked, one kept as a staple and one crossed, when a new session starts, then the tick is gone and both the staple and the cross remain. A3 and A4 are unchanged for tick and cross.
- Given the same three, when the user logs out and logs back in, then the staple still survives, because a login is a new session.
- Given a pantry of staples, when recommendations are generated, then the dishes, their match ratios and the gap filler are identical to the same pantry ticked. Surprise me draws from the same set.
- Given a staple, when the user crosses it, then the exclusion wins and no dish using it is recommended.
- Given a staple, when the user un-pins it, then it becomes a plain tick and clears at the next session. When the user clears it outright, it becomes unset.
- Given an unrecognised state value, when it is sent to the pantry endpoint, then it is rejected rather than stored.

## A26 - Recommendations are grouped and filterable by dish type
- Given any recipe, when it is read, then it carries exactly one dish type from the fixed set, and none of the catalogue is untyped.
- Given recommendations, when they are returned, then every dish carries its type, so the client groups and filters without a further request per dish.
- Given a dish-type filter, when recommendations are generated, then only dishes of those types are returned, and in the same relative order they held in the unfiltered list.
- Given several dish types, when they are filtered on together, then the result is their union, still in ranked order.
- Given no filter, or an empty one, when recommendations are generated, then the result is identical to the call without the field. "All" is the default.
- Given a dish-type filter, when the gap filler is read, then it is unchanged from the unfiltered call, because it describes the pantry rather than the current view.
- Given a crossed ingredient, when a dish-type filter is also applied, then feasibility still wins and no dish using that ingredient is returned.
- Given an unrecognised dish type, when it is sent, then the request is rejected with a readable sentence naming the field, not a list index.
- Given a dish type is active, when the user asks to be surprised, then the pick is of that type and still drawn from the feasible set. With no type active it draws from every course.
- Given a dish type with nothing feasible, when the user asks to be surprised, then the answer is a 200 with a null dish, the same contract as the unfiltered empty case, and the screen says it is the course that is empty rather than the pantry.
- Given the Recommend screen, when results are shown, then they appear under dish-type headers, with the recommender's order kept inside each group and the group holding the top-ranked dish first.
- Given the Recommend screen, when a dish-type chip is selected, then only dishes of that course remain, the gap-filler banner is unchanged and still at the top, and no further request is made.
- Given the Recommend screen, when "All" is selected, then every course is shown again. It is the state the screen opens in.

## A27 - The calorie figure can be checked line by line
- Given any recipe or scan result, when the nutrition breakdown is opened, then every ingredient has a line showing its quantity, the grams it converts to, the source row its composition came from, that row's per-100g values and its contribution.
- Given the breakdown, when the contributions are summed, then they equal the stated total for every one of the 111 recipes, within one rounding step per line.
- Given any line, when its per-100g figures are multiplied by its grams, then the result is the contribution shown. Every line is one multiplication and it is the multiplication on screen.
- Given the total, when it is divided by the number of servings, then the result is the per-serving figure the screen leads with.
- Given an ingredient whose figures come from a documented stand-in food, when its line is read, then the substitution is stated there rather than only in the project docs.
- Given a quantity in millilitres or pieces, when its line is read, then the grams it converted to are shown, because that conversion is where a plausible figure can quietly go wrong.

## A28 - A scan offers choices, never a single guess or a dead end
- Given any scan, when the result returns, then it carries the model's top three candidates, highest first, each resolved to a real recipe and priced, whether or not the top one was accepted.
- Given the top candidate clears 0.75 and leads the second by at least 0.50, when the result is shown, then the dish is named. Otherwise the candidates are presented as a choice.
- Given the response, when it is read, then it states both the confidence and the margin that produced the accept decision, so the decision can be checked rather than inferred.
- Given a candidate whose recipe key is missing from the database, when the result is built, then it is dropped rather than offered, because an option that cannot be priced is a dead end.
- Given the user picks a candidate, when the result redraws, then it shows that dish with its grounded per-serving nutrition and its breakdown, exactly as naming the dish by hand does.
- Given none of the candidates fit, when the user searches, then every recipe in the catalogue is available to pick from.
- Given a confident result, when the user taps "Not this dish?", then the same candidates are offered before the full search.

