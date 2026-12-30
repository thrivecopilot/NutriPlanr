# Recipe catalog
`try DevelopmentRecipeCatalog.load()` returns an ordered, offline catalog for Debug builds
and tests. Do not use these synthetic values, dietary tags, or example recipe descriptions
as nutrition guidance. The fixture provider is compiled out of Release. No production
data provider or network service is wired up.

- Keep the recipe UUID when a saved plan references it. An ingredient UUID identifies one
  ingredient across recipes; each line also has a separate UUID. New user-created items
  receive a UUID when initialized, not when decoded. Malformed or missing IDs fail decoding.
- Ingredient quantities are for the **whole recipe**, not one portion. This catalog accepts
  mass units only (g, kg, oz by weight, lb); converting cups or pieces requires a verified
  ingredient-specific weight. Ingredient nutrition is per 100 g in its stated preparation state.
  Recipe nutrition is per serving: energy in kcal, sodium in mg, all other nutrients in g.
  Example: 300 g cooked grain + 300 g cooked beans yields two portions in the first fixture.
  Its synthetic batch has 780 kcal; the stored per-serving value is 390 kcal.
- Load saved catalogs by decoding `RecipeCatalog`, not a raw recipe array: it validates
  identity conflicts, quantities, servings, units and nutrition before exposing recipes.

## Release data is a separate deliverable
Obtain rights to distribute the recipes and nutrition data. Record source/license,
source ingredient key, preparation state, units, yields, dataset version, and
review date. Verify weights and per-serving totals, and separately review dietary and allergen
tags before enabling a production catalog. Keep persistent IDs independent of titles
and source order; explicitly migrate changed identities and incompatible units.

## Internal grocery preview
The grocery list reads the displayed saved week. For each selected recipe, multiply its
whole-batch ingredient weights by planned portions divided by batch servings. Repeated
uses of the same ingredient ID, preparation state and line note add together in grams.
Cooked and dry ingredients have distinct identities; a reused ID with conflicting
metadata fails catalog validation. If prep state is missing, keep separate recipe
lines separate, even if the names match. Never infer a state from a display name.

These are recipe preparation amounts. A verified shopping amount needs a
documented purchase form and conversion/yield; even a known cooked weight is not
evidence of the raw weight to buy. Neither purchase conversions nor prices are
available in this preview. No grocery list or sample recipe data is exposed in Release.
