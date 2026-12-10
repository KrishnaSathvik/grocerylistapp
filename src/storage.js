// Guarded localStorage access. Browsers can throw on any localStorage call
// (private mode, disabled storage, quota exceeded, sandboxed iframes), and the
// stored JSON may be corrupt or from an older version. Nothing here throws.
//
// No React imports: tested with node:test.

import { CATEGORIES } from "./data/categories.js";

// Merely reading window.localStorage can throw (e.g. SecurityError when site
// data is blocked), so the default storage is resolved inside the try.
function resolveStorage(storage) {
  return storage === undefined ? globalThis.localStorage : storage;
}

export function safeGetItem(key, storage) {
  try {
    const target = resolveStorage(storage);
    return target ? target.getItem(key) : null;
  } catch {
    return null;
  }
}

export function safeSetItem(key, value, storage) {
  try {
    const target = resolveStorage(storage);
    if (!target) return false;
    target.setItem(key, value);
    return true;
  } catch {
    return false;
  }
}

export function safeReadJSON(key, fallback, storage) {
  const raw = safeGetItem(key, storage);
  if (raw == null) return fallback;
  try {
    return JSON.parse(raw);
  } catch {
    return fallback;
  }
}

/**
 * Keep only well-formed list items; fix up optional fields. Entries without a
 * string `text` are dropped.
 */
export function sanitizeStoredItems(value) {
  if (!Array.isArray(value)) return [];
  const seen = new Set();
  const items = [];
  for (const raw of value) {
    if (!raw || typeof raw !== "object" || Array.isArray(raw)) continue;
    if (typeof raw.text !== "string") continue;
    let id = typeof raw.id === "number" || typeof raw.id === "string" ? raw.id : null;
    if (id === null || seen.has(id)) id = Date.now() + Math.random();
    seen.add(id);
    items.push({
      ...raw,
      id,
      text: raw.text,
      qty: Number.isInteger(raw.qty) && raw.qty >= 1 ? raw.qty : 1,
      category: typeof raw.category === "string" && Object.prototype.hasOwnProperty.call(CATEGORIES, raw.category) ? raw.category : "misc",
      checked: Boolean(raw.checked),
      store: typeof raw.store === "string" && raw.store ? raw.store : null,
      icon: typeof raw.icon === "string" ? raw.icon : null,
    });
  }
  return items;
}

/** Custom stores map: { key: { label, domain? } }. Invalid entries are dropped. */
export function sanitizeStoredStores(value) {
  if (!value || typeof value !== "object" || Array.isArray(value)) return {};
  const out = {};
  for (const [key, store] of Object.entries(value)) {
    if (store && typeof store === "object" && typeof store.label === "string") out[key] = store;
  }
  return out;
}
