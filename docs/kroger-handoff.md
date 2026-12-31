# Kroger / Ralphs development handoff

The Debug-only offline flow is available from Shopping preview on either a reviewed recipe or a saved sample week. Explicitly choose an invented demo store, resolve or skip every item, choose a synthetic product, enter a separate pack count, and review the simulated addition. Store changes invalidate selections; unavailable and unresolved matches cannot proceed. No real inventory, actual UPCs, prices, accounts, location access, requests or checkout. Release has no demo action. Instacart and text sharing remain separate.

## Provider contract and limitations

Kroger's [official public collection](https://www.postman.com/kroger/the-kroger-co-s-public-workspace/collection/ki6utqb/kroger-public-apis) documents self-service account/application registration and OAuth authorization-code for the customer's cart. [Product search](https://www.postman.com/kroger/the-kroger-co-s-public-workspace/request/cx3ttq9/product-list) uses a location ID for store-specific results. [Kroger's official knowledge-check examples](https://www.postman.com/kroger/the-kroger-co-s-public-workspace/documentation/qg005u4/kroger-knowledge-check-answers?entity=request-4826685-6d4131a3-139c-4b93-9221-ea3e5e2ad28b) show GET /v1/locations with filter.zipCode.near, and GET /v1/products with filter.term and filter.locationId. Do not derive availability just from a search hit or price.

The development module models the expected public PUT /v1/cart/add body with UPC and integer quantity; it deliberately uses injected synthetic transport only. The full public reference at [developer portal](https://developer.kroger.com/reference/) was not readable in public search, and the public collection available via search did not expose the cart request schema. The exact cart method/body, success/rejection semantics, expected UPC length (current adapter 12–14 digits, leading zeros preserved), scopes (expected cart.basic:write and product.compact), grant/client requirements, redirect URI and PKCE support, public endpoint quotas and terms must be confirmed in the registered portal before replacing mocks. Do not substitute the separate Partner carts API. Store-specific matching and customer's actual current cart store must both be verified independently.

## Activation gate: #36

1. Register an approved developer app privately; agree on secure backend host. Store OAuth client secret and customer tokens only server side; do not put secrets in iOS, GitHub, chat or the static website. Confirm registered redirect and OAuth authorization code flow/state/PKCE with provider.
2. Explicit user authorization before store/product lookup, send only selected ZIP/store and reviewed names, no profile, dietary tags/conditions, recipe URL, creator, or health information; verify catalog freshness and stock and show unresolved options.
3. Verify exact cart store context and user-approved SKU/count snapshot. The demo cart body excludes store because the expected public cart endpoint does not document a location field in accessible sources. Do not send live until this is verified.
4. Durable atomic per-customer operation ledger and bounded timeouts before add; repeated operation IDs cannot call again. After an ambiguous response, instruct shopper to inspect the cart before approving a fresh operation; no blind retries or automatic substitution. Verify actual failure codes, quotas and retry contract. No checkout.
5. Run user-approved real store and product matching and cart addition with permitted test account, no purchases; production readiness separate.

Run mocked tests with node --test server/shopping/kroger.test.mjs. No network is used. The server module is not a deployed endpoint and does not exchange OAuth credentials or perform actual cart writes.
