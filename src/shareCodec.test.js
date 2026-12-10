import { test, describe } from "node:test";
import assert from "node:assert/strict";

import {
  encodeList,
  decodeList,
  buildShareURL,
  normalizeBase64,
  normalizeSlimList,
  extractImportPayload,
  extractShareId,
  urlWithoutImportParams,
  normalizeSharedPayload,
  fetchSharedList,
} from "./shareCodec.js";
import { sanitizeStoredItems, sanitizeStoredStores, safeGetItem, safeSetItem, safeReadJSON } from "./storage.js";

const b64 = (value) => Buffer.from(JSON.stringify(value), "utf8").toString("base64");
const b64url = (value) => Buffer.from(JSON.stringify(value), "utf8").toString("base64url");
const strip = (items) => items.map(({ id, ...rest }) => rest);

describe("encode / build URL", () => {
  test("round-trips items including non-ASCII names", () => {
    const items = [
      { text: "Crème fraîche", qty: 2, category: "dairy", checked: false, store: "costco" },
      { text: "दाल", qty: 1, category: "misc", checked: true, store: null },
    ];
    const decoded = decodeList(encodeList(items));
    assert.deepEqual(strip(decoded), [
      { text: "Crème fraîche", qty: 2, category: "dairy", checked: false, store: "costco", icon: null },
      { text: "दाल", qty: 1, category: "misc", checked: true, store: null, icon: null },
    ]);
  });

  test("buildShareURL uses the fragment and raw (not percent-encoded) base64", () => {
    const url = buildShareURL([{ text: "Crème", qty: 1, category: "misc" }]);
    assert.ok(url.startsWith("https://smartgrocerylists.app/app#import="));
    const payload = url.split("#import=")[1];
    assert.ok(!payload.includes("%"));
    assert.match(payload, /^[A-Za-z0-9+/]+=*$/);
    // Old readers: web hash.slice(8) and iOS Data(base64Encoded:) on the raw fragment.
    assert.deepEqual(JSON.parse(Buffer.from(payload, "base64").toString("utf8")), [{ t: "Crème" }]);
  });

  test("encoder never emits u and returns null for empty or > 50 items", () => {
    const slim = JSON.parse(Buffer.from(encodeList([{ text: "a", qty: 3, unit: "kg" }]), "base64").toString());
    assert.deepEqual(slim, [{ t: "a", q: 3 }]);
    assert.equal(encodeList([]), null);
    assert.equal(encodeList(Array.from({ length: 51 }, () => ({ text: "x" }))), null);
  });
});

describe("decode transport tolerance", () => {
  // "é" encodes so the base64 contains '+' and '/' in some positions; build a
  // payload that is guaranteed to contain '+'.
  const tricky = [{ t: "Jalapeño >>> ~~~ ???" }, { t: "Crème brûlée ÿÿ" }];
  const std = b64(tricky);

  test("fixture contains + and / so the tests are meaningful", () => {
    assert.ok(std.includes("+") || std.includes("/"));
  });

  test("raw standard base64", () => {
    assert.equal(decodeList(std).length, 2);
  });

  test("percent-encoded payload (old web ?import=encodeURIComponent)", () => {
    assert.equal(decodeList(encodeURIComponent(std))[0].text, "Jalapeño >>> ~~~ ???");
  });

  test("'+' turned into spaces by URLSearchParams", () => {
    const withPlus = b64([{ t: "ÿÿÿ>>>" }]);
    assert.ok(withPlus.includes("+"), withPlus);
    const params = new URLSearchParams(`import=${withPlus}`);
    const mangled = params.get("import");
    assert.ok(mangled.includes(" "));
    assert.equal(decodeList(mangled)[0].text, "ÿÿÿ>>>");
  });

  test("base64url without padding", () => {
    const url = b64url(tricky);
    assert.ok(!url.includes("="));
    assert.equal(decodeList(url)[1].text, "Crème brûlée ÿÿ");
  });

  test("garbage returns null and does not throw", () => {
    for (const bad of ["", "%%%", "!!!!", "a", "e30", b64({ t: "x" }), b64("str"), b64(null), "%E0%A4%A"]) {
      assert.equal(decodeList(bad), null, `input ${bad}`);
    }
    assert.equal(normalizeBase64("abcde"), null);
  });
});

