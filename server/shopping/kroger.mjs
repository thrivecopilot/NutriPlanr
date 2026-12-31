// Development contract only. The injected transport must be a mock.
// Do not wire fetch or a live URL until the developer portal contract,
// user consent, secure auth, store context and durable ledger are approved.
const API = 'https://api.kroger.com/v1';
const exact = (o, keys) => o && typeof o === 'object' && !Array.isArray(o) &&
  Object.keys(o).sort().join('|') === [...keys].sort().join('|');
const storeID = s => typeof s === 'string' && /^\d{8}$/.test(s);
const upc = s => typeof s === 'string' && /^(?:\d{12,14})$/.test(s);
const name = s => typeof s === 'string' && s.trim() === s && !!s &&
  Buffer.byteLength(s) <= 120 && !/[\p{C}\p{Zl}\p{Zp}]/u.test(s);
export function locationsRequest(zip) {
  if (typeof zip !== 'string' || !/^\d{5}$/.test(zip)) throw Error('Select a valid ZIP');
  const url = new URL(API + '/locations');
  url.searchParams.set('filter.zipCode.near', zip);
  url.searchParams.set('filter.limit', '20');
  return { method: 'GET', url: url.href };
}
export function productsRequest(location, term) {
  if (!storeID(location) || !name(term)) throw Error('Select a store and reviewed shopping name');
  const url = new URL(API + '/products');
  url.searchParams.set('filter.locationId', location);
  url.searchParams.set('filter.term', term);
  url.searchParams.set('filter.limit', '20');
  return { method: 'GET', url: url.href };
}
// A provider lookup must retain store and availability in server-side evidence.
// No cart request is built from raw shopping names or ingredient quantities.
export function reviewCart(review, evidence) {
  if (!exact(review, ['locationId','items']) || !storeID(review.locationId) ||
      !Array.isArray(review.items) || !review.items.length || review.items.length > 100 ||
      !Array.isArray(evidence)) throw Error('Invalid reviewed cart');
  const used = new Set();
  const items = review.items.map(item => {
    if (!exact(item, ['upc','quantity']) || !upc(item.upc) ||
        !Number.isSafeInteger(item.quantity) || item.quantity < 1 || item.quantity > 999 ||
        used.has(item.upc)) throw Error('Explicit unique UPC and pack count required');
    used.add(item.upc);
    const matches = evidence.filter(p => p.locationId === review.locationId && p.upc === item.upc);
    if (matches.length !== 1 || matches[0].available !== true) throw Error('Match unresolved or unavailable at selected store');
    return { upc: item.upc, quantity: item.quantity };
  });
  // Cart endpoint itself does not carry a location. Never infer the account's
  // store from the product search; require independently checked store context.
  return { locationId: review.locationId, items };
}
// This helper is strictly a simulated authenticated server flow. Caller must
// implement a durable atomic ledger keyed by authenticated account+operation ID.
// The demo refuses untrusted sessions and any transport except injected mock.
// An uncertain outcome is never auto-retried. No cart read promised.
export async function simulateAdd(review, evidence, { session, confirmed, operationId, ledger, mockTransport }) {
  if (confirmed !== true || !session || session.kind !== 'synthetic-authorized-customer' ||
      !storeID(session.cartLocationId) || session.cartLocationId !== review.locationId ||
      typeof operationId !== 'string' || !/^[A-Za-z0-9_-]{16,80}$/.test(operationId) ||
      typeof ledger?.claim !== 'function' || typeof ledger?.finish !== 'function' ||
      typeof mockTransport !== 'function') throw Error('Verified demo customer, store, operation and confirmation required');
  const cart = reviewCart(review, evidence);
  const body = { items: cart.items };
  // Claim atomically before attempting an additive mutation. Ledger is scoped
  // by the authenticated session outside this module; do not accept user IDs.
  const claimed = await ledger.claim(operationId, JSON.stringify(cart));
  if (!claimed) return { status: 'already-attempted' };
  let status = 'uncertain-check-cart';
  try {
    const response = await mockTransport({method:'PUT',url:API+'/cart/add',body});
    if (response?.status === 204) status = 'simulated-added';
    // Even a non-204 result is not assumed to be safe to replay. The actual
    // provider contract and definitive rejection categories require validation.
  } catch {
    // Network loss or timeout: the mutation might already have happened.
  }
  await ledger.finish(operationId, status);
  return {status};
}
