// Server-side development adapter only. No public HTTP endpoint, app-side
// key, production host or automatic checkout. The caller must have presented
// the exact reviewed names and purchase amounts before requesting a link.
const developmentAPI = 'https://connect.dev.instacart.tools/idp/v1/products/products_link';
const exactKeys = (obj, keys) => obj !== null && typeof obj === 'object'
  && !Array.isArray(obj) && Object.keys(obj).sort().join('|') === [...keys].sort().join('|');

export function buildDevelopmentList(review) {
  if (!exactKeys(review, ['version', 'source', 'items']) || review.version !== 1
      || !['sample', 'recipe'].includes(review.source) || !Array.isArray(review.items)
      || review.items.length < 1 || review.items.length > 100) throw Error('Invalid shopping review');
  const seen = new Set();
  const line_items = Array.from(review.items, item => {
    if (!exactKeys(item, ['name', 'amount']) || typeof item.name !== 'string'
        || !item.name.trim() || item.name !== item.name.trim() || Buffer.byteLength(item.name) > 120
        || /[\p{C}\p{Zl}\p{Zp}]/u.test(item.name)) throw Error('Invalid reviewed item');
    const key = item.name.replace(/\s+/gu, ' ').toLowerCase();
    if (seen.has(key)) throw Error('Duplicate shopping names');
    seen.add(key);
    // Without these fields the provider defaults to ONE EACH. Refuse a silent
    // purchase-quantity guess; incomplete lists are local text exports only.
    const a = item.amount;
    if (!exactKeys(a, ['quantity', 'unit']) || !Number.isSafeInteger(a.quantity)
        || a.quantity < 1 || a.quantity > 999 || !['each', 'package'].includes(a.unit)) {
      throw Error('Explicit purchase count and unit required');
    }
    return { name: item.name, quantity: a.quantity, unit: a.unit };
  });
  return { title: review.source === 'sample' ? 'NutriPlanr sample shopping list' : 'NutriPlanr shopping list',
    link_type: 'shopping_list', expires_in: 1, line_items };
}

// Narrow transport boundary for an authenticated development backend; this
// repository has no deployed backend and the iPhone never calls this module.
export async function createDevelopmentList(review, { apiKey, confirmed, transport }) {
  if (confirmed !== true) throw Error('Confirmation required');
  const payload = buildDevelopmentList(review);
  if (typeof apiKey !== 'string' || !apiKey.trim() || typeof transport !== 'function') {
    throw Error('Development provider unavailable');
  }
  const response = await transport(developmentAPI, {
    method: 'POST', redirect: 'error', signal: AbortSignal.timeout(10000),
    headers: { Accept: 'application/json', 'Content-Type': 'application/json', Authorization: 'Bearer ' + apiKey },
    body: JSON.stringify(payload)
  });
  if (!response.ok) throw Error('Development shopping link unavailable');
  const result = await response.json();
  let url;
  try { url = new URL(result.products_link_url); } catch { throw Error('Invalid shopping link'); }
  // Use only Instacart's own https marketplace domain or development host.
  if (url.protocol !== 'https:' || url.username || url.password || url.port
      || !['www.instacart.com', 'instacart.com', 'www.instacart.ca', 'instacart.ca', 'customers.dev.instacart.tools'].includes(url.hostname)) {
    throw Error('Unrecognized shopping link');
  }
  return url.href;
}
