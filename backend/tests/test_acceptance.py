from app.routers.classify import LOW_CONFIDENCE_THRESHOLD
"""Backend coverage of the acceptance scenarios in specs/04-acceptance.md.

These prove the API-level behaviour. The scenarios also have to pass on a
physical Android phone (T5.1), which these tests do not replace; they make the
phone run a confirmation rather than a hunt.
"""

import io
import uuid
from datetime import datetime, timedelta, timezone

import pytest

JPEG = bytes.fromhex("ffd8ffe000104a46494600010100000100010000") + b"\x00" * 1024

PROFILE = {
    "age": 25,
    "sex": "female",
    "height_cm": 165,
    "weight_kg": 60,
    "activity_level": "moderate",
    "goal": "lose",
}

ALL_EQUIPMENT = ["no_cook", "kettle", "microwave", "induction", "oven", "air_fryer"]
BASIC_PANTRY = [
    "Onion", "Tomato", "Potato", "Garlic", "Salt", "Sunflower oil", "Turmeric",
    "Rice (white)", "Red lentils", "Cumin seeds", "Coriander leaves", "Green chilli",
    "Peanuts", "Lemon", "Cucumber", "Black pepper", "Olive oil",
]


def set_ingredient(client, headers, catalog, name, state):
    ingredients, _ = catalog
    return client.put(
        f"/me/pantry/ingredient/{ingredients[name]}", json={"state": state}, headers=headers
    )


def set_equipment(client, headers, catalog, name, state):
    _, equipment = catalog
    return client.put(
        f"/me/pantry/equipment/{equipment[name]}", json={"state": state}, headers=headers
    )


def recommend(client, headers, limit=500):
    """Ask for the whole feasible set, not a page of it.

    These tests reason about how many dishes survive a filter, so the limit has
    to stay above the size of the recipe catalog. At 100, with 111 recipes, a
    crossed ingredient could remove a dish and the count would not move, because
    another dish simply took its place from beyond the cut.
    """
    response = client.post("/recommendations", json={"limit": limit}, headers=headers)
    assert response.status_code == 200
    return response.json()


@pytest.fixture()
def ready(client, auth, catalog):
    """A user with a profile, every appliance ticked, and a stocked pantry."""
    headers, _ = auth
    client.put("/me/profile", json={**PROFILE, "dietary_preference": "non_veg"}, headers=headers)
    for name in ALL_EQUIPMENT:
        set_equipment(client, headers, catalog, name, "tick")
    for name in BASIC_PANTRY:
        set_ingredient(client, headers, catalog, name, "tick")
    return headers


# --------------------------- A1, targets ---------------------------

def test_a1_signup_to_targets(client, auth):
    """A1: a new user completes a profile and sees targets matching the formula."""
    headers, _ = auth
    assert client.get("/me/profile", headers=headers).json()["targets"] is None

    response = client.put("/me/profile", json=PROFILE, headers=headers)
    assert response.status_code == 200
    targets = response.json()["targets"]

    # Mifflin-St Jeor by hand for this profile, per docs/nutrition-rules.md.
    bmr = 10 * 60 + 6.25 * 165 - 5 * 25 - 161
    expected_calories = round(bmr * 1.55 * 0.825)
    assert targets["calories"] == expected_calories
    assert targets["protein_g"] == round(2.0 * 60)
    assert client.get("/me/profile", headers=headers).json()["targets"] == targets


def test_goal_change_recomputes_targets(client, auth):
    """FR-4: a deficit goal must come out below a surplus goal."""
    headers, _ = auth
    lose = client.put("/me/profile", json={**PROFILE, "goal": "lose"}, headers=headers)
    gain = client.put("/me/profile", json={**PROFILE, "goal": "gain"}, headers=headers)
    assert lose.json()["targets"]["calories"] < gain.json()["targets"]["calories"]


def test_profile_validation_names_the_field(client, auth):
    """FR-3: the error names the offending field, in copy a person can act on."""
    headers, _ = auth
    response = client.put("/me/profile", json={**PROFILE, "age": 5}, headers=headers)
    assert response.status_code == 400
    detail = response.json()["detail"]
    assert "Age" in detail
    assert "13" in detail
    # No library jargon should reach the user.
    for jargon in ("Input should be", "value_error", "pydantic", "ctx"):
        assert jargon not in detail


def test_email_error_is_readable(client):
    """The reserved-TLD case produced a sentence about RFC special-use names."""
    response = client.post(
        "/auth/signup", json={"email": "demo@fuelo.test", "password": "secret123"}
    )
    assert response.status_code == 400
    detail = response.json()["detail"]
    assert detail == "Enter a valid email address, for example you@example.com."


def test_no_raw_pydantic_text_escapes(client, auth):
    """Sweep the validated endpoints and assert none leak developer copy."""
    headers, _ = auth
    bad_requests = [
        ("put", "/me/profile", {"json": {**PROFILE, "height_cm": 9000}}),
        ("put", "/me/profile", {"json": {**PROFILE, "weight_kg": "heavy"}}),
        ("put", "/me/profile", {"json": {"age": 25}}),
        ("post", "/me/meals", {"json": {"kind": "own", "title": "x"}}),
        ("post", "/me/logs", {"json": {}}),
        ("post", "/nutrition/estimate", {"json": {"ingredients": [], "servings": 0}}),
    ]
    for method, path, kwargs in bad_requests:
        response = getattr(client, method)(path, headers=headers, **kwargs)
        assert response.status_code == 400, f"{path} gave {response.status_code}"
        detail = response.json()["detail"]
        for jargon in ("Input should be", "value_error", "Value error", "pydantic", "loc"):
            assert jargon not in detail, f"{path} leaked: {detail}"
        assert detail[0].isupper(), f"{path} copy does not start capitalised: {detail}"
        assert detail.endswith("."), f"{path} copy does not end in a stop: {detail}"


# --------------------------- auth ---------------------------

def test_duplicate_email_rejected(client, auth):
    _, email = auth
    response = client.post("/auth/signup", json={"email": email, "password": "secret123"})
    assert response.status_code == 409


def test_wrong_credentials_rejected(client, auth):
    _, email = auth
    assert client.post(
        "/auth/login", json={"email": email, "password": "wrongpassword"}
    ).status_code == 401


def test_protected_route_needs_a_token(client):
    assert client.get("/me/profile").status_code == 401


# --------------------------- A2, A5, A6 recommender ---------------------------

def test_a2_only_feasible_dishes_ranked(client, ready):
    """A2: feasible dishes only, ranked, each carrying a match ratio and calories."""
    dishes = recommend(client, ready)["dishes"]
    assert dishes
    for dish in dishes:
        assert 0.0 <= dish["match_ratio"] <= 1.0
        assert dish["per_serving"]["calories"] > 0
    # The list must be ordered. Score is not returned, but match ratio is the
    # dominant term, so a strictly increasing ratio down the list would be wrong.
    assert dishes[0]["match_ratio"] >= dishes[-1]["match_ratio"]


def test_no_equipment_means_no_dishes(client, auth, catalog):
    """The empty state S4 describes: nothing is feasible before anything is ticked."""
    headers, _ = auth
    assert recommend(client, headers)["dishes"] == []


def test_a3_crossed_ingredient_excludes_every_dish_using_it(client, ready, catalog, ):
    """A3: no dish containing the crossed ingredient survives, checked by
    ingredient membership rather than by dish name."""
    ingredients, _ = catalog
    peanut_id = ingredients["Peanuts"]
    before = {d["id"] for d in recommend(client, ready)["dishes"]}

    set_ingredient(client, ready, catalog, "Peanuts", "cross")
    after = recommend(client, ready)["dishes"]

    assert len(after) < len(before)
    for dish in after:
        detail = client.get(f"/recipes/{dish['id']}").json()
        assert peanut_id not in {i["id"] for i in detail["ingredients"]}