describe("decode validation", () => {
  test("rejects non-arrays, empty arrays and > 50 entries", () => {
    assert.equal(normalizeSlimList({}), null);
    assert.equal(normalizeSlimList([]), null);
    assert.equal(normalizeSlimList(Array.from({ length: 51 }, () => ({ t: "a" }))), null);
    assert.equal(normalizeSlimList(Array.from({ length: 50 }, () => ({ t: "a" }))).length, 50);
  });

  test("skips entries with missing/blank/non-string t and returns null if none remain", () => {
    assert.equal(normalizeSlimList([{ t: "" }, { t: "   " }, { t: 5 }, null, "milk", [1]]), null);
    const items = normalizeSlimList([{ t: 5 }, { t: "  Milk  " }]);
    assert.equal(items.length, 1);
    assert.equal(items[0].text, "Milk");
  });

  test("caps text at 200 chars", () => {
    assert.equal(normalizeSlimList([{ t: "x".repeat(500) }])[0].text.length, 200);
  });

  test("q must be an integer 1–9999, else 1", () => {
    const qs = [2, 9999, 0, -3, 1.5, "4", 10000, null].map((q) => normalizeSlimList([{ t: "a", q }])[0].qty);
    assert.deepEqual(qs, [2, 9999, 1, 1, 1, 1, 1, 1]);
  });

  test("c must be a known category id, else misc", () => {
    const cs = ["dairy", "produce", "nope", "da iry", "__proto__", "constructor", 7].map(
      (c) => normalizeSlimList([{ t: "a", c }])[0].category,
    );
    assert.deepEqual(cs, ["dairy", "produce", "misc", "misc", "misc", "misc", "misc"]);
  });

  test("s must match the identifier pattern, else null", () => {
    const ss = ["costco", "my_store-1", "bad store", "x".repeat(65), "", 3].map(
      (s) => normalizeSlimList([{ t: "a", s }])[0].store,
    );
    assert.deepEqual(ss, ["costco", "my_store-1", null, null, null, null]);
  });

  test("k truthy means checked", () => {
    const ks = [1, true, "1", 0, undefined].map((k) => normalizeSlimList([{ t: "a", k }])[0].checked);
    assert.deepEqual(ks, [true, true, true, false, false]);
  });

  test("u (quantity text from iOS) prefixes the item text and keeps qty", () => {
    const [a, b, c] = normalizeSlimList([
      { t: "Flour", u: "500 g" },
      { t: "Chicken", u: "2 lb", q: 3 },
      { t: "Rice", u: 12 },
    ]);
    assert.equal(a.text, "500 g Flour");
    assert.equal(a.qty, 1);
    assert.equal(b.text, "2 lb Chicken");
    assert.equal(b.qty, 3);
    assert.equal(c.text, "Rice");
  });

  test("bad types inside a real link do not throw", () => {
    const encoded = b64([{ t: { x: 1 } }, { t: "Eggs", q: "lots", c: ["x"], s: { a: 1 }, k: "yes" }]);
    const items = decodeList(encoded);
    assert.equal(items.length, 1);
    assert.deepEqual(strip(items)[0], { text: "Eggs", qty: 1, category: "misc", checked: true, store: null, icon: null });
  });
});

