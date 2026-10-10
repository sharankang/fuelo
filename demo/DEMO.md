# Fuelo live demo, web

Everything below runs on this laptop. No internet is needed: Postgres, the API
and the classifier are local containers, and the web app is served from your
machine with CanvasKit and fonts bundled in. Verified by inspecting every network
request the page makes, nothing leaves the machine. Venue wifi is irrelevant.

---

## Before you present

Four commands, in this order. The order matters, see the note after step 3.

```bash
cd ~/projects/fuelo

# 1. Backend, database and classifier
docker compose up -d

# 2. Confirm the classifier loaded the TRAINED model, not the stub
curl localhost:8001/        # expect {"status":"ok","model":"trained"}

# 3. The web app, served with everything bundled locally
./demo/serve.sh             # then open http://localhost:8080 in Chrome
```

**Use `demo/serve.sh`, not `flutter run -d chrome`.** The dev server fetches
CanvasKit and the Roboto font from gstatic.com, so on a laptop with no internet
it renders a blank page. The serve script builds with `--no-web-resources-cdn`,
which bundles both locally. Verified: the built app makes zero requests off this
machine. It also loads faster, 8 milliseconds to first byte against 360.

Log in when the app opens:

| | |
| --- | --- |
| **Email** | `demo@fuelo.app` |
| **Password** | `FueloDemo2026` |

```bash
# 4. NOW seed the demo state, after the login
cd ~/projects/fuelo && python3 demo/seed_demo.py
```

**Why step 4 comes after the login.** Logging in starts a new session, and a new
session clears every ticked ingredient by design: a tick means "I have this right
now" and is not meant to outlive a session. Crosses survive, because they encode
an allergy. Seed before the login and the ticks are wiped, leaving Recommend
empty. That is correct product behaviour and it is also a good answer if anyone
asks why the pantry resets.

Confirm you are ready:

```bash
python3 demo/seed_demo.py --check     # expect: DEMO READY
```

**Reloading the page is safe.** A reload is the same run of the app, so the
ticks stay. Only logging in again, or opening the app in a second tab, starts a
new session and clears them, which is the designed behaviour. If that happens,
run `python3 demo/seed_demo.py` once more and carry on.

---

## The happy path

Ten steps, about four minutes. Stay in the five bottom tabs.

### 1. Home
Opens on **Today**. Targets read **2682 kcal, 120 g protein, 369 g carbs, 80 g fat**.

> "Fuelo starts from who you are. Thirty, 180 centimetres, 75 kilos, moderately
> active, maintaining weight. Those targets are Mifflin-St Jeor, plain
> arithmetic, no model involved."

### 2. Pantry, the tick and cross rule
Tap **Pantry**. Read the legend at the top.

> "A tick means I have it right now, and it clears next session because the
> ingredient gets used up. A cross means exclude, and it persists, because it
> usually means an allergy."

### 3. Pantry, the allergy
Expand **Nuts and seeds**, then press **Page Down** once.
**Peanuts** and **Peanut butter** are struck through with a red cross.

> "This user is allergic to peanuts, so both peanut entries are crossed. Watch
> what that does to the recommendations."

### 4. Recommend, the ranked list
Tap **Recommend**. A green banner sits on top, then a ranked list.

> "A hundred and eight dishes this user can actually cook, ranked, out of a
> catalogue of a hundred and eleven. Each shows how much of the recipe they
> already have and the calories per serving. No peanut dish anywhere in the
> list, and nothing needing an appliance they do not own. This is a database
> query and some arithmetic, not a model."

### 4b. Surprise me
Tap the dice icon in the app bar.

> "And when the ranked list is not the question, this is. One dish picked at
> random from the same feasible set, with the full recipe. Same pantry, same
> crosses, same allergy. It can only ever offer something they can actually
> cook."

Tap the refresh icon on the green panel to draw another.

### 5. The gap filler
Point at the banner: **Buy Egg, that unlocks 4 more dishes you could cook.**

> "And one actionable suggestion. Buy one ingredient, unlock four more dishes.
> That number is literally true: it counts only recipes that are short exactly
> that one item."

### 6. Recipe detail
Tap **Red lentil dal** (100 percent, 238 kcal).

> "Per serving: 238 calories, 13 grams of protein. Every one of those numbers is
> aggregated from USDA composition data for the actual ingredient quantities.
> Nothing here was generated."

Tap **Save to Saved Recommendations**, then **Log this meal**, then **Back**.

### 7. Scan, the one machine-learning piece
Tap the **camera icon**, top right of Recommend. Then **Choose a photo** and pick:

```
demo/images/01-fried-rice.jpg
```

> "This is the only machine learning in the whole system. MobileNetV2, transfer
> learned on about five thousand images, 85 percent top-1 on a held-out split."