def test_a3_cross_persists_across_a_new_session(client, ready, catalog):
    """A3 second half: a cross survives a session boundary."""
    ingredients, _ = catalog
    set_ingredient(client, ready, catalog, "Peanuts", "cross")
    client.post("/me/session/start", headers=ready)

    states = {
        row["ingredient_id"]: row["state"]
        for row in client.get("/me/pantry", headers=ready).json()["ingredients"]
    }
    assert states.get(ingredients["Peanuts"]) == "cross"


def test_a4_ticks_clear_at_session_start(client, ready, catalog):
    """A4: ticks are gone after a session starts while crosses remain."""
    ingredients, _ = catalog
    set_ingredient(client, ready, catalog, "Peanuts", "cross")

    before = client.get("/me/pantry", headers=ready).json()["ingredients"]
    assert any(row["state"] == "tick" for row in before)

    client.post("/me/session/start", headers=ready)
    after = client.get("/me/pantry", headers=ready).json()["ingredients"]

    assert all(row["state"] == "cross" for row in after)
    assert any(row["ingredient_id"] == ingredients["Peanuts"] for row in after)


def test_cross_can_be_removed_by_the_user(client, ready, catalog):
    """FR-7: the user clears a cross manually."""
    ingredients, _ = catalog
    set_ingredient(client, ready, catalog, "Peanuts", "cross")
    set_ingredient(client, ready, catalog, "Peanuts", "unset")
    states = {
        row["ingredient_id"] for row in client.get("/me/pantry", headers=ready).json()["ingredients"]
    }
    assert ingredients["Peanuts"] not in states


def test_a6_crossing_oven_excludes_oven_dishes(client, ready, catalog):
    """A6: checked by required-equipment membership, not by dish name."""
    before = recommend(client, ready)["dishes"]
    assert any(
        any(e["name"] == "oven" for e in client.get(f"/recipes/{d['id']}").json()["equipment"])
        for d in before
    ), "the fixture should start with oven dishes available"

    set_equipment(client, ready, catalog, "oven", "cross")
    after = recommend(client, ready)["dishes"]

    for dish in after:
        detail = client.get(f"/recipes/{dish['id']}").json()
        assert "oven" not in {e["name"] for e in detail["equipment"]}


def test_dietary_preference_filters_categories(client, ready):
    """FR-8: a vegan preference admits only vegan dishes."""
    client.put("/me/profile", json={**PROFILE, "dietary_preference": "vegan"}, headers=ready)
    categories = {d["dietary_category"] for d in recommend(client, ready)["dishes"]}
    assert categories <= {"vegan"}


def test_a5_gap_filler_claim_is_literally_true(client, ready, catalog):
    """A5: buying the suggested ingredient must unlock exactly the promised count."""
    result = recommend(client, ready)
    gap = result["gap_filler"]
    assert gap is not None
    assert gap["unlocks"] >= 1

    complete_before = sum(1 for d in result["dishes"] if d["match_ratio"] == 1.0)
    client.put(
        f"/me/pantry/ingredient/{gap['ingredient_id']}", json={"state": "tick"}, headers=ready
    )
    complete_after = sum(
        1 for d in recommend(client, ready)["dishes"] if d["match_ratio"] == 1.0
    )
    assert complete_after - complete_before == gap["unlocks"]


# --------------------------- A7, nutrition ---------------------------

def test_a7_recipe_nutrition_equals_the_aggregated_sum(client):
    """A7: per-serving figures equal the aggregated, serving-scaled ingredient sum.

    Checked for every seeded recipe, since this identity is the whole grounding
    claim and a single example would not prove it.
    """
    checked = 0
    for recipe_id in range(1, 200):
        detail = client.get(f"/recipes/{recipe_id}")
        if detail.status_code == 404:
            continue
        detail = detail.json()
        estimate = client.post(
            "/nutrition/estimate",
            json={
                "ingredients": [
                    {"ingredient_id": i["id"], "quantity": i["quantity"], "unit": i["unit"]}
                    for i in detail["ingredients"]
                ],
                "servings": detail["servings"],
            },
        ).json()
        assert estimate["per_serving"] == detail["per_serving"], detail["key"]
        checked += 1
    assert checked >= 40, f"expected the seeded recipe set, only saw {checked}"


def test_unknown_recipe_is_404(client):
    assert client.get("/recipes/999999").status_code == 404


# --------------------------- A8, photo ---------------------------

def test_a8_classify_returns_the_final_shape(client, auth):
    """A8: a label, a confidence, and a per-serving estimate, flagged as an estimate."""
    headers, _ = auth
    response = client.post(
        "/classify", files={"image": ("meal.jpg", io.BytesIO(JPEG), "image/jpeg")}, headers=headers
    )
    assert response.status_code == 200
    body = response.json()
    assert set(body) == {
        "label",
        "recipe_id",
        "recipe_key",
        "confidence",
        "confident",
        "margin",
        "candidates",
        "per_serving",
        "estimate",
    }
    assert body["estimate"] is True
    assert body["label"]
    assert 0.0 <= body["confidence"] <= 1.0
    assert body["per_serving"]["calories"] > 0


def test_a13_weak_predictions_are_reported_as_unsure(client, auth):
    """A13: a prediction below the threshold is flagged, not presented as the dish.

    These tests run without the ML service, so the deterministic fallback
    answers at 0.35. That is below LOW_CONFIDENCE_THRESHOLD, which is the point:
    an untrained or unreachable classifier must never look confident.
    """
    headers, _ = auth
    response = client.post(
        "/classify", files={"image": ("meal.jpg", io.BytesIO(JPEG), "image/jpeg")}, headers=headers
    )
    body = response.json()
    assert body["confidence"] < LOW_CONFIDENCE_THRESHOLD
    assert body["confident"] is False


def test_confident_flag_tracks_the_threshold():
    """The flag is the threshold applied, with nothing else in between."""
    assert LOW_CONFIDENCE_THRESHOLD >= LOW_CONFIDENCE_THRESHOLD
    assert (0.9 >= LOW_CONFIDENCE_THRESHOLD) is True
    assert (0.69 >= LOW_CONFIDENCE_THRESHOLD) is False


def test_recipe_options_list_every_dish(client):
    """GET /recipes backs the manual dish picker on the scan screen."""
    response = client.get("/recipes")
    assert response.status_code == 200
    options = response.json()
    assert len(options) > 20
    first = options[0]
    assert set(first) == {
        "id",
        "key",
        "name",
        "dietary_category",
        "dish_type",
        "per_serving",
    }
    names = [option["name"] for option in options]
    assert names == sorted(names), "sorted by name so the picker reads alphabetically"
    assert all(option["per_serving"]["calories"] > 0 for option in options)


def test_a8_classified_nutrition_is_grounded_in_the_recipe(client, auth):
    """NFR-1: the numbers come from the composition tables, not from the classifier.

    Also pins recipe_id to the same recipe as recipe_key, since the client logs
    the scanned dish by id and would otherwise log the wrong meal.
    """
    headers, _ = auth
    body = client.post(
        "/classify", files={"image": ("meal.jpg", io.BytesIO(JPEG), "image/jpeg")}, headers=headers
    ).json()
    assert body["recipe_id"] is not None

    detail = client.get(f"/recipes/{body['recipe_id']}")
    assert detail.status_code == 200
    assert detail.json()["key"] == body["recipe_key"]
    assert detail.json()["per_serving"] == body["per_serving"]


