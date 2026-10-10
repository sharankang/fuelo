#!/usr/bin/env python3
"""Put the backend into a known state for the live demo.

RUN THIS AFTER LOGGING IN TO THE BROWSER, NOT BEFORE.

Logging in starts a new session, and a new session deletes every ticked
ingredient by design: a tick means "I have this right now" and is not meant to
outlive a sitting (docs/data-model.md, acceptance scenario A4). Crosses survive,
because they encode an allergy. So a pantry seeded before the login arrives on
stage with every tick already wiped and Recommend showing "Nothing feasible yet".

The ordering that works:

  1. docker compose up -d
  2. ./demo/serve.sh, then open http://localhost:8080
  3. log in as the demo account in the browser
  4. python3 demo/seed_demo.py          <- now, after the login

Reloading the page afterwards is fine. A reload is the same run of the app, not
a new session, so the ticks stay put. Only a fresh login, or opening the app in
a new tab, starts another session.

Safe to run repeatedly. Standard library only, so any python3 works.

  python3 demo/seed_demo.py
  python3 demo/seed_demo.py --check     # verify the live state without changing it
  python3 demo/seed_demo.py --url http://localhost:8010
"""

import argparse
import datetime
import json
import sys
import urllib.error
import urllib.request

EMAIL = "demo@fuelo.app"
PASSWORD = "FueloDemo2026"

# 30 year old, 180 cm, 75 kg, moderately active, maintaining weight.
# Chosen because it lands on 2682 kcal with protein exactly 120 g and fat
# exactly 80 g, which are easy numbers to say out loud.
PROFILE = {
    "age": 30,
    "sex": "male",
    "height_cm": 180,
    "weight_kg": 75,
    "activity_level": "moderate",
    "goal": "maintain",
    "dietary_preference": "non_veg",
}

# Everything the user can cook with. A rich appliance set keeps the
# recommendation list long and varied on stage.
EQUIPMENT_TICK = ["no_cook", "kettle", "microwave", "induction", "oven", "air_fryer"]

# A believable home pantry. Tuned so several dishes hit 100 percent and a few sit
# one ingredient short, which is what makes the gap-filler banner appear.
INGREDIENT_TICK = [
    "Onion", "Tomato", "Potato", "Garlic", "Ginger", "Green chilli",
    "Coriander leaves", "Salt", "Black pepper", "Turmeric", "Cumin seeds",
    "Coriander powder", "Red chilli powder", "Garam masala", "Mustard seeds",
    "Sunflower oil", "Olive oil", "Rice (white)", "Red lentils", "Milk",
    "Yogurt", "Butter", "Lemon", "Cucumber", "Carrot",
]

# A few days of history, so the Stats screen opens with a chart that has shape
# rather than a single bar. Each day is a believable spread that lands near the
# 2682 kcal target, which makes the adherence bars read as a real week.
# (days ago, [recipe keys eaten that day])
HISTORY = [
    # Each day is a full day of eating, composed to land in the low 2000s against
    # the 2682 kcal target, so the adherence bars read as a realistic week that is
    # slightly under target rather than a trickle. No peanut dishes, consistent
    # with the allergy.
    (1, ["poha", "masoor_dal", "veg_pulao", "greek_style_yogurt_bowl", "pakode"]),
    (2, ["overnight_oats", "chana_masala", "butter_naan", "veg_fried_rice", "jalebi"]),
    (3, ["upma", "rajma_masala", "chapati", "samosa", "mushroom_pasta"]),
    (4, ["granola_bake", "chicken_curry", "veg_pulao", "kaathi_roll", "raita"]),
    (5, ["masala_dosa", "palak_paneer", "chapati", "fruit_salad", "pizza"]),
]

# Fixed clock times for those meals, so a day's logs stay inside that day. An
# incrementing offset used to push the last entries past midnight, which split a
# day in two on the chart.
MEAL_HOURS = [8, 13, 16, 20, 22]


# The allergy. Crossed, not merely unticked, so the Pantry screen shows the
# strikethrough and the red cross, and no peanut dish can be recommended.
#
# Both entries are crossed on purpose. The catalog is a controlled vocabulary
# with no fuzzy matching, so "Peanuts" and "Peanut butter" are separate items and
# crossing one does not touch the other. That is correct behaviour, but a real
# peanut allergy excludes both, and leaving a peanut butter sandwich in the list
# would undercut the point on stage.
INGREDIENT_CROSS = ["Peanuts", "Peanut butter"]


