"""Reduce the USDA SR Legacy bulk JSON to a compact per-100g index.

Input:  data/raw/FoodData_Central_sr_legacy_food_json_2018-04.json (regenerable, git-ignored)
Output: data/raw/usda_index.json  {fdcId: {"description":..., "calories":..., "protein_g":..., "carbs_g":..., "fat_g":...}}

SR Legacy reports every nutrient per 100 g of the edible portion, so no scaling is
needed here. Run once, then data/scripts/fetch_composition.py picks the rows the
catalog actually references.
"""

import json
import pathlib

RAW = pathlib.Path("data/raw/FoodData_Central_sr_legacy_food_json_2018-04.json")
OUT = pathlib.Path("data/raw/usda_index.json")

# USDA nutrient numbers. 208 is kcal energy, 268 is the kJ duplicate we ignore.
NUTRIENT_NUMBERS = {
    "208": "calories",
    "203": "protein_g",
    "205": "carbs_g",
    "204": "fat_g",
}


def main() -> None:
    payload = json.loads(RAW.read_text())
    foods = payload["SRLegacyFoods"]
    index = {}
    for food in foods:
        row = {"description": food["description"]}
        for entry in food.get("foodNutrients", []):
            number = entry.get("nutrient", {}).get("number")
            key = NUTRIENT_NUMBERS.get(number)
            if key is not None and entry.get("amount") is not None:
                row[key] = float(entry["amount"])
        if all(k in row for k in NUTRIENT_NUMBERS.values()):
            index[str(food["fdcId"])] = row
    OUT.write_text(json.dumps(index))
    print(f"indexed {len(index)} foods with complete macros out of {len(foods)}")


if __name__ == "__main__":
    main()