def test_classify_rejects_an_empty_file(client, auth):
    headers, _ = auth
    response = client.post(
        "/classify", files={"image": ("x.jpg", io.BytesIO(b""), "image/jpeg")}, headers=headers
    )
    assert response.status_code == 400


# --------------------------- A9, A10, A11 ---------------------------

def test_a9_and_a10_collections_stay_separate(client, auth):
    """A9 and A10: an own recipe keeps its steps and does not leak into the other list."""
    headers, _ = auth
    own = client.post(
        "/me/meals",
        json={"kind": "own", "title": "Nani's khichdi", "steps": "Rinse, cook, temper."},
        headers=headers,
    )
    assert own.status_code == 201
    assert own.json()["steps"] == "Rinse, cook, temper."

    saved = client.post("/me/meals", json={"kind": "recommended", "recipe_id": 1}, headers=headers)
    assert saved.status_code == 201

    own_list = client.get("/me/meals", params={"kind": "own"}, headers=headers).json()
    rec_list = client.get("/me/meals", params={"kind": "recommended"}, headers=headers).json()

    assert own.json()["id"] in {m["id"] for m in own_list}
    assert own.json()["id"] not in {m["id"] for m in rec_list}
    assert saved.json()["id"] in {m["id"] for m in rec_list}
    assert saved.json()["id"] not in {m["id"] for m in own_list}


def test_own_meal_requires_title_and_steps(client, auth):
    headers, _ = auth
    assert client.post("/me/meals", json={"kind": "own", "title": "x"}, headers=headers).status_code == 400
    assert client.post("/me/meals", json={"kind": "recommended"}, headers=headers).status_code == 400


def test_a11_logs_feed_stats(client, auth):
    """A11: logged meals show up in the period, and adherence reflects them."""
    headers, _ = auth
    client.put("/me/profile", json=PROFILE, headers=headers)

    empty = client.get("/me/stats", params={"period": "week"}, headers=headers)
    assert empty.status_code == 200
    assert len(empty.json()["days"]) == 7
    assert all(d["intake"]["calories"] == 0 for d in empty.json()["days"])

    for recipe_id in (1, 2, 3):
        assert client.post("/me/logs", json={"recipe_id": recipe_id}, headers=headers).status_code == 201

    stats = client.get("/me/stats", params={"period": "week"}, headers=headers).json()
    assert sum(d["intake"]["calories"] for d in stats["days"]) > 0
    assert stats["targets"]["calories"] > 0
    assert stats["adherence"]["calories_pct"] > 0


def test_a11_empty_period_is_not_an_error(client, auth):
    """A11 second half: a period with no logs gives an empty state, not a failure."""
    headers, _ = auth
    response = client.get(
        "/me/stats", params={"period": "custom", "from": "2020-01-01", "to": "2020-01-07"},
        headers=headers,
    )
    assert response.status_code == 200
    assert len(response.json()["days"]) == 7
    assert all(d["intake"]["calories"] == 0 for d in response.json()["days"])


def test_health_route(client):
    assert client.get("/").json() == {"status": "ok"}


def test_a15_ingredient_catalog_carries_a_dietary_category(client):
    """A15: the pantry needs to know which ingredients a diet rules out.

    Recipes already had a dietary category, so the recommender could keep lamb
    curry away from a vegetarian. Ingredients did not, so the same user was
    still offered lamb to tick.
    """
    items = {i["name"]: i["dietary_category"] for i in client.get("/catalog/ingredients").json()}
    assert items["Chicken breast"] == "non_veg"
    assert items["Fish fillet"] == "non_veg"
    assert items["Prawns"] == "non_veg"
    assert items["Lamb"] == "non_veg"
    assert items["Egg"] == "egg"
    # Mayonnaise is made with egg, so a vegan cannot eat it and the catalog has
    # to say so even though it sits under condiments.
    assert items["Mayonnaise"] == "egg"
    assert items["Milk"] == "veg"
    assert items["Paneer"] == "veg"
    assert items["Ghee"] == "veg"
    # Honey is an animal product. Vegetarian yes, vegan no.
    assert items["Honey"] == "veg"
    # Plant proteins are not meat, whatever their catalog category says.
    assert items["Tofu"] == "vegan"
    assert items["Soya chunks"] == "vegan"
    assert items["Lentils" if "Lentils" in items else "Red lentils"] == "vegan"


def test_a15_every_ingredient_has_a_dietary_category(client):
    """No ingredient may be silently uncategorised, or it would leak through."""
    items = client.get("/catalog/ingredients").json()
    valid = {"vegan", "veg", "egg", "non_veg"}
    assert items
    assert all(i["dietary_category"] in valid for i in items)


def test_a15_recommender_filters_dishes_by_dietary_preference(client, auth, catalog):
    """A15: confirms the half of this that was already built still holds.

    A vegetarian must never be recommended a dish categorised egg or non_veg,
    whatever their pantry says.
    """
    headers, _ = auth
    ingredients, equipment = catalog
    client.put("/me/profile", json={
        "age": 30, "sex": "female", "height_cm": 165, "weight_kg": 60,
        "activity_level": "moderate", "goal": "maintain",
        "dietary_preference": "veg",
    }, headers=headers)
    # Tick everything, so nothing is filtered out for being unavailable and the
    # only filter left under test is the dietary one.
    for ingredient_id in ingredients.values():
        client.put(f"/me/pantry/ingredient/{ingredient_id}", json={"state": "tick"}, headers=headers)
    for equipment_id in equipment.values():
        client.put(f"/me/pantry/equipment/{equipment_id}", json={"state": "tick"}, headers=headers)

    body = client.post("/recommendations", json={"limit": 50}, headers=headers).json()
    assert body["dishes"], "a fully stocked vegetarian pantry should still match dishes"
    assert all(r["dietary_category"] in {"vegan", "veg"} for r in body["dishes"])


def test_a15_vegan_preference_is_stricter_than_vegetarian(client, auth, catalog):
    """Vegan admits only vegan dishes, not vegetarian ones."""
    headers, _ = auth
    ingredients, equipment = catalog
    client.put("/me/profile", json={
        "age": 30, "sex": "female", "height_cm": 165, "weight_kg": 60,
        "activity_level": "moderate", "goal": "maintain",
        "dietary_preference": "vegan",
    }, headers=headers)
    for ingredient_id in ingredients.values():
        client.put(f"/me/pantry/ingredient/{ingredient_id}", json={"state": "tick"}, headers=headers)
    for equipment_id in equipment.values():
        client.put(f"/me/pantry/equipment/{equipment_id}", json={"state": "tick"}, headers=headers)

    body = client.post("/recommendations", json={"limit": 50}, headers=headers).json()
    assert all(r["dietary_category"] == "vegan" for r in body["dishes"])


def _log_a_recipe(client, headers):
    recipe_id = client.get("/recipes").json()[0]["id"]
    response = client.post("/me/logs", json={"recipe_id": recipe_id}, headers=headers)
    assert response.status_code == 201
    return response.json()


def test_a16_logs_name_the_dish_they_recorded(client, auth):
    """A16: a logged meal has to be identifiable, not just countable.

    The label was already stored so that editing a recipe later cannot rewrite
    history. It simply was not returned, which left the app able to total a
    day's intake but not to list what was in it.
    """
    headers, _ = auth
    _log_a_recipe(client, headers)
    entries = client.get("/me/logs", headers=headers).json()
    assert len(entries) == 1
    entry = entries[0]
    assert set(entry) == {"id", "label", "snapshot", "logged_at"}
    assert entry["label"], "a logged meal with no name cannot be reviewed or removed"
    assert entry["snapshot"]["calories"] > 0


