---
type: spec
title: Screen Specifications
description: Screen-by-screen UI spec for the Flutter app.
tags: [spec, ui, flutter, screens]
updated: 2026-09-16
links: [02-api.md, 01-requirements.md]
---

# 03 - Screen Specifications

Flutter, Riverpod state, fl_chart for charts, image_picker for images. Every screen defines empty, loading, and error states. No em dashes in copy.

## Navigation
Bottom navigation with five tabs: Home, Pantry, Recommend, Meals, Stats. Scan is reachable from Home and Recommend via a camera action. Profile/Settings from a top-right icon on Home. Auth screens precede the tab shell.

## S0 - Auth (Sign up / Log in)
- Fields: email, password; toggle between sign up and log in.
- Calls: `POST /auth/signup`, `POST /auth/login`. Stores token securely.
- States: inline validation errors; loading on submit; "email already in use" and "wrong credentials" messages.
- On success: go to onboarding if no profile, else Home. [FR-1, FR-2]

## S1 - Onboarding / Profile
- Fields: age, sex, height, weight, activity level (picker), goal (lose/maintain/gain/build muscle).
- Calls: `PUT /me/profile` then shows computed `Target`.
- States: field-level validation; shows the resulting daily targets on save.
- Reusable as the editable Profile screen later. [FR-3, FR-4]

## S2 - Home / Dashboard
- Shows today's targets versus logged intake (rings or bars for calories and macros), a "Recommend a meal" button, a "Surprise me" button, and a camera action for Scan.
- Below those, "Today's meals" lists the day's logged entries newest first, each showing the dish, the time it was logged and its per-serving nutrition, with a delete action behind a confirmation. Logging was otherwise write-only: a meal went in, the bars moved slightly, and there was no way to tell a double tap from a large lunch or to undo either.
- Removing an entry refreshes the totals above it in the same action. The bars and the list read the same rows, so they must never be refreshed independently.
- Calls: `GET /me/profile` (targets), `GET /me/stats?period=week` for the totals, `GET /me/logs?from&to` for today's entries, `DELETE /me/logs/{id}`.
- States: empty (nothing logged today) says so and explains where entries come from; loading and error states are per section, so a failed log list does not hide the targets. [FR-4, FR-16]

## S3 - Pantry
- Two sub-tabs: Ingredients and Equipment. Each row carries three controls, tick, pin and cross, giving four states: unset, tick, staple, cross.
- The pin is a visible control on the row, not a long press, because a hidden gesture is not discoverable and this is the state most users will want for half their spices. Pinning sets staple; un-pinning demotes to a plain tick rather than clearing, since the user has not said they stopped having the item.
- The pin is disabled while an item is crossed. Pinning from a cross would silently undo an exclusion that usually encodes an allergy.
- A staple is marked by a "Staple" badge beside the item name as well as a filled pin, so a long list can be scanned for staples without reading three icons per row.
- Crossed items visibly distinct and persistent; staples persistent; ticked items reset next session. The legend explains all three.
- Calls: `GET /catalog/ingredients`, `GET /catalog/equipment`, `GET /me/pantry`, `PUT /me/pantry/ingredient/{id}`, `PUT /me/pantry/equipment/{id}`.
- Copy: explain that a cross means "exclude (allergy or not available)" and persists; a tick means "have it now". [FR-5, FR-6, FR-7]
- A "Your selections" panel sits above the search box, listing what the user has currently chosen so they do not have to open every category to see it. Three groups, kept apart because they do not mean opposite things: "Always have", annotated "Stays until you remove it", then "You have now", annotated "Clears next session", then "Excluded", annotated "Stays until you remove it". Staples come first because they are the standing baseline that the session's ticks are added to. Each item is a chip with a remove control, alphabetical within its group, and the panel is collapsible and height-capped so a full pantry cannot push the catalog off screen. It disappears entirely when nothing is selected.
- The panel is a view of existing state. Removing from it writes exactly what tapping that item's control in the list writes, so tick and cross semantics and the session-reset rules are unchanged by it. It is derived from the pantry map on every build, so it follows a change made anywhere on the screen.
- An item ticked before a dietary preference change still appears under "You have", struck through. The catalog row loses its controls in that case, so the panel is the only place left to clear it.
- Equipment has no such panel. Its six rows are all visible without scrolling, so a summary would repeat what is already on screen rather than save a scroll.
- A search box above the ingredient list filters it as the user types, client side over the already loaded catalog. While a search is active the results are a flat list with each item's category beneath its name, because the categories are collapsed by default and would otherwise hide every match. Empty state names the query and says the ingredient list is fixed. Equipment has no search: the list is short enough to read at a glance.
- Ingredients outside the user's dietary preference are drawn struck through, labelled "Not in your diet" and have no tick or cross controls, with a banner above saying how many and where to change the setting. They are not written as crosses: the exclusion is derived from the profile, so changing the preference in Settings updates the list at once and leaves no stored state behind.

