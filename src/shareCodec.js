// Share-link codec shared by the web app (and tested with node:test).
//
// Wire contract (must match the iOS app):
//   New links: https://smartgrocerylists.app/app#import=<standard base64 of UTF-8 JSON>
//   The fragment never reaches server logs. The payload is NOT percent-encoded.
//
//   Payload: JSON array (1–50) of slim objects:
//     t  item name (required)
//     q  integer quantity (> 1 only)
//     c  category id
//     s  store id
//     k  1 when checked
//     u  quantity text such as "500 g" (sent by iOS; the web encoder never emits it)
//
// The decoder is deliberately lenient about transport (query or fragment,
// percent-encoded or raw, base64 or base64url, '+' turned into ' ' by
// URLSearchParams) and strict about content.
//
// This module must stay free of React/JSX imports so node can test it.

import { CATEGORIES } from "./data/categories.js";

export const SHARE_BASE_URL = "https://smartgrocerylists.app/app";
export const MAX_LINK_ITEMS = 50;
export const MAX_ITEM_TEXT = 200;
export const MAX_QTY = 9999;
export const MAX_UNIT_TEXT = 40;

const IDENTIFIER_PATTERN = /^[A-Za-z0-9_-]{1,64}$/;
const SHARE_ID_PATTERN = /^[A-Za-z0-9]{6,12}$/;

let idCounter = 0;
function newItemId() {
  idCounter = (idCounter + 1) % 1_000_000;
  return Date.now() + Math.random() + idCounter / 1_000_000_000;
}

// ---------------------------------------------------------------------------
// Base64 helpers (UTF-8 safe, no deprecated escape/unescape)
// ---------------------------------------------------------------------------

function utf8ToBase64(text) {
  const bytes = new TextEncoder().encode(text);
  let binary = "";
  for (let i = 0; i < bytes.length; i += 1) binary += String.fromCharCode(bytes[i]);
  return btoa(binary);
}

function base64ToUtf8(b64) {
  const binary = atob(b64);
  const bytes = new Uint8Array(binary.length);
  for (let i = 0; i < binary.length; i += 1) bytes[i] = binary.charCodeAt(i);
  return new TextDecoder("utf-8", { fatal: true }).decode(bytes);
}

/**
 * Normalize whatever arrived in the link back into standard, padded base64.
 */
export function normalizeBase64(raw) {
  let value = String(raw ?? "").trim();
  if (value.includes("%")) {
    try {
      value = decodeURIComponent(value);
    } catch {
      // leave as-is; atob below will reject it if it is really broken
    }
  }
  value = value
    .replace(/ /g, "+") // URLSearchParams turns '+' into ' '
    .replace(/-/g, "+") // base64url
    .replace(/_/g, "/")
    .replace(/=+$/, "");
  const remainder = value.length % 4;
  if (remainder === 1) return null; // impossible length for base64
  if (remainder) value += "=".repeat(4 - remainder);
  return value;
}

// ---------------------------------------------------------------------------
// Encoding
// ---------------------------------------------------------------------------

export function encodeList(items) {
  if (!Array.isArray(items) || items.length === 0 || items.length > MAX_LINK_ITEMS) return null;
  const slim = items.map(({ text, qty, category, checked, store }) => {
    const o = { t: text };
    if (qty > 1) o.q = qty;
    if (category && category !== "misc") o.c = category;
    if (checked) o.k = 1;
    if (store) o.s = store;
    return o;
  });
  return utf8ToBase64(JSON.stringify(slim));
}

export function buildShareURL(items) {
  const encoded = encodeList(items);
  if (!encoded) return null;
  return `${SHARE_BASE_URL}#import=${encoded}`;
}

// ---------------------------------------------------------------------------
// Validation / normalization of decoded entries
// ---------------------------------------------------------------------------