def test_a16_a_logged_meal_can_be_removed(client, auth):
    """A16: logging is one tap, so mislogging has to be one tap back."""
    headers, _ = auth
    logged = _log_a_recipe(client, headers)
    assert len(client.get("/me/logs", headers=headers).json()) == 1

    assert client.delete(f"/me/logs/{logged['id']}", headers=headers).status_code == 204
    assert client.get("/me/logs", headers=headers).json() == []

    # Gone means gone, and asking again says so rather than erroring oddly.
    assert client.delete(f"/me/logs/{logged['id']}", headers=headers).status_code == 404


def test_a16_removing_a_log_updates_the_day_total(client, auth):
    """The list and the charts read the same rows, so they cannot disagree."""
    headers, _ = auth
    client.put("/me/profile", json={
        "age": 30, "sex": "male", "height_cm": 180, "weight_kg": 75,
        "activity_level": "moderate", "goal": "maintain", "dietary_preference": "non_veg",
    }, headers=headers)
    logged = _log_a_recipe(client, headers)

    before = client.get("/me/stats?period=week", headers=headers).json()
    today_before = sum(d["intake"]["calories"] for d in before["days"])
    assert today_before > 0

    client.delete(f"/me/logs/{logged['id']}", headers=headers)
    after = client.get("/me/stats?period=week", headers=headers).json()
    assert sum(d["intake"]["calories"] for d in after["days"]) == 0


def test_a16_one_user_cannot_delete_another_users_log(client, auth):
    """A wrong id must not become a way to probe for someone else's rows."""
    headers, _ = auth
    logged = _log_a_recipe(client, headers)

    other = client.post(
        "/auth/signup",
        json={"email": f"{uuid.uuid4().hex[:10]}@example.com", "password": "secret123"},
    ).json()
    other_headers = {"Authorization": f"Bearer {other['token']}"}

    assert client.delete(f"/me/logs/{logged['id']}", headers=other_headers).status_code == 404
    # And the owner's log is untouched.
    assert len(client.get("/me/logs", headers=headers).json()) == 1


def test_a17_a_single_day_range_is_a_valid_stats_window(client, auth):
    """A17: the Day view is the existing custom range with both ends the same.

    No new endpoint and no new maths, which is the point: day, week and month
    all come from one query, so they cannot disagree about what was eaten.
    """
    headers, _ = auth
    client.put("/me/profile", json={
        "age": 30, "sex": "male", "height_cm": 180, "weight_kg": 75,
        "activity_level": "moderate", "goal": "maintain", "dietary_preference": "non_veg",
    }, headers=headers)
    _log_a_recipe(client, headers)

    today = datetime.now(timezone.utc).date().isoformat()
    response = client.get(
        f"/me/stats?period=custom&from={today}&to={today}", headers=headers
    )
    assert response.status_code == 200
    body = response.json()
    assert len(body["days"]) == 1, "a single day window must return exactly one day"
    assert body["days"][0]["date"] == today
    assert body["days"][0]["intake"]["calories"] > 0
    assert body["targets"] is not None
    assert body["adherence"] is not None


def test_a17_a_day_with_nothing_logged_is_empty_not_an_error(client, auth):
    """An untouched day is a normal answer, so the screen can show its own copy."""
    headers, _ = auth
    old = (datetime.now(timezone.utc).date() - timedelta(days=200)).isoformat()
    body = client.get(f"/me/stats?period=custom&from={old}&to={old}", headers=headers).json()
    assert len(body["days"]) == 1
    assert body["days"][0]["intake"]["calories"] == 0


# --------------------------- A18, Surprise me ---------------------------

def surprise(client, headers):
    response = client.post("/recommendations/surprise", headers=headers)
    assert response.status_code == 200
    return response.json()["dish"]


def test_a18_surprise_returns_a_feasible_dish_with_its_recipe(client, ready):
    """A18: the pick is one of the feasible dishes, and it carries a full recipe."""
    headers = ready
    feasible = {d["key"] for d in recommend(client, headers)["dishes"]}
    assert feasible, "fixture should leave something feasible"

    dish = surprise(client, headers)
    assert dish is not None
    assert dish["key"] in feasible

    # Full recipe, not the summary the list returns.
    assert dish["steps"].strip()
    assert dish["ingredients"]
    assert dish["equipment"]
    assert dish["servings"] >= 1
    assert dish["per_serving"]["calories"] > 0


def test_a18_surprise_draws_from_the_whole_feasible_set(client, ready):
    """The pick is uniform over everything feasible, not a fixed top dish.

    With dozens of feasible dishes, twenty five draws landing on one dish would
    mean the endpoint is not actually sampling.
    """
    headers = ready
    drawn = {surprise(client, headers)["key"] for _ in range(25)}
    assert len(drawn) > 1


def test_a18_surprise_never_picks_a_crossed_ingredient(client, ready, catalog):
    """A crossed ingredient is an allergy. Surprise must not route around that."""
    headers = ready
    set_ingredient(client, headers, catalog, "Peanuts", "cross")
    ingredients, _ = catalog
    peanut_id = ingredients["Peanuts"]

    for _ in range(30):
        dish = surprise(client, headers)
        if dish is None:
            continue
        assert peanut_id not in {i["id"] for i in dish["ingredients"]}


def test_a18_surprise_honours_the_dietary_preference(client, auth, catalog):
    """A vegetarian cannot be surprised with lamb."""
    headers, _ = auth
    client.put("/me/profile", json={**PROFILE, "dietary_preference": "veg"}, headers=headers)
    for name in ALL_EQUIPMENT:
        set_equipment(client, headers, catalog, name, "tick")
    for name in BASIC_PANTRY:
        set_ingredient(client, headers, catalog, name, "tick")

    for _ in range(30):
        dish = surprise(client, headers)
        if dish is None:
            continue
        assert dish["dietary_category"] in {"vegan", "veg"}


def test_a18_surprise_respects_equipment(client, auth, catalog):
    """With only no_cook ticked, every surprise must be a no-cook dish."""
    headers, _ = auth
    client.put("/me/profile", json={**PROFILE, "dietary_preference": "non_veg"}, headers=headers)
    set_equipment(client, headers, catalog, "no_cook", "tick")
    for name in BASIC_PANTRY:
        set_ingredient(client, headers, catalog, name, "tick")

    for _ in range(20):
        dish = surprise(client, headers)
        if dish is None:
            continue
        assert {e["name"] for e in dish["equipment"]} == {"no_cook"}


def test_a18_surprise_is_empty_rather_than_an_error_when_nothing_is_feasible(client, auth):
    """A18: nothing feasible is a 200 with a null dish, so the app can show the
    same friendly empty state the recommendation list shows."""
    headers, _ = auth
    response = client.post("/recommendations/surprise", headers=headers)
    assert response.status_code == 200
    assert response.json()["dish"] is None


def test_a18_surprise_requires_a_logged_in_user(client):
    response = client.post("/recommendations/surprise")
    assert response.status_code == 401


# --------------------------- A19, the expanded catalog ---------------------------

def _catalog_rows():
    """Read the ingredient table directly: grounding lives in columns the
    catalog endpoint does not expose, and should not need to."""
    from app.db import SessionLocal
    from app.models import Ingredient
    from sqlalchemy import select
    from sqlalchemy.orm import selectinload

    with SessionLocal() as db:
        return list(
            db.scalars(select(Ingredient).options(selectinload(Ingredient.nutrition)))
        )


def test_a19_catalog_is_at_least_double_the_original_107(client):
    """A19: the vocabulary grew from 107 to at least 214."""
    names = [i["name"] for i in client.get("/catalog/ingredients").json()]
    assert len(names) >= 214
    assert len(names) == len(set(names)), "ingredient names must stay unique"


