import copy
import csv
import json
import unittest
from decimal import Decimal

from verify import HERE, nutrient_map, shopping_needs, totals


class CandidateTests(unittest.TestCase):
    def setUp(self):
        self.recipe = json.loads((HERE / "candidate.json").read_text())
        with (HERE / "fdc-subset.csv").open(newline="") as f:
            self.rows = list(csv.DictReader(f))

    def test_portion_uses_edible_weights_and_two_servings(self):
        batch, portion = totals(self.recipe, self.rows)
        self.assertEqual(batch[1008], Decimal("311.2"))
        self.assertEqual(portion[1093], Decimal("250.1"))  # mg, not grams
        self.assertEqual({n: v * 2 for n, v in portion.items()}, batch)

    def test_missing_is_not_zero(self):
        with self.assertRaises(ValueError):
            nutrient_map(self.rows[1:])

    def test_wrong_unit_and_duplicate_rejected(self):
        for rows in (self.rows + [self.rows[0]], [dict(self.rows[0], unit="mg")] + self.rows[1:]):
            with self.assertRaises(ValueError):
                nutrient_map(rows)

    def test_shopping_preserves_preparation_state(self):
        a = self.recipe["lines"][0]
        b = dict(a, required_state="dry chickpeas", edible_g="20")  # synthetic mismatch; must not merge
        quantities = shopping_needs([a, a, b])
        self.assertEqual(quantities[(a["fdc_id"], a["required_state"])], Decimal("400"))
        self.assertEqual(quantities[(b["fdc_id"], b["required_state"])], Decimal("20"))
        self.assertTrue(all(line["as_purchased_g"] is None for line in self.recipe["lines"]))

    def test_changed_state_cannot_use_drained_nutrition(self):
        self.recipe["lines"][0]["required_state"] = "dry chickpeas"
        with self.assertRaisesRegex(ValueError, "Preparation state"):
            totals(self.recipe, self.rows)

    def test_reject_nonpositive_portions_or_weight(self):
        for change in ("weight", "servings"):
            recipe = copy.deepcopy(self.recipe)
            if change == "weight":
                recipe["lines"][0]["edible_g"] = "0"
            else:
                recipe["servings"] = 0
            with self.assertRaises(ValueError):
                totals(recipe, self.rows)