describe("reading links", () => {
  test("extractImportPayload reads ?import= first, then #import=", () => {
    assert.equal(extractImportPayload("?import=abc", ""), "abc");
    assert.equal(extractImportPayload("", "#import=xyz+/="), "xyz+/=");
    assert.equal(extractImportPayload("?import=abc", "#import=xyz"), "abc");
    assert.equal(extractImportPayload("?foo=1", "#other"), null);
    assert.equal(extractImportPayload("", "#import="), null);
  });

  test("extractShareId accepts 6–12 alphanumerics only", () => {
    assert.equal(extractShareId("?share=AbC234"), "AbC234");
    assert.equal(extractShareId("?share=AbC234AbC234"), "AbC234AbC234");
    assert.equal(extractShareId("?share=abc"), null);
    assert.equal(extractShareId("?share=../../x"), null);
    assert.equal(extractShareId(""), null);
  });

  test("urlWithoutImportParams strips import/share but keeps other params", () => {
    assert.equal(urlWithoutImportParams("/app", "?import=abc", ""), "/app");
    assert.equal(urlWithoutImportParams("/app", "?share=AbC234&utm=x", ""), "/app?utm=x");
    assert.equal(urlWithoutImportParams("/app", "", "#import=abc"), "/app");
    assert.equal(urlWithoutImportParams("/app", "", "#top"), "/app#top");
  });
});

describe("hosted share payloads", () => {
  test("maps API items, including quantityText", () => {
    const result = normalizeSharedPayload({
      name: " Weekend ",
      items: [
        { name: "Flour", quantity: null, quantityText: "500 g", categoryId: "pantry", storeId: "costco", completed: false },
        { name: "Milk", quantity: 2, categoryId: "unknown", completed: true },
        { name: "", quantity: 1 },
      ],
    });
    assert.equal(result.listName, "Weekend");
    assert.deepEqual(strip(result.items), [
      { text: "500 g Flour", qty: 1, category: "pantry", checked: false, store: "costco", icon: null },
      { text: "Milk", qty: 2, category: "misc", checked: true, store: null, icon: null },
    ]);
  });

  test("invalid payloads return null", () => {
    assert.equal(normalizeSharedPayload(null), null);
    assert.equal(normalizeSharedPayload({ items: [] }), null);
    assert.equal(normalizeSharedPayload({ items: "x" }), null);
  });

  test("fetchSharedList uses a relative URL and handles failures", async () => {
    const calls = [];
    const ok = async (url) => {
      calls.push(url);
      return { ok: true, json: async () => ({ name: "L", items: [{ name: "Eggs" }] }) };
    };
    const result = await fetchSharedList("AbC234", ok);
    assert.equal(calls[0], "/api/share/AbC234");
    assert.equal(result.items[0].text, "Eggs");

    assert.equal(await fetchSharedList("AbC234", async () => ({ ok: false })), null);
    assert.equal(await fetchSharedList("AbC234", async () => { throw new Error("offline"); }), null);
    assert.equal(await fetchSharedList("bad", ok), null);
  });
});

describe("storage guards", () => {
  test("sanitizeStoredItems drops entries without string text and fixes fields", () => {
    const items = sanitizeStoredItems([
      { id: 1, text: "Milk", qty: 2, category: "dairy", checked: true, store: "costco", icon: "🥛" },
      { id: 1, text: "Dup id", qty: "3", category: "bogus" },
      { text: 42 },
      null,
      "eggs",
      { id: 3 },
    ]);
    assert.equal(items.length, 2);
    assert.equal(items[0].qty, 2);
    assert.notEqual(items[1].id, 1);
    assert.equal(items[1].qty, 1);
    assert.equal(items[1].category, "misc");
    assert.equal(items[1].store, null);
    assert.deepEqual(sanitizeStoredItems({ not: "array" }), []);
  });

  test("sanitizeStoredStores keeps only labeled stores", () => {
    assert.deepEqual(sanitizeStoredStores({ a: { label: "A" }, b: null, c: { x: 1 } }), { a: { label: "A" } });
    assert.deepEqual(sanitizeStoredStores([1]), {});
  });

  test("safe storage helpers never throw", () => {
    const throwing = {
      getItem() { throw new Error("SecurityError"); },
      setItem() { throw new Error("QuotaExceeded"); },
    };
    assert.equal(safeGetItem("k", throwing), null);
    assert.equal(safeSetItem("k", "v", throwing), false);
    assert.equal(safeReadJSON("k", "fallback", throwing), "fallback");
    const corrupt = { getItem: () => "{not json" };
    assert.deepEqual(safeReadJSON("k", [], corrupt), []);
    // No localStorage at all (node): falls back quietly.
    assert.equal(safeGetItem("k"), null);
  });
});