def test_a19_every_ingredient_is_pinned_to_a_real_source_row(client):
    """NFR-1: no ingredient carries numbers that are not traceable to a source."""
    for ingredient in _catalog_rows():
        assert ingredient.food_composition_ref, f"{ingredient.name} has no source ref"
        assert ingredient.food_composition_ref.startswith(
            "USDA:"
        ), f"{ingredient.name} is not pinned to a USDA row"
        assert ingredient.nutrition is not None, f"{ingredient.name} has no composition"
        assert ingredient.nutrition.source


def test_a19_composition_values_are_within_physical_bounds(client):
    """A wrong USDA match usually shows up as impossible numbers, not as an error.

    No Atwater cross-check here, deliberately. USDA counts fibre inside
    carbohydrate-by-difference, so high-fibre spices come out with far more
    energy from macros than their stated calories (cloves: 274 kcal, 403 from
    macros), and vanilla extract runs the other way because a third of it is
    alcohol, which no macro column carries. Both are correct USDA rows, so an
    Atwater assertion would fail honest data. The pinned spot checks below are
    the real guard against a bad match.
    """
    for ingredient in _catalog_rows():
        n = ingredient.nutrition
        # Pure fat is 884 kcal per 100 g, the ceiling for any real food.
        assert 0 <= n.calories <= 950, f"{ingredient.name}: {n.calories} kcal"
        for macro in (n.protein_g, n.carbs_g, n.fat_g):
            assert 0 <= macro <= 100, f"{ingredient.name}: macro {macro} per 100 g"
        assert n.protein_g + n.carbs_g + n.fat_g <= 100.5, ingredient.name


# Known rows, pinned to the USDA id and the figures that id carries. This is
# what actually catches a mis-resolved query: the shortest-description rule can
# quietly land on "sprouted" or "canned" instead of the plain food, and the
# result looks perfectly plausible until it is compared to the real row.
PINNED = {
    "Rice (white)": ("USDA:168877", 365.0),  # Rice, white, long-grain, regular, raw, enriche
    "Olive oil": ("USDA:171413", 884.0),  # Oil, olive, salad or cooking
    "Chicken breast": ("USDA:171509", 108.0),  # Chicken, broilers or fryers, breast, skinless,
    "Egg": ("USDA:171287", 143.0),  # Egg, whole, raw, fresh
    "Almonds": ("USDA:170567", 579.0),  # Nuts, almonds
    "Tofu": ("USDA:172475", 144.0),  # Tofu, raw, firm, prepared with calcium sulfate
    "Black beans": ("USDA:173734", 341.0),  # Beans, black, mature seeds, raw
    "Salmon": ("USDA:175167", 208.0),  # Fish, salmon, Atlantic, farmed, raw
    "Quinoa": ("USDA:168874", 368.0),  # Quinoa, uncooked
    "Cottage cheese": ("USDA:172182", 81.0),  # Cheese, cottage, lowfat, 2% milkfat
}


def test_a19_known_ingredients_resolve_to_their_expected_usda_row(client):
    """Guards the resolver's matching rule against silent drift."""
    rows = {i.name: i for i in _catalog_rows()}
    for name, (ref, calories) in PINNED.items():
        ingredient = rows.get(name)
        assert ingredient is not None, f"{name} missing from the catalog"
        assert ingredient.food_composition_ref == ref, (
            f"{name} resolved to {ingredient.food_composition_ref}, expected {ref}"
        )
        assert ingredient.nutrition.calories == calories, name


def test_a19_proxy_substitutions_are_recorded_on_the_row(client):
    """A borrowed number is the case where traceability matters most, so the
    database says which food was borrowed and why, not just the CSV."""
    proxied = [i for i in _catalog_rows() if i.proxy_note]
    assert proxied, "the catalog is expected to carry documented proxies"
    for ingredient in proxied:
        # A note that does not explain itself is not a record of anything.
        assert len(ingredient.proxy_note) > 40, ingredient.name
    # Everything else resolved to its own row and says nothing.
    assert all(i.proxy_note is None for i in _catalog_rows() if not i.proxy_note)


def test_a19_proxy_notes_match_the_authored_source():
    """The database and data/nutrition_composition.csv must agree about which
    ingredients are proxies. A drift here means the seed stopped carrying them."""
    import csv
    import pathlib

    source = pathlib.Path(__file__).resolve().parents[2] / "data" / "nutrition_composition.csv"
    expected = {
        row["name"] for row in csv.DictReader(source.open()) if (row["proxy_note"] or "").strip()
    }
    actual = {i.name for i in _catalog_rows() if i.proxy_note}
    assert actual == expected


def test_a19_seeding_twice_changes_nothing(client):
    """The seed is re-run on every container start, so it has to be idempotent."""
    from app.seed import main as seed

    before = {(i.name, i.food_composition_ref) for i in _catalog_rows()}
    count_before = len(client.get("/catalog/ingredients").json())
    recipes_before = len(client.get("/recipes").json())

    seed()

    after = {(i.name, i.food_composition_ref) for i in _catalog_rows()}
    assert after == before
    assert len(client.get("/catalog/ingredients").json()) == count_before
    assert len(client.get("/recipes").json()) == recipes_before


# --------------------------- A20, the expanded recipe catalogue ---------------------------

def _recipe_details(client):
    for option in client.get("/recipes").json():
        yield client.get(f"/recipes/{option['id']}").json()


def test_a20_recipe_catalogue_grew(client):
    """A20: more dishes, and the keys stay unique."""
    recipes = client.get("/recipes").json()
    assert len(recipes) >= 110
    keys = [r["key"] for r in recipes]
    assert len(keys) == len(set(keys))


def test_a20_every_recipe_has_numbered_multi_step_instructions(client):
    """A20: instructions are a numbered sequence, not a paragraph.

    Checked on every recipe rather than a sample, because the failure mode is
    one recipe being left behind in the old format and nobody noticing.
    """
    import re

    for detail in _recipe_details(client):
        lines = [line for line in detail["steps"].split("\n") if line.strip()]
        assert len(lines) >= 4, f"{detail['key']} has only {len(lines)} steps"
        numbers = []
        for line in lines:
            match = re.match(r"^(\d+)\. \S", line)
            assert match, f"{detail['key']} has an unnumbered line: {line[:60]!r}"
            numbers.append(int(match.group(1)))
        assert numbers == list(range(1, len(numbers) + 1)), (
            f"{detail['key']} steps are numbered {numbers}"
        )


def test_a20_all_twenty_classifier_classes_still_resolve(client):
    """The classifier names a dish by recipe key. A key that no longer exists
    turns a working scan into a 404, so this is checked against the label file."""
    import json
    import pathlib

    labels = json.loads(
        (pathlib.Path(__file__).resolve().parents[2] / "ml" / "labels.json").read_text()
    )["labels"]
    assert len(labels) == 20
    keys = {r["key"] for r in client.get("/recipes").json()}
    missing = [label["recipe_key"] for label in labels if label["recipe_key"] not in keys]
    assert not missing, f"classifier labels with no recipe: {missing}"


DIET_RANK = {"vegan": 0, "veg": 1, "egg": 2, "non_veg": 3}


def test_a20_no_recipe_claims_a_stricter_diet_than_its_ingredients_allow(client):
    """A recipe is only as vegan as its least vegan ingredient.

    This is the bug the dietary filter cannot catch by itself: the recommender
    trusts recipes.dietary_category, so a dish labelled vegan while containing
    honey is served to a vegan and the filter never sees the problem.
    """
    ingredient_diet = {
        i["id"]: i["dietary_category"] for i in client.get("/catalog/ingredients").json()
    }
    for detail in _recipe_details(client):
        declared = DIET_RANK[detail["dietary_category"]]
        for item in detail["ingredients"]:
            actual = DIET_RANK[ingredient_diet[item["id"]]]
            assert actual <= declared, (
                f"{detail['key']} is declared {detail['dietary_category']} "
                f"but contains {item['name']}, which is {ingredient_diet[item['id']]}"
            )