def call(url, method="GET", body=None, token=None):
    data = json.dumps(body).encode() if body is not None else None
    request = urllib.request.Request(url, data=data, method=method)
    request.add_header("Content-Type", "application/json")
    if token:
        request.add_header("Authorization", f"Bearer {token}")
    with urllib.request.urlopen(request, timeout=20) as response:
        raw = response.read()
        return json.loads(raw) if raw else None


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--url", default="http://localhost:8010")
    parser.add_argument("--check", action="store_true",
                        help="report the live demo state without changing it")
    args = parser.parse_args()
    base = args.url.rstrip("/")

    try:
        call(f"{base}/")
    except Exception as error:
        print(f"Backend not reachable at {base}: {error}")
        print("Start it with: docker compose up -d")
        return 1

    # Sign up, or log in and wipe the previous run's state.
    try:
        auth = call(f"{base}/auth/signup", "POST",
                    {"email": EMAIL, "password": PASSWORD})
        print(f"created {EMAIL}")
    except urllib.error.HTTPError as error:
        if error.code != 409:
            raise
        try:
            auth = call(f"{base}/auth/login", "POST",
                        {"email": EMAIL, "password": PASSWORD})
            print(f"reusing {EMAIL}")
        except urllib.error.HTTPError as login_error:
            if login_error.code != 401:
                raise
            # The account exists with a different password, so this script
            # cannot take it over. Rather than fail halfway through, say exactly
            # how to clear it.
            print(f"{EMAIL} already exists with a different password.")
            print("Wipe the database and start clean:")
            print("  docker compose down -v && docker compose up -d")
            print("then run this script again.")
            return 1
    token = auth["token"]

    if args.check:
        return report(base, token)

    # A session start clears ticks, exactly as an app launch would. Doing it
    # here means the pantry below is the only tick state that survives.
    call(f"{base}/me/session/start", "POST", {}, token)

    # Clear anything left from a previous demo run.
    for kind in ("own", "recommended"):
        for meal in call(f"{base}/me/meals?kind={kind}", token=token):
            call(f"{base}/me/meals/{meal['id']}", "DELETE", token=token)

    envelope = call(f"{base}/me/profile", "PUT", PROFILE, token)
    targets = envelope["targets"]
    print(f"targets: {targets['calories']} kcal, {targets['protein_g']} g protein, "
          f"{targets['carbs_g']} g carbs, {targets['fat_g']} g fat")

    ingredients = {i["name"]: i["id"] for i in call(f"{base}/catalog/ingredients")}
    equipment = {e["name"]: e["id"] for e in call(f"{base}/catalog/equipment")}

    # Clear every existing pantry row so a rerun cannot leave a stale cross behind.
    pantry = call(f"{base}/me/pantry", token=token)
    for row in pantry["ingredients"]:
        call(f"{base}/me/pantry/ingredient/{row['ingredient_id']}", "PUT",
             {"state": "unset"}, token)
    for row in pantry["equipment"]:
        call(f"{base}/me/pantry/equipment/{row['equipment_id']}", "PUT",
             {"state": "unset"}, token)

    missing = [n for n in INGREDIENT_TICK + INGREDIENT_CROSS if n not in ingredients]
    if missing:
        print(f"ERROR: not in the catalog: {missing}")
        return 1

    for name in EQUIPMENT_TICK:
        call(f"{base}/me/pantry/equipment/{equipment[name]}", "PUT",
             {"state": "tick"}, token)
    for name in INGREDIENT_TICK:
        call(f"{base}/me/pantry/ingredient/{ingredients[name]}", "PUT",
             {"state": "tick"}, token)
    for name in INGREDIENT_CROSS:
        call(f"{base}/me/pantry/ingredient/{ingredients[name]}", "PUT",
             {"state": "cross"}, token)
    print(f"pantry: {len(INGREDIENT_TICK)} ticked, "
          f"{len(INGREDIENT_CROSS)} crossed, {len(EQUIPMENT_TICK)} appliances")

    result = call(f"{base}/recommendations", "POST", {"limit": 100}, token)
    dishes = result["dishes"]
    perfect = [d for d in dishes if d["match_ratio"] == 1.0]
    gap = result["gap_filler"]
    print(f"recommendations: {len(dishes)} feasible, {len(perfect)} at 100 percent")
    print(f"  top 3: {', '.join(d['name'] for d in dishes[:3])}")
    if gap:
        print(f"  gap filler: buy {gap['ingredient_name']} to unlock {gap['unlocks']}")
    else:
        print("  WARNING: no gap filler, the banner will not appear on stage")

    peanut_dishes = [d["name"] for d in dishes if "eanut" in d["name"]]
    print(f"  peanut dishes present: {peanut_dishes or 'none, the crosses are working'}")

    seed_history(base, token)

    print("\nReady.")
    print("Reloading the page is safe: a reload is the same session and keeps the")
    print("ticks. Logging in again, or opening the app in a new tab, is not, and")
    print("clears them by design. If that happens, just run this script again.")
    return 0