## S4 - Recommendations
- List of ranked dishes (name, dietary tag, match ratio, per-serving calories), grouped under dish-type headers with a count. A gap-filler banner at top when present ("Buy X to unlock N more dishes"), above the grouping and never inside it, because it describes the pantry rather than any one course.
- Ranking is preserved twice: dishes keep the recommender's order inside a group, and the groups come in the order their best dish appeared, so the screen still opens on the top recommendation rather than on whichever course sorts first.
- Filter chips below the banner narrow the list to one or more courses. "All" is the default and clears the rest. Only courses actually present in the feasible set get a chip, so no chip leads to an empty screen, and the row is hidden entirely when only one course is feasible.
- Filtering and grouping happen on the client, over the single ranked response, which is what `dish_type` on every summary is for. A chip tap costs no request.
- Surprise me passes the active courses to the server, so a draw taken from a filtered screen stays within what the user is looking at. When that course has nothing feasible it says so specifically, rather than implying the whole pantry is empty.
- Tapping a dish opens Recipe Detail: ingredients, steps, required equipment, per-serving nutrition, and a "Save to Saved Recommendations" action.
- Under the per-serving figures sits "Where these numbers come from", collapsed by default: one line per ingredient with its quantity, the grams it converts to when the unit was not grams, the USDA FoodData Central id its composition was read from, that row's per-100g calories, and what it contributes. Then the sum, then that sum divided by the servings, which is the headline figure. Borrowed figures state the substitution on their own line. A note says lines are rounded to one decimal and the total is computed before rounding, so adding by hand can land a fraction off. Steps render as a numbered list, one step per line, because that is the only form a recipe is read in while actually cooking.
- A "Surprise me" action in the app bar opens a screen that asks the server for one dish chosen at random from the feasible set and shows its full recipe, with a control to draw again. It renders the same recipe body the detail screen does, so the two cannot drift apart.
- Calls: `POST /recommendations`, `POST /recommendations/surprise`, `GET /recipes/{id}`, `POST /me/meals {kind:recommended}`.
- States: empty ("nothing feasible yet, tick some ingredients"); loading; error. Surprise me shares that same empty state rather than defining its own, because it is answering the same question. [FR-8, FR-9, FR-10, FR-11, FR-14, FR-19]

## S5 - Scan (photo nutrition)
- Two entry actions: Take photo (camera) and Choose from gallery (upload). Requests camera/photo permissions as needed.
- Shows the returned dish label, confidence, and per-serving nutrition, clearly marked "estimate". Option to log it.
- Below the figures, lists the matched recipe's ingredients under "Assumed ingredients", stating that Fuelo did not read them off the photo and that the per-serving numbers were calculated from them. Also names how many servings the recipe makes. This is what lets a user judge whether an estimate is close: two dishes with the same name and different ingredients give very different numbers.
- When `confident` is false the screen asks "Which of these is it?" and lists the model's three candidates, each with its confidence and its per-serving calories, plus "None of these, search all dishes" which opens the full recipe search (`GET /recipes`). No nutrition and no log action until a dish is named, so a wrong guess cannot become a wrong calorie count.
- The three candidates are offered rather than one, because the model's top-1 is 84.9% and its top-3 is 93.6%: the right answer is usually on screen even when the first guess is wrong. The search is the way out of the remaining case, which for a twenty-class model is usually a photo of something else entirely.
- When `confident` is true the dish is named as before, and a "Not this dish?" action reopens the same three candidates before falling back to the search. A confident answer is right about 98.7% of the time, which still leaves a user occasionally staring at a wrong dish, and they need somewhere to go.
- Picking any candidate is treated exactly as naming the dish by hand: the result switches to that dish, is labelled user-named, and its nutrition is resolved from that recipe by the ordinary grounded path.
- The same "Where these numbers come from" breakdown the recipe screen shows sits below the assumed ingredients. On a scan the dish itself was a prediction, so the figure derived from it is the one most worth being able to check.
- Copy states that the classifier recognises a fixed set of twenty dishes.
- Calls: `POST /classify` (multipart), `GET /recipes/{id}` for the ingredient list, `GET /recipes` for the picker, optionally `POST /me/logs`.
- States: permission-denied guidance; loading during classify; unsure result; a quiet inline state if the ingredient list fails to load, since the estimate above it is still usable. [FR-12, FR-15]