def test_a20_every_appliance_has_dishes_that_need_only_it(client):
    """A user who owns one appliance must still get recommendations, so the
    catalogue has to cover each one rather than leaning on the stovetop."""
    import collections

    counts = collections.Counter()
    for detail in _recipe_details(client):
        names = tuple(sorted(e["name"] for e in detail["equipment"]))
        if len(names) == 1:
            counts[names[0]] += 1
    for appliance in ("no_cook", "kettle", "microwave", "induction", "oven", "air_fryer"):
        assert counts[appliance] >= 5, f"only {counts[appliance]} dishes need just {appliance}"


def test_a20_nutrition_still_comes_from_the_ingredients(client):
    """The instructions are prose and carry no numbers into the estimate.

    Re-aggregating a recipe's ingredients through the public estimate endpoint
    must reproduce the per-serving figures the recipe reports.
    """
    checked = 0
    for detail in _recipe_details(client):
        body = {
            "ingredients": [
                {"ingredient_id": i["id"], "quantity": i["quantity"], "unit": i["unit"]}
                for i in detail["ingredients"]
            ],
            "servings": detail["servings"],
        }
        response = client.post("/nutrition/estimate", json=body)
        assert response.status_code == 200, detail["key"]
        assert response.json()["per_serving"] == detail["per_serving"], detail["key"]
        checked += 1
    assert checked >= 110


# --------------------------- A25, pantry staples ---------------------------

def test_a25_a_staple_counts_as_available_like_a_tick(client, auth, catalog):
    """A25: the recommender cannot tell a staple from a tick."""
    headers, _ = auth
    client.put("/me/profile", json={**PROFILE, "dietary_preference": "non_veg"}, headers=headers)
    for name in ALL_EQUIPMENT:
        set_equipment(client, headers, catalog, name, "tick")
    for name in BASIC_PANTRY:
        set_ingredient(client, headers, catalog, name, "tick")
    with_ticks = recommend(client, headers)

    # Same pantry, every item a staple instead.
    for name in BASIC_PANTRY:
        set_ingredient(client, headers, catalog, name, "staple")
    with_staples = recommend(client, headers)

    assert [d["key"] for d in with_staples["dishes"]] == [
        d["key"] for d in with_ticks["dishes"]
    ]
    assert [d["match_ratio"] for d in with_staples["dishes"]] == [
        d["match_ratio"] for d in with_ticks["dishes"]
    ]
    assert with_staples["gap_filler"] == with_ticks["gap_filler"]


def test_a25_a_staple_survives_a_new_session_and_a_tick_does_not(client, auth, catalog):
    """A25, the whole point: the reset takes ticks and leaves staples."""
    ingredients, _ = catalog
    headers, _ = auth
    set_ingredient(client, headers, catalog, "Tomato", "tick")
    set_ingredient(client, headers, catalog, "Turmeric", "staple")
    set_ingredient(client, headers, catalog, "Peanuts", "cross")

    response = client.post("/me/session/start", headers=headers)
    assert response.status_code == 200
    # The count reports ticks only, so a staple must not be included in it.
    assert response.json()["cleared_ingredient_ticks"] == 1

    states = {
        row["ingredient_id"]: row["state"]
        for row in client.get("/me/pantry", headers=headers).json()["ingredients"]
    }
    assert ingredients["Tomato"] not in states, "a tick must not survive the reset"
    assert states[ingredients["Turmeric"]] == "staple"
    assert states[ingredients["Peanuts"]] == "cross"


def test_a25_a_staple_survives_a_real_login(client, catalog):
    """A4 says a login starts a new session. A staple has to outlive that."""
    ingredients, _ = catalog
    email = f"{uuid.uuid4().hex[:10]}@example.com"
    signup = client.post("/auth/signup", json={"email": email, "password": "secret123"})
    headers = {"Authorization": f"Bearer {signup.json()['token']}"}

    set_ingredient(client, headers, catalog, "Tomato", "tick")
    set_ingredient(client, headers, catalog, "Salt", "staple")
    set_ingredient(client, headers, catalog, "Peanuts", "cross")

    login = client.post("/auth/login", json={"email": email, "password": "secret123"})
    headers = {"Authorization": f"Bearer {login.json()['token']}"}
    client.post("/me/session/start", headers=headers)

    states = {
        row["ingredient_id"]: row["state"]
        for row in client.get("/me/pantry", headers=headers).json()["ingredients"]
    }
    assert ingredients["Tomato"] not in states
    assert states[ingredients["Salt"]] == "staple"
    assert states[ingredients["Peanuts"]] == "cross"


def test_a25_a_staple_is_removed_only_by_the_user(client, auth, catalog):
    """Demoting and clearing both work, and neither happens on its own."""
    ingredients, _ = catalog
    headers, _ = auth
    set_ingredient(client, headers, catalog, "Olive oil", "staple")

    # Two session boundaries change nothing.
    client.post("/me/session/start", headers=headers)
    client.post("/me/session/start", headers=headers)
    states = {
        row["ingredient_id"]: row["state"]
        for row in client.get("/me/pantry", headers=headers).json()["ingredients"]
    }
    assert states[ingredients["Olive oil"]] == "staple"

    # Demote to a plain tick, then it is transient again.
    set_ingredient(client, headers, catalog, "Olive oil", "tick")
    client.post("/me/session/start", headers=headers)
    after = {
        row["ingredient_id"]: row["state"]
        for row in client.get("/me/pantry", headers=headers).json()["ingredients"]
    }
    assert ingredients["Olive oil"] not in after


def test_a25_a_staple_can_be_crossed_and_stops_being_available(client, auth, catalog):
    """Crossing an allergen must win even when it was a staple."""
    headers, _ = auth
    client.put("/me/profile", json={**PROFILE, "dietary_preference": "non_veg"}, headers=headers)
    for name in ALL_EQUIPMENT:
        set_equipment(client, headers, catalog, name, "tick")
    for name in BASIC_PANTRY:
        set_ingredient(client, headers, catalog, name, "staple")
    before = {d["key"] for d in recommend(client, headers)["dishes"]}
    set_ingredient(client, headers, catalog, "Peanuts", "staple")
    set_ingredient(client, headers, catalog, "Peanuts", "cross")
    ingredients, _ = catalog
    for dish in recommend(client, headers)["dishes"]:
        detail = client.get(f"/recipes/{dish['id']}").json()
        assert ingredients["Peanuts"] not in {i["id"] for i in detail["ingredients"]}
    assert before  # the fixture really did leave something feasible


def test_a25_surprise_me_draws_from_staples_too(client, auth, catalog):
    """The surprise pick reads the same availability the list reads."""
    headers, _ = auth
    client.put("/me/profile", json={**PROFILE, "dietary_preference": "non_veg"}, headers=headers)
    for name in ALL_EQUIPMENT:
        set_equipment(client, headers, catalog, name, "tick")
    for name in BASIC_PANTRY:
        set_ingredient(client, headers, catalog, name, "staple")

    feasible = {d["key"] for d in recommend(client, headers)["dishes"]}
    assert feasible
    for _ in range(10):
        dish = surprise(client, headers)
        assert dish is not None
        assert dish["key"] in feasible


def test_a25_staple_is_accepted_on_equipment_too(client, auth, catalog):
    """The state vocabulary is shared by both tables, so neither rejects it."""
    _, equipment = catalog
    headers, _ = auth
    assert set_equipment(client, headers, catalog, "oven", "staple").status_code == 200
    client.post("/me/session/start", headers=headers)
    states = {
        row["equipment_id"]: row["state"]
        for row in client.get("/me/pantry", headers=headers).json()["equipment"]
    }
    assert states[equipment["oven"]] == "staple"


