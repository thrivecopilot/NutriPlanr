# Review candidate: lemon tomato chickpea cups

**UNREVIEWED. Do not serve this candidate from the app.** These files are outside the app source and resources. They document one original recipe and ingredient arithmetic for [#8](https://github.com/thrivecopilot/NutriPlanr/issues/8), not a released catalog, dietary certification, or price estimate.

## Verify without a network

From this directory, run `python3 verify.py` and `python3 -m unittest -v` (Python 3, standard library). The CSV is a 21-row projection: three records × seven nutrients, each per **100 g edible food** in the named state. Source nutrient IDs distinguish kcal from kJ, and sodium mg from other nutrients in g. Missing source amounts are rejected, not set to zero. The JSON gives the edible batch weights and independently specified expected batch and per-serving values; the verifier uses decimal arithmetic without intermediate rounding.

**Reproduce from the official data.** U.S. Department of Agriculture, Agricultural Research Service, Beltsville Human Nutrition Research Center, [FoodData Central](https://fdc.nal.usda.gov/), SR Legacy, final April 2018 release (FDC records published 2019-04-01), accessed 2026-12-30. USDA publishes these data under [CC0 1.0](https://creativecommons.org/publicdomain/zero/1.0/). Recipe text is original to this change, not USDA's. From the [download list](https://fdc.nal.usda.gov/download-datasets/), select **SR Legacy → April 2018 (JSON)**:

```sh
curl -fL 'https://fdc.nal.usda.gov/fdc-datasets/FoodData_Central_sr_legacy_food_json_2018-04.zip' -o /tmp/fdc-sr-2018.zip
python3 verify.py --archive /tmp/fdc-sr-2018.zip
```

The verifier pins the archive SHA-256 and checks **every CSV cell** against the original, including the FDC description, ID, nutrient identity, unit and value. It does not fetch anything. Whole tomatoes, whole lemons and sealed cans are purchase forms, not nutrition weights. The display reports how much edible ingredient a buyer needs; it does not estimate gross weights, pack counts or cost. Do not substitute dry, rinsed or differently salted chickpeas under the same source key.

## Before release

- Weigh edible ingredients and the finished, mixed batch. The proposed inputs total 380 g; this is **not** a measured output. Two equal portions assume no discarded food or liquid. Record measured yield, actual portion weights and changes.
- Check each FDC record against the preparation and selected products. FDC data are representative values; a particular can or prepared dish may differ. Independently verify nutrient calculations and preparation/shopping amounts. Document reviewer and review date.
- Review ingredients, supplier labels, preparation and cross-contact separately before making dietary, allergen or certification claims. No such claims are approved. The recipe is not a complete day's plan. Do not infer suitability for health conditions.
- Product review and a separate change are required before publishing any catalog. This directory is not a Release data provider.