function normalizeEntry(entry) {
  if (!entry || typeof entry !== "object" || Array.isArray(entry)) return null;
  if (typeof entry.t !== "string") return null;
  let text = entry.t.trim().slice(0, MAX_ITEM_TEXT).trim();
  if (!text) return null;

  if (typeof entry.u === "string") {
    const unit = entry.u.trim().slice(0, MAX_UNIT_TEXT).trim();
    if (unit) text = `${unit} ${text}`;
  }

  const qty = Number.isInteger(entry.q) && entry.q >= 1 && entry.q <= MAX_QTY ? entry.q : 1;

  const category =
    typeof entry.c === "string" && IDENTIFIER_PATTERN.test(entry.c) && Object.prototype.hasOwnProperty.call(CATEGORIES, entry.c)
      ? entry.c
      : "misc";

  const store = typeof entry.s === "string" && IDENTIFIER_PATTERN.test(entry.s) ? entry.s : null;

  return {
    id: newItemId(),
    text,
    qty,
    category,
    checked: Boolean(entry.k),
    store,
    icon: null,
  };
}

/**
 * Validate an array of slim entries. Returns an array of web items, or null
 * when the input is not an array of 1–50 entries or none of them are valid.
 */
export function normalizeSlimList(slim) {
  if (!Array.isArray(slim) || slim.length === 0 || slim.length > MAX_LINK_ITEMS) return null;
  const items = [];
  for (const entry of slim) {
    const item = normalizeEntry(entry);
    if (item) items.push(item);
  }
  return items.length > 0 ? items : null;
}

export function decodeList(encoded) {
  try {
    const b64 = normalizeBase64(encoded);
    if (!b64) return null;
    const slim = JSON.parse(base64ToUtf8(b64));
    return normalizeSlimList(slim);
  } catch {
    return null;
  }
}

// ---------------------------------------------------------------------------
// Reading links
// ---------------------------------------------------------------------------

/**
 * Pull the raw import payload out of a location. Accepts ?import= and #import=.
 */
export function extractImportPayload(search, hash) {
  try {
    const params = new URLSearchParams(search || "");
    const queryValue = params.get("import");
    if (queryValue) return queryValue;
  } catch {
    // ignore malformed query strings
  }
  const fragment = String(hash || "");
  if (fragment.startsWith("#import=")) {
    const value = fragment.slice(8);
    return value || null;
  }
  return null;
}

/** Hosted short-link id from ?share=<id> (6–12 alphanumerics), else null. */
export function extractShareId(search) {
  try {
    const id = new URLSearchParams(search || "").get("share");
    return id && SHARE_ID_PATTERN.test(id) ? id : null;
  } catch {
    return null;
  }
}

/**
 * The URL to show after import parameters have been consumed: `import` and
 * `share` are removed from the query and an `#import=` fragment is dropped;
 * anything else is preserved.
 */
export function urlWithoutImportParams(pathname, search, hash) {
  let query = "";
  try {
    const params = new URLSearchParams(search || "");
    params.delete("import");
    params.delete("share");
    const rest = params.toString();
    query = rest ? `?${rest}` : "";
  } catch {
    query = "";
  }
  const fragment = String(hash || "").startsWith("#import=") ? "" : String(hash || "");
  return `${pathname}${query}${fragment}`;
}

/**
 * Convert a hosted-share API payload ({ name, items: [{ name, quantity,
 * quantityText, categoryId, storeId, completed }] }) to web items using the
 * same validation as link payloads.
 */
export function normalizeSharedPayload(payload) {
  if (!payload || typeof payload !== "object" || !Array.isArray(payload.items)) return null;
  const slim = payload.items.map((item) => {
    if (!item || typeof item !== "object") return null;
    return {
      t: item.name,
      q: item.quantity,
      u: item.quantityText,
      c: item.categoryId,
      s: item.storeId,
      k: item.completed === true ? 1 : 0,
    };
  });
  const items = normalizeSlimList(slim);
  if (!items) return null;
  const listName = typeof payload.name === "string" && payload.name.trim() ? payload.name.trim().slice(0, 100) : "Imported List";
  return { listName, items };
}

/**
 * Fetch a hosted share by id (relative URL so it works on any deployment).
 * Returns { listName, items } or null when missing, expired or invalid.
 */
export async function fetchSharedList(id, fetchImpl = globalThis.fetch) {
  if (!SHARE_ID_PATTERN.test(String(id || ""))) return null;
  try {
    const response = await fetchImpl(`/api/share/${encodeURIComponent(id)}`, {
      headers: { Accept: "application/json" },
    });
    if (!response.ok) return null;
    return normalizeSharedPayload(await response.json());
  } catch {
    return null;
  }
}