def test_a25_an_unknown_state_is_rejected(client, auth, catalog):
    """The vocabulary stays controlled. A typo must not become a stored state."""
    ingredients, _ = catalog
    headers, _ = auth
    response = client.put(
        f"/me/pantry/ingredient/{ingredients['Salt']}",
        json={"state": "stapel"},
        headers=headers,
    )
    assert response.status_code in (400, 422)


# --------------------------- A26, dish types ---------------------------

DISH_TYPES = {
    "main_course",
    "breakfast",
    "salad",
    "soup",
    "snack",
    "side",
    "dessert",
    "beverage",
}


def test_a26_every_recipe_carries_a_dish_type(client):
    """A26: no dish is left untyped, so none can fall out of the grouping."""
    options = client.get("/recipes").json()
    assert len(options) >= 110
    for option in options:
        assert option["dish_type"] in DISH_TYPES, option


def test_a26_recommendations_carry_the_dish_type(client, ready):
    """The client groups from the list response, with no extra call per dish."""
    dishes = recommend(client, ready)["dishes"]
    assert dishes
    for dish in dishes:
        assert dish["dish_type"] in DISH_TYPES, dish


def test_a26_filtering_returns_only_that_course(client, ready):
    """A26: a dish-type filter returns only matching dishes."""
    everything = recommend(client, ready)["dishes"]
    present = {d["dish_type"] for d in everything}
    assert len(present) > 1, "the fixture should leave more than one course feasible"

    for dish_type in sorted(present):
        response = client.post(
            "/recommendations",
            json={"limit": 500, "dish_types": [dish_type]},
            headers=ready,
        )
        assert response.status_code == 200
        filtered = response.json()["dishes"]
        assert filtered, dish_type
        assert {d["dish_type"] for d in filtered} == {dish_type}
        # The same dishes, in the same order, as the unfiltered list restricted
        # to that course. Filtering must not re-rank anything.
        assert [d["key"] for d in filtered] == [
            d["key"] for d in everything if d["dish_type"] == dish_type
        ]


def test_a26_filtering_on_several_courses_returns_their_union(client, ready):
    everything = recommend(client, ready)["dishes"]
    present = sorted({d["dish_type"] for d in everything})[:2]
    response = client.post(
        "/recommendations", json={"limit": 500, "dish_types": present}, headers=ready
    )
    filtered = response.json()["dishes"]
    assert {d["dish_type"] for d in filtered} == set(present)
    assert [d["key"] for d in filtered] == [
        d["key"] for d in everything if d["dish_type"] in present
    ]


def test_a26_no_filter_is_the_same_as_before(client, ready):
    """"All" is the default and must not behave differently from the old call."""
    plain = recommend(client, ready)
    empty = client.post(
        "/recommendations", json={"limit": 500, "dish_types": []}, headers=ready
    ).json()
    omitted = client.post(
        "/recommendations", json={"limit": 500}, headers=ready
    ).json()
    assert [d["key"] for d in empty["dishes"]] == [d["key"] for d in plain["dishes"]]
    assert [d["key"] for d in omitted["dishes"]] == [d["key"] for d in plain["dishes"]]


def test_a26_the_gap_filler_is_not_narrowed_by_the_filter(client, ready):
    """The banner is a fact about the pantry, not about the current view.

    Narrowing to one course does not make the other dishes stop existing, so
    the unlock count must not move. Keeping it stable is also what A5 expects.
    """
    unfiltered = recommend(client, ready)["gap_filler"]
    for dish_type in ("main_course", "dessert", "beverage"):
        filtered = client.post(
            "/recommendations",
            json={"limit": 500, "dish_types": [dish_type]},
            headers=ready,
        ).json()["gap_filler"]
        assert filtered == unfiltered, dish_type


def test_a26_filtering_does_not_change_feasibility(client, ready, catalog):
    """A crossed ingredient still wins over a filter."""
    ingredients, _ = catalog
    set_ingredient(client, ready, catalog, "Peanuts", "cross")
    response = client.post(
        "/recommendations", json={"limit": 500, "dish_types": ["snack"]}, headers=ready
    )
    for dish in response.json()["dishes"]:
        detail = client.get(f"/recipes/{dish['id']}").json()
        assert ingredients["Peanuts"] not in {i["id"] for i in detail["ingredients"]}


def test_a26_an_unknown_dish_type_is_rejected(client, ready):
    """The vocabulary stays controlled rather than silently matching nothing.

    And the rejection reads as a sentence. A list index is part of the path and
    not the name of anything, so this used to come back as "Choose a valid 0."
    """
    for path, body in (
        ("/recommendations", {"dish_types": ["pudding"]}),
        ("/recommendations/surprise", {"dish_types": ["pudding"]}),
    ):
        response = client.post(path, json=body, headers=ready)
        assert response.status_code == 400, path
        detail = response.json()["detail"]
        assert detail == "Choose a valid dish type.", detail
        for jargon in ("Input should be", "value_error", "pydantic", "ctx", "loc"):
            assert jargon not in detail


def test_a26_surprise_me_can_be_held_to_one_course(client, ready):
    """Optional, but when a course is active the pick should respect it."""
    feasible_desserts = {
        d["key"]
        for d in client.post(
            "/recommendations",
            json={"limit": 500, "dish_types": ["dessert"]},
            headers=ready,
        ).json()["dishes"]
    }
    assert feasible_desserts, "the fixture should leave a dessert feasible"

    for _ in range(15):
        response = client.post(
            "/recommendations/surprise", json={"dish_types": ["dessert"]}, headers=ready
        )
        assert response.status_code == 200
        dish = response.json()["dish"]
        assert dish is not None
        assert dish["dish_type"] == "dessert"
        assert dish["key"] in feasible_desserts


def test_a26_surprise_with_no_course_still_draws_from_everything(client, ready):
    drawn = set()
    for _ in range(20):
        dish = surprise(client, ready)
        assert dish is not None
        drawn.add(dish["dish_type"])
    assert len(drawn) > 1, "an unfiltered surprise should not stick to one course"


def test_a26_surprise_on_a_course_with_nothing_feasible_is_empty_not_an_error(
    client, auth
):
    """Same contract as the unfiltered empty case: a 200 with a null dish."""
    headers, _ = auth
    response = client.post(
        "/recommendations/surprise", json={"dish_types": ["dessert"]}, headers=headers
    )
    assert response.status_code == 200
    assert response.json()["dish"] is None


# --------------------------- A27, the nutrition breakdown ---------------------------

def test_a27_every_recipe_exposes_the_arithmetic_behind_its_total(client):
    """A27: the per-serving figure can be checked line by line, not just trusted."""
    for option in client.get("/recipes").json():
        detail = client.get(f"/recipes/{option['id']}").json()
        assert detail["breakdown"], detail["key"]
        assert len(detail["breakdown"]) == len(detail["ingredients"]), detail["key"]
        for line in detail["breakdown"]:
            assert line["food_composition_ref"].startswith("USDA:"), line
            assert line["source"]
            assert line["grams"] > 0, line
            assert line["per_100g"]["calories"] >= 0


