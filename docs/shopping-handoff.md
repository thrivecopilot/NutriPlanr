# Shopping review and Instacart development handoff

**What works:** From a saved Debug sample week, open Grocery list → Review shopping list. Include only what you need, change the item name to the product you want to search for, and optionally enter a whole purchase count (each or package). Recipe grams/state/notes are context, not shopping quantities. Review the exact outgoing text; Share selected list opens the system share sheet, not a checkout. Cancel or edit without altering the plan. The app does not contact a retailer.

**Integration boundary:** The reviewed draft encodes only version, source label, and selected items. Two rows with the same shopping name require explicit disambiguation, not guessing or adding duplicate packs. Blank counts are valid for text share and explicitly say “amount not set.” The server-side development adapter rejects missing amounts: Instacart otherwise defaults to one each. It accepts only the finite allowlist for this first slice (user-entered integer each/package counts); it does not infer equivalents from mass or choose products. The provider may return suggestions, not the right product for a dietary restriction. The shopper chooses the store, checks product labels and quantities, and adds products to their own cart.

There is no iOS key, backend route, running service or publicly callable client. The exported server function takes an injected transport and never runs during import. Its only target is the development endpoint. Test with Node 20+:

    node --test server/shopping/instacart.test.mjs

**Next:** [#29](https://github.com/thrivecopilot/NutriPlanr/issues/29) owns the backend, consent, caching, approved link hosts, real development credentials, synthetic end-to-end check, and separate production approval. Never provide API keys in GitHub, chat, the app bundle or the static website. No checkout, inventory, price, affiliate or delivery guarantee is made here.

Sources: [shopping list page](https://docs.instacart.com/developer_platform_api/guide/concepts/shopping_list/), [request/quantity defaults](https://docs.instacart.com/developer_platform_api/api/products/create_shopping_list_page/), [keys](https://docs.instacart.com/developer_platform_api/get_started/api-keys), [production approval](https://docs.instacart.com/developer_platform_api/guide/concepts/launch_activities/approval_process/).

## Personal recipe drafts

From Recipes, save a post, open its saved draft and enter one ingredient per line. Save edits and reopen the draft, then choose Review shopping list. Select individual lines, or add a new shopping item. Original ingredient/recipe amounts remain local context. A simple quantity-led line may suggest an editable food name; unclear lines require a manual name. Confirm the shopping product and purchase form. Counts and units are not preselected for personal drafts. No yield is known; there is no automatic portion scaling, cooked-to-raw conversion, package inference, or dietary/product matching.

This uses the same local shopping review and exact-text share sheet as the sample week. Blank purchase counts are explicitly unknown and only eligible for text share, not a provider request. Leaving review never writes to the recipe or weekly plan. The released app may use this personal, local workflow independently of the Debug-only sample catalog. It does not promote recipes into that catalog.

The development adapter accepts a generic source label "recipe", but passes only final approved shopping names and explicit whole each/package counts to the mockable development transport. No recipe URL, folder, title, notes, original lines, profile ID, health data, prices or nutrient data are automatically passed. No new deployed endpoint, app binding or provider access is introduced. #29 remains the separate authorization gate.
