"""Resolve every catalog ingredient to a USDA SR Legacy food and pin the result.

Reads  data/ingredients.csv  (the controlled vocabulary, with a search query per row)
Reads  data/raw/usda_index.json  (built by build_usda_index.py from the USDA bulk file)
Writes data/nutrition_composition.csv  (committed, so seeding needs no network)

Matching rule: every pipe-separated term of the query must appear in the USDA
description, and among the matches the shortest description wins. SR Legacy
descriptions grow as they get more specific, so the shortest full match is the
plainest form of the food.

Seven ingredients have no USDA entry of their own and use a documented proxy
food instead. Those rows carry the reason in the proxy_note column so the
substitution stays visible rather than silent. No value here is invented, every
number comes from a real USDA row (NFR-1).
"""

import csv
import json
import pathlib
import sys

INDEX = pathlib.Path("data/raw/usda_index.json")
CATALOG = pathlib.Path("data/ingredients.csv")
OUT = pathlib.Path("data/nutrition_composition.csv")

FIELDS = [
    "name",
    "category",
    "dietary_category",
    "food_composition_ref",
    "usda_description",
    "calories",
    "protein_g",
    "carbs_g",
    "fat_g",
    "source",
    "grams_per_piece",
    "density_g_per_ml",
    "proxy_note",
]


def best_match(index: dict, query: str):
    terms = [t.strip().lower() for t in query.split("|") if t.strip()]
    if not terms:
        return None
    hits = [
        (len(row["description"]), fid, row)
        for fid, row in index.items()
        if all(t in row["description"].lower() for t in terms)
    ]
    if not hits:
        return None
    hits.sort()
    return hits[0][1], hits[0][2]


def main() -> int:
    index = json.loads(INDEX.read_text())
    out_rows = []
    unresolved = []

    for row in csv.DictReader(CATALOG.open()):
        match = best_match(index, row["usda_query"])
        if match is None:
            unresolved.append(row["name"])
            continue
        fdc_id, data = match
        out_rows.append(
            {
                "name": row["name"],
                "category": row["category"],
                "dietary_category": row["dietary_category"],
                "food_composition_ref": f"USDA:{fdc_id}",
                "usda_description": data["description"],
                "calories": round(data["calories"], 2),
                "protein_g": round(data["protein_g"], 2),
                "carbs_g": round(data["carbs_g"], 2),
                "fat_g": round(data["fat_g"], 2),
                "source": "USDA SR Legacy 2018-04",
                "grams_per_piece": row["grams_per_piece"],
                "density_g_per_ml": row["density_g_per_ml"],
                "proxy_note": row["proxy_note"],
            }
        )

    if unresolved:
        print(f"ERROR: {len(unresolved)} unresolved: {unresolved}", file=sys.stderr)
        return 1

    with OUT.open("w", newline="") as fh:
        writer = csv.DictWriter(fh, fieldnames=FIELDS)
        writer.writeheader()
        writer.writerows(out_rows)

    proxies = sum(1 for r in out_rows if r["proxy_note"])
    print(f"wrote {len(out_rows)} rows to {OUT} ({proxies} documented proxies)")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