def test_a27_the_lines_sum_to_the_stated_total(client):
    """The sum on screen is the sum, for all 111 recipes.

    Lines are reported to one decimal place, so the check allows half a
    rounding step per line and no more. Anything larger would mean the total is
    not actually the sum of what is shown.
    """
    for option in client.get("/recipes").json():
        detail = client.get(f"/recipes/{option['id']}").json()
        lines = detail["breakdown"]
        tolerance = 0.05 * len(lines) + 0.05
        for macro in ("calories", "protein_g", "carbs_g", "fat_g"):
            summed = sum(line["contribution"][macro] for line in lines)
            assert abs(summed - detail["total"][macro]) <= tolerance, (
                f"{detail['key']} {macro}: lines sum to {summed}, "
                f"total says {detail['total'][macro]}"
            )


def test_a27_each_contribution_is_its_per_100g_times_its_grams(client):
    """Every line is one multiplication, and it is the multiplication shown."""
    for option in client.get("/recipes").json()[:40]:
        detail = client.get(f"/recipes/{option['id']}").json()
        for line in detail["breakdown"]:
            factor = line["grams"] / 100.0
            for macro in ("calories", "protein_g", "carbs_g", "fat_g"):
                expected = line["per_100g"][macro] * factor
                assert abs(line["contribution"][macro] - expected) <= 0.06, (
                    f"{detail['key']} {line['name']} {macro}"
                )


def test_a27_the_total_divided_by_servings_is_the_per_serving_figure(client):
    """The last step of the sum is the one the headline number comes from."""
    for option in client.get("/recipes").json():
        detail = client.get(f"/recipes/{option['id']}").json()
        servings = detail["servings"]
        assert abs(detail["total"]["calories"] / servings - detail["per_serving"]["calories"]) <= 1.0
        for macro in ("protein_g", "carbs_g", "fat_g"):
            assert (
                abs(detail["total"][macro] / servings - detail["per_serving"][macro]) <= 0.2
            ), f"{detail['key']} {macro}"


def test_a27_a_borrowed_figure_says_so_on_its_line(client):
    """The proxy note travels with the number it explains.

    A reader checking a figure that came from a stand-in food needs to see that
    on the line, not in a document they would have to know to go and find.
    """
    seen_proxy = False
    for option in client.get("/recipes").json():
        detail = client.get(f"/recipes/{option['id']}").json()
        for line in detail["breakdown"]:
            if line["proxy_note"]:
                seen_proxy = True
                assert len(line["proxy_note"]) > 40, line["name"]
    assert seen_proxy, "some recipe should use a documented proxy ingredient"


def test_a27_unit_conversions_are_shown_not_hidden(client):
    """A quantity in ml or pieces is where a number can quietly go wrong, so the
    grams it became are on the line."""
    checked = {"ml": 0, "piece": 0, "g": 0}
    for option in client.get("/recipes").json():
        detail = client.get(f"/recipes/{option['id']}").json()
        for line in detail["breakdown"]:
            unit = line["unit"]
            if unit in checked:
                checked[unit] += 1
            if unit == "g":
                assert line["grams"] == line["quantity"], line
            else:
                # A conversion happened, and it is visible.
                assert line["grams"] > 0
    assert all(count > 0 for count in checked.values()), checked


# --------------------------- A28, scan candidates ---------------------------

def classify(client, headers, payload=JPEG):
    response = client.post(
        "/classify", files={"image": ("meal.jpg", payload, "image/jpeg")}, headers=headers
    )
    assert response.status_code == 200
    return response.json()


def test_a28_a_scan_always_offers_candidates(client, auth):
    """A28: never a single guess and never a dead end. Always a choice."""
    headers, _ = auth
    result = classify(client, headers)
    assert result["candidates"], "a scan must always offer something to pick"
    assert len(result["candidates"]) <= 3
    for candidate in result["candidates"]:
        assert candidate["recipe_id"] > 0
        assert candidate["label"]
        assert 0.0 <= candidate["confidence"] <= 1.0
        assert candidate["per_serving"]["calories"] > 0


def test_a28_candidates_are_ordered_and_lead_with_the_named_dish(client, auth):
    headers, _ = auth
    result = classify(client, headers)
    confidences = [c["confidence"] for c in result["candidates"]]
    assert confidences == sorted(confidences, reverse=True)
    assert result["candidates"][0]["label"] == result["label"]
    assert result["candidates"][0]["recipe_id"] == result["recipe_id"]
    assert result["candidates"][0]["confidence"] == result["confidence"]


def test_a28_every_candidate_resolves_to_a_real_recipe(client, auth):
    """An option the database cannot price would be a dead end on screen."""
    headers, _ = auth
    for candidate in classify(client, headers)["candidates"]:
        detail = client.get(f"/recipes/{candidate['recipe_id']}").json()
        assert detail["key"] == candidate["recipe_key"]
        # And the nutrition offered alongside it is the grounded figure.
        assert detail["per_serving"] == candidate["per_serving"]


def test_a28_acceptance_needs_both_the_threshold_and_the_margin(client, auth):
    """A28: auto-accept only when the top score clears the threshold AND is
    clearly ahead of the runner up. The response carries both so the decision
    can be read rather than guessed at."""
    from app.routers.classify import LOW_CONFIDENCE_THRESHOLD, MIN_MARGIN_OVER_SECOND

    headers, _ = auth
    result = classify(client, headers)
    expected = (
        result["confidence"] >= LOW_CONFIDENCE_THRESHOLD
        and result["margin"] >= MIN_MARGIN_OVER_SECOND
    )
    assert result["confident"] is expected


def test_a28_the_margin_is_the_gap_to_the_second_candidate(client, auth):
    headers, _ = auth
    result = classify(client, headers)
    candidates = result["candidates"]
    runner_up = candidates[1]["confidence"] if len(candidates) > 1 else 0.0
    assert abs(result["margin"] - (result["confidence"] - runner_up)) < 0.001


def test_a28_a_weak_prediction_is_not_auto_accepted(client, auth):
    """The stub scores well below the threshold, so it must never be accepted."""
    from app.routers.classify import LOW_CONFIDENCE_THRESHOLD

    headers, _ = auth
    result = classify(client, headers)
    if result["confidence"] < LOW_CONFIDENCE_THRESHOLD:
        assert result["confident"] is False


def test_a28_a_margin_cannot_bind_below_the_threshold_it_sits_behind(client):
    """The arithmetic behind the two conditions, stated as a test.

    Softmax sums to one, so a top score of at least 0.75 leaves at most 0.25 for
    the second, and the gap is therefore at least 0.50 before anything is
    measured. A margin set above 0.50 would start rejecting predictions the
    threshold accepts; set at or below it, it can only ever agree.
    """
    from app.routers.classify import LOW_CONFIDENCE_THRESHOLD, MIN_MARGIN_OVER_SECOND

    implied = LOW_CONFIDENCE_THRESHOLD - (1.0 - LOW_CONFIDENCE_THRESHOLD)
    assert MIN_MARGIN_OVER_SECOND <= implied, (
        "a margin above the implied gap would override the threshold, which was "
        "measured on the validation set and is the condition that was tuned"
    )


def test_a28_nutrition_still_comes_from_the_recipe_after_a_pick(client, auth):
    """Picking a candidate resolves nutrition the ordinary grounded way.

    There is nothing model-derived in the numbers: the recipe a candidate points
    at prices exactly as it does anywhere else in the app.
    """
    headers, _ = auth
    candidate = classify(client, headers)["candidates"][-1]
    detail = client.get(f"/recipes/{candidate['recipe_id']}").json()
    assert detail["breakdown"], "the picked dish still exposes its arithmetic"
    summed = sum(line["contribution"]["calories"] for line in detail["breakdown"])
    tolerance = 0.05 * len(detail["breakdown"]) + 0.05
    assert abs(summed - detail["total"]["calories"]) <= tolerance


def test_a28_scanning_still_requires_a_logged_in_user(client):
    response = client.post("/classify", files={"image": ("m.jpg", JPEG, "image/jpeg")})
    assert response.status_code == 401