def seed_history(base, token):
    """Backdate a few days of logs so Stats has a chart worth showing.

    Today is left empty on purpose: the two meals logged during the demo become
    today's bar, so the audience sees the chart react to what just happened.
    """
    # The API has no delete-log endpoint, by design: a log is a historical fact,
    # not a draft. So this is additive and skips when history already exists,
    # which keeps repeated runs from inflating the week. demo/reset.sh clears
    # logs at the database level when a genuinely clean slate is wanted.
    existing = call(f"{base}/me/logs", token=token)
    if existing:
        print(f"history: {len(existing)} logs already present, leaving them alone")
        print("         run demo/reset.sh for a clean slate")
        return

    # recipe_key to id, taken from the recipe endpoint by walking the ids once.
    by_key = {}
    for recipe_id in range(1, 120):
        try:
            detail = call(f"{base}/recipes/{recipe_id}")
        except urllib.error.HTTPError:
            continue
        by_key[detail["key"]] = detail["id"]

    # Stats buckets by UTC date, so the times below are UTC too.
    today = datetime.datetime.now(datetime.timezone.utc).date()
    logged = 0
    for days_ago, keys in HISTORY:
        day = today - datetime.timedelta(days=days_ago)
        for index, key in enumerate(keys):
            if key not in by_key:
                print(f"  WARNING: history recipe '{key}' not found, skipping")
                continue
            hour = MEAL_HOURS[index % len(MEAL_HOURS)]
            when = datetime.datetime.combine(
                day, datetime.time(hour=hour), tzinfo=datetime.timezone.utc)
            call(f"{base}/me/logs", "POST",
                 {"recipe_id": by_key[key], "logged_at": when.isoformat()}, token)
            logged += 1

    stats = call(f"{base}/me/stats?period=week", token=token)
    days_with_food = sum(1 for d in stats["days"] if d["intake"]["calories"] > 0)
    print(f"history: {logged} meals across {days_with_food} days, "
          f"adherence {stats['adherence']['calories_pct']:.0f} percent of the calorie target")


def report(base, token):
    """Read-only snapshot of the live demo state."""
    pantry = call(f"{base}/me/pantry", token=token)
    ticked = sum(1 for r in pantry["ingredients"] if r["state"] == "tick")
    crossed = sum(1 for r in pantry["ingredients"] if r["state"] == "cross")
    appliances = sum(1 for r in pantry["equipment"] if r["state"] == "tick")
    result = call(f"{base}/recommendations", "POST", {"limit": 100}, token)
    gap = result["gap_filler"]

    print(f"pantry        : {ticked} ticked, {crossed} crossed, {appliances} appliances")
    print(f"recommendations: {len(result['dishes'])} feasible")
    print(f"gap filler    : {gap['ingredient_name'] + ', unlocks ' + str(gap['unlocks']) if gap else 'NONE'}")

    ok = ticked > 0 and crossed > 0 and appliances > 0 and result["dishes"] and gap
    print("\nDEMO READY" if ok else "\nNOT READY: run this script without --check, after logging in")
    return 0 if ok else 1


if __name__ == "__main__":
    sys.exit(main())
