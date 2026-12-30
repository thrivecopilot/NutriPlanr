from pathlib import Path
import csv
import hashlib
import json
from decimal import Decimal
from zipfile import ZipFile
import argparse

HERE = Path(__file__).resolve().parent
ARCHIVE_SHA = "0fe8ae486a2c8eb42cb96413f058deb51863a46c8fb8eeb4b1fb45006dd338ef"
MEMBER = "FoodData_Central_sr_legacy_food_json_2018-04.json"
STATES = {
    167747: "raw lemon juice",
    170457: "ripe red tomato, raw edible portion",
    173800: "canned chickpeas, drained solids, not rinsed",
}
FOODS = set(STATES)
UNITS = {1003: "g", 1004: "g", 1005: "g", 1008: "kcal", 1079: "g", 1093: "mg", 2000: "g"}
COLS = ["fdc_id", "description", "nutrient_id", "nutrient", "unit", "per_100g"]


def source_rows(path):
    if hashlib.sha256(path.read_bytes()).hexdigest() != ARCHIVE_SHA:
        raise ValueError("Wrong source archive: do not substitute another vintage")
    rows = []
    # This exact SHA-pinned JSON archive has one food object per line.
    decoder = json.JSONDecoder(parse_float=Decimal)
    with ZipFile(path) as z, z.open(MEMBER) as f:
        for line in f:
            if not line.startswith(b'{"foodClass"'):
                continue
            food, _ = decoder.raw_decode(line.decode())
            if food["fdcId"] not in FOODS:
                continue
            for entry in food["foodNutrients"]:
                n = entry["nutrient"]
                if n["id"] in UNITS:
                    rows.append(dict(zip(COLS, map(str, (food["fdcId"], food["description"],
                        n["id"], n["name"], n["unitName"], entry["amount"])))))
    return sorted(rows, key=lambda r: (int(r["fdc_id"]), int(r["nutrient_id"])))


def nutrient_map(rows):
    values = {}
    for r in rows:
        food, nutrient = int(r["fdc_id"]), int(r["nutrient_id"])
        key = food, nutrient
        value = Decimal(r["per_100g"])
        if (key in values or r["unit"] != UNITS.get(nutrient)
                or not value.is_finite() or value < 0):
            raise ValueError(f"Duplicate, invalid value, or wrong unit: {key}")
        values[key] = value
    if set(values) != {(f, n) for f in FOODS for n in UNITS}:
        raise ValueError("Missing or unexpected source entry (missing is not zero)")
    return values


def totals(recipe, rows):
    values = nutrient_map(rows)
    batch = {n: Decimal(0) for n in UNITS}
    for line in recipe["lines"]:
        food, weight = line["fdc_id"], Decimal(line["edible_g"])
        if line["required_state"] != STATES.get(food):
            raise ValueError("Preparation state does not match the selected USDA record")
        if not weight.is_finite() or weight <= 0:
            raise ValueError("Invalid edible weight")
        for n in batch:
            batch[n] += weight * values[food, n] / 100
    if type(recipe["servings"]) is not int or recipe["servings"] < 1:
        raise ValueError("Invalid number of portions")
    return batch, {n: value / recipe["servings"] for n, value in batch.items()}


def shopping_needs(lines):
    # Aggregate edible needs in the recorded state. No yield factor or pack-size guess.
    result = {}
    for line in lines:
        key = line["fdc_id"], line["required_state"]
        result[key] = result.get(key, Decimal(0)) + Decimal(line["edible_g"])
    return result


def main():
    parser = argparse.ArgumentParser(description="Verify the unreviewed catalog candidate offline.")
    parser.add_argument("--archive", type=Path, help="Also compare every CSV cell to the pinned USDA ZIP")
    args = parser.parse_args()
    with (HERE / "fdc-subset.csv").open(newline="") as f:
        rows = list(csv.DictReader(f))
    if args.archive and source_rows(args.archive) != rows:
        raise ValueError("Local CSV differs from the pinned USDA record")
    recipe = json.loads((HERE / "candidate.json").read_text())
    if recipe["review_status"] != "UNREVIEWED":
        raise ValueError("This review-only example must not be marked approved")
    batch, portion = totals(recipe, rows)
    for name, actual in (("batch", batch), ("per_serving", portion)):
        expected = {int(k): Decimal(v) for k, v in recipe["expected"][name].items()}
        if actual != expected:
            raise ValueError(f"{name} mismatch: {actual}")
    for (food, state), grams in shopping_needs(recipe["lines"]).items():
        print(f"Need {grams} g, {state} (FDC {food}); purchase amount not inferred.")
    print("Verified 21 nutrient records and seven batch/per-serving totals; UNREVIEWED.")


if __name__ == "__main__":
    main()