## S6 - Meals
- Two sections/tabs: My Meals (own recipes with steps; an "Add recipe" form with title and steps) and Saved Recommendations (read from saved list). Kept separate.
- Calls: `GET /me/meals?kind=own`, `GET /me/meals?kind=recommended`, `POST /me/meals {kind:own}`, `DELETE /me/meals/{id}`.
- States: empty states per section. [FR-13, FR-14]

## S7 - Stats
- Period switch: day, week, month. Charts of intake versus targets over the period, plus adherence summary.
- A nutrient selector above the chart chooses Calories, Protein, Carbs or Fat. The chart re-plots that nutrient with its own target line, its own units and a y-axis step suited to its scale, and the heading names it. The selection is independent of the period, so switching between day, week and month keeps the chosen nutrient. The adherence bars below already report all four and are unchanged.
- The day view carries its own date control: previous and next arrows, and the label itself opens a date picker. The label reads "Today" or "Yesterday" where that applies. Next is disabled on today, since tomorrow has not happened. The chosen day is remembered while week or month is selected, so switching back returns to where the user was rather than jumping to today.
- Day reuses the existing custom range with both ends on the same date. No new endpoint and no second set of totals, so day, week and month cannot disagree about what was eaten.
- Headings and the adherence footnote adapt: "Calories" not "Calories a day", "Against target" not "Average against target", and "This day against your daily targets" rather than the averaging caveat, which means nothing for a single day.
- Chart x-axis ticks are written dates in every period: "Today" or "Yesterday" where that applies, otherwise a short written date such as "9 Mar". Never a slash-separated pair. "4/10" reads as a score out of ten, or as a US-ordered date, and nothing on the axis says which. One helper names the day for Day, Week and Month and for the date control above the chart, so they cannot disagree.
- Ticks are spaced to leave about six labels and are counted back from the most recent bar, so today always carries one. Stepping forward from the first bar left today unlabelled whenever the bar count was not a multiple of the step, and today is the label a reader looks for.
- Written dates also carry the month, which the numeric form did not make obvious across a thirty day window spanning two months.
- A lone bar is centred and widened rather than laid out as if it were one of a series, which otherwise looks like a chart that failed to load the rest of its data.
- Calls: `GET /me/stats?period=week|month` and `GET /me/stats?period=custom&from=D&to=D`.
- States: an empty period shows a friendly empty state, not an error. A day with nothing logged says so and points at the arrows, rather than reusing the generic period copy. [FR-16]

## S8 - Settings
- Edit profile (reuses S1), manage crosses (view and remove persistent exclusions), sign out.
- Calls: profile and pantry endpoints. [FR-3, FR-7]

## Cross-cutting
- API base URL from one config constant, selected by platform (docs/conventions.md): `localhost` on web, the emulator or LAN address on mobile.
- Screens are laid out for a phone and centred inside a max-width container on wider viewports, so a desktop browser does not stretch a single column across the whole window. The mobile layout is unchanged.
- S5 Scan: on web the camera may be unavailable, so **Choose photo** is the primary action and **Take photo** is hidden when the platform cannot offer it. The image is uploaded as bytes, since a browser gives no file path. Loading and error patterns consistent across screens. Show the "estimate" label wherever photo-derived nutrition appears.