Result: **Vegetable fried rice, Confidence 98%**, with the blue estimate banner.

> "Note what it does and does not claim. The model names the dish. The numbers
> still come from the same USDA aggregation as every other screen, for a standard
> serving. It never guesses a calorie count, and it says so."

Tap **Log this estimate**, then **Back**.

### 8. Meals, two separate collections
Tap **Meals**, then the **Saved** tab. Red lentil dal is there.

> "Dishes Fuelo suggested live here. Recipes you wrote yourself live under My
> Meals. They are deliberately kept apart."

### 9. Stats
Tap **Stats**.

> "Five days of history against the target line. Consistently under."

Tap **Protein** in the row of chips under the heading.

> "And the chart is not stuck on calories. Protein has its own target line and
> its own scale, so you can see which macro is actually falling short rather
> than inferring it from a calorie bar."

Tap **Day**.

> "One day at a time, with arrows to move between them. The bar is labelled
> with the day, not a date that reads like a fraction."

### 10. Home, the loop closes
Tap **Home**. Today's bars now show the two meals logged during the demo.

> "And the two meals I just logged are already counted against today."

---

## If something goes wrong

| Symptom | Fix |
| --- | --- |
| Recommend says "Nothing feasible yet" | Something started a new session, usually a second login or a new tab. Run `python3 demo/seed_demo.py`. |
| Scan says confidence 35 percent | The classifier is serving the stub. Check `curl localhost:8001/`. Weights live in `ml/model/`. |
| Scan says "Not confident" on a demo image | Should not happen, all three sit at 0.97 or above. Check the classifier is the trained one, as above. |
| App cannot reach the server | `docker compose ps`, all three should be healthy. The app talks to `localhost:8010`. |
| Blank white page | You are probably on `flutter run` with no internet. Use `./demo/serve.sh`. |
| Port 8080 already in use | `./demo/serve.sh` will tell you what holds it. Stop that, then rerun. |
| Anything else | Play `demo/fuelo-web-walkthrough.mp4`. |

**Backup video:** `demo/fuelo-web-walkthrough.mp4`, 35 seconds, the full flow
screen by screen. It is a captured sequence of the real screens from a real run,
not a mockup.

---

## Reset between runs

```bash
./demo/reset.sh        # clears logs and saved meals, re-applies everything
```

That is the whole reset. There is no need to reload the page first: the script
talks to the backend directly, and a reload would not clear anything anyway.
Switch tabs and back to pull the fresh state into the screens.

If you changed app code, rebuild before serving:

```bash
./demo/serve.sh --rebuild
```

For a completely clean database, including the demo account:

```bash
docker compose down -v && docker compose up -d
python3 demo/seed_demo.py     # recreates the account
```

---

## The demo images

| File | Predicts as | Confidence |
| --- | --- | --- |
| `01-fried-rice.jpg` | Vegetable fried rice | 99 percent |
| `02-dal-makhani.jpg` | Dal makhani | 97 percent |
| `03-jalebi.jpg` | Jalebi | 99 percent |

All three were verified against the running classifier, from this folder, before
being chosen. Use the fried rice as the primary: it is the most visually obvious
on a projector. Jalebi is a good second if someone asks for another, because the
colour reads well from the back of a room.

They come from the validation split of
[rajistics/indian_food_images](https://huggingface.co/datasets/rajistics/indian_food_images),
which means the model never trained on them. Worth saying out loud if anyone
asks whether the demo is rigged.

---

## Questions you are likely to get

**"Is the nutrition made up?"**
No. Every ingredient maps to a USDA FoodData Central row, and a recipe's
nutrition is the quantity-scaled sum divided by servings. A few Indian
ingredients with no USDA entry use a documented proxy, recorded per row and on
the ingredient itself in the database. Ten of the two hundred and forty two are
proxies. Two candidates were dropped rather than proxied, because no close
stand-in existed. See `docs/nutrition-rules.md`.

**"Is the recommender a model?"**
No, and deliberately. It is constraint filtering plus a weighted score over
Postgres. The only model in the system is the photo classifier. See
`docs/recommender-logic.md`.

**"How good is the classifier really?"**
84.91 percent top-1 and 93.62 percent top-3 over 20 classes on a 941-image
held-out split. Its confusions are between foods that genuinely look alike, naan
against chapati and idli against dosa. The training images are staged food
photography, so treat that as an upper bound on real phone photos. See
`docs/ml-model.md`.

**"Does it work on a phone?"**
Yes, Android is the primary target and the same build runs there. The web
version is what is on screen because it needs no device or cable. The one open
item is signing off the acceptance scenarios on a physical phone, which needs a
macOS firewall exception on the host.
