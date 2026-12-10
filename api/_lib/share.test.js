import { test, describe } from 'node:test';
import assert from 'node:assert/strict';

import {
  ID_ALPHABET,
  ID_LENGTH,
  MAX_BODY_BYTES,
  SHARE_TTL_SECONDS,
  generateShareId,
  isValidShareId,
  validateSharePayload,
  readJsonBody,
  checkRateLimit,
  clientIp,
  handleCreateShare,
  handleGetShare,
} from './share.js';

// ---------------------------------------------------------------------------
// Fakes
// ---------------------------------------------------------------------------

function createFakeKv() {
  const store = new Map();
  const ttls = new Map();
  const calls = [];
  return {
    store,
    ttls,
    calls,
    async set(key, value, opts = {}) {
      calls.push(['set', key, opts]);
      if (opts.nx && store.has(key)) return null;
      store.set(key, value);
      if (opts.ex) ttls.set(key, opts.ex);
      return 'OK';
    },
    async get(key) {
      calls.push(['get', key]);
      return store.has(key) ? store.get(key) : null;
    },
    async incr(key) {
      const next = (Number(store.get(key)) || 0) + 1;
      store.set(key, next);
      return next;
    },
    async expire(key, seconds) {
      ttls.set(key, seconds);
      return 1;
    },
  };
}

function createRes() {
  const res = {
    statusCode: 200,
    headers: {},
    body: undefined,
    setHeader(key, value) {
      this.headers[key.toLowerCase()] = value;
    },
    status(code) {
      this.statusCode = code;
      return this;
    },
    json(payload) {
      this.body = payload;
      return this;
    },
  };
  return res;
}

function postReq(body, headers = {}) {
  return { method: 'POST', headers: { 'x-forwarded-for': '203.0.113.5', ...headers }, body };
}

function getReq(id, headers = {}) {
  return { method: 'GET', headers: { 'x-forwarded-for': '203.0.113.9', ...headers }, query: { id } };
}

const validBody = () => ({
  name: 'Weekend',
  items: [
    { name: 'Milk', quantity: 2, categoryId: 'dairy', storeId: 'costco', completed: false },
    { name: 'Eggs', quantityText: '1 dozen', notes: 'free range', completed: true },
  ],
});

// ---------------------------------------------------------------------------
// IDs
// ---------------------------------------------------------------------------

describe('generateShareId', () => {
  test('produces 12 characters from the alphabet', () => {
    for (let i = 0; i < 500; i += 1) {
      const id = generateShareId();
      assert.equal(id.length, ID_LENGTH);
      for (const ch of id) assert.ok(ID_ALPHABET.includes(ch), `unexpected char ${ch}`);
      assert.ok(isValidShareId(id));
    }
  });

  test('ids are unique across many draws', () => {
    const seen = new Set();
    for (let i = 0; i < 5000; i += 1) seen.add(generateShareId());
    assert.equal(seen.size, 5000);
  });

  test('character distribution is roughly uniform', () => {
    const counts = new Map([...ID_ALPHABET].map((ch) => [ch, 0]));
    const draws = 4000;
    for (let i = 0; i < draws; i += 1) {
      for (const ch of generateShareId()) counts.set(ch, counts.get(ch) + 1);
    }
    const expected = (draws * ID_LENGTH) / ID_ALPHABET.length;
    for (const [ch, count] of counts) {
      assert.ok(count > expected * 0.8 && count < expected * 1.2, `${ch}: ${count} vs ${expected}`);
    }
  });

  test('rejection sampling discards biased bytes', () => {
    // 220 = 4 * 55 is the rejection threshold; bytes >= 220 must be skipped.
    let call = 0;
    const randomBytes = (n) => {
      call += 1;
      const out = new Uint8Array(n);
      // First batch is entirely rejectable, second batch is all zeros.
      out.fill(call === 1 ? 255 : 0);
      return out;
    };
    const id = generateShareId(randomBytes);
    assert.equal(id, ID_ALPHABET[0].repeat(ID_LENGTH));
    assert.equal(call, 2);
  });

  test('isValidShareId accepts legacy 6-char ids and rejects bad ones', () => {
    assert.ok(isValidShareId('AbC234'));
    assert.ok(isValidShareId('AbC234AbC234'));
    assert.ok(!isValidShareId('AbC23'));
    assert.ok(!isValidShareId('AbC234AbC2345'));
    assert.ok(!isValidShareId('AbC-34'));
    assert.ok(!isValidShareId(undefined));
    assert.ok(!isValidShareId(['AbC234']));
  });
});

// ---------------------------------------------------------------------------
// Validation
// ---------------------------------------------------------------------------

describe('validateSharePayload', () => {
  test('accepts and sanitizes a valid payload, dropping unknown fields', () => {
    const body = validBody();
    body.extra = 'nope';
    body.items[0].secret = 'drop me';
    const result = validateSharePayload(body);
    assert.equal(result.ok, true);
    assert.deepEqual(result.value, {
      name: 'Weekend',
      items: [
        { name: 'Milk', quantity: 2, quantityText: null, categoryId: 'dairy', storeId: 'costco', notes: null, completed: false },
        { name: 'Eggs', quantity: null, quantityText: '1 dozen', categoryId: null, storeId: null, notes: 'free range', completed: true },
      ],
    });
  });

  test('trims the list name', () => {
    const body = validBody();
    body.name = '   Trip  ';
    assert.equal(validateSharePayload(body).value.name, 'Trip');
  });

  const failures = {
    'non-object body': () => ['a'],
    'missing name': () => ({ items: validBody().items }),
    'blank name': () => ({ ...validBody(), name: '   ' }),
    'name too long': () => ({ ...validBody(), name: 'x'.repeat(101) }),
    'items not array': () => ({ ...validBody(), items: 'milk' }),
    'empty items': () => ({ ...validBody(), items: [] }),
    'too many items': () => ({ ...validBody(), items: Array.from({ length: 51 }, () => ({ name: 'a' })) }),
    'item not object': () => ({ ...validBody(), items: ['milk'] }),
    'item name blank': () => ({ ...validBody(), items: [{ name: '  ' }] }),
    'item name too long': () => ({ ...validBody(), items: [{ name: 'x'.repeat(201) }] }),
    'quantity zero': () => ({ ...validBody(), items: [{ name: 'a', quantity: 0 }] }),
    'quantity fractional': () => ({ ...validBody(), items: [{ name: 'a', quantity: 1.5 }] }),
    'quantity too big': () => ({ ...validBody(), items: [{ name: 'a', quantity: 10000 }] }),
    'quantity string': () => ({ ...validBody(), items: [{ name: 'a', quantity: '2' }] }),
    'quantityText too long': () => ({ ...validBody(), items: [{ name: 'a', quantityText: 'x'.repeat(41) }] }),
    'categoryId bad chars': () => ({ ...validBody(), items: [{ name: 'a', categoryId: 'da iry' }] }),
    'storeId too long': () => ({ ...validBody(), items: [{ name: 'a', storeId: 'x'.repeat(65) }] }),
    'notes too long': () => ({ ...validBody(), items: [{ name: 'a', notes: 'x'.repeat(501) }] }),
    'completed not boolean': () => ({ ...validBody(), items: [{ name: 'a', completed: 'yes' }] }),
  };

  for (const [label, make] of Object.entries(failures)) {
    test(`rejects ${label}`, () => {
      const result = validateSharePayload(make());
      assert.equal(result.ok, false);
      assert.equal(result.error, 'Invalid share payload');
    });
  }

  test('accepts null optional fields (Swift/JSON encoders may send null)', () => {
    const result = validateSharePayload({
      name: 'L',
      items: [{ name: 'a', quantity: null, quantityText: null, categoryId: null, storeId: null, notes: null, completed: null }],
    });
    assert.equal(result.ok, true);
    assert.equal(result.value.items[0].completed, false);
  });
});

// ---------------------------------------------------------------------------
// Body parsing
// ---------------------------------------------------------------------------

describe('readJsonBody', () => {
  test('parses a string body', () => {
    const result = readJsonBody({ headers: {}, body: JSON.stringify({ a: 1 }) });
    assert.deepEqual(result, { ok: true, value: { a: 1 } });
  });

  test('malformed JSON string → 400', () => {
    const result = readJsonBody({ headers: {}, body: '{"name": ' });
    assert.equal(result.ok, false);
    assert.equal(result.status, 400);
  });

  test('throwing body getter (Vercel invalid JSON) → 400', () => {
    const req = { headers: {} };
    Object.defineProperty(req, 'body', {
      get() { throw new SyntaxError('Invalid JSON'); },
    });
    const result = readJsonBody(req);
    assert.equal(result.status, 400);
  });

  test('declared content-length over 64 KB → 413', () => {
    const result = readJsonBody({ headers: { 'content-length': String(MAX_BODY_BYTES + 1) }, body: {} });
    assert.equal(result.status, 413);
  });

  test('oversize string body → 413', () => {
    const result = readJsonBody({ headers: {}, body: JSON.stringify({ name: 'x'.repeat(MAX_BODY_BYTES) }) });
    assert.equal(result.status, 413);
  });

  test('oversize parsed body → 413', () => {
    const result = readJsonBody({ headers: {}, body: { name: 'x'.repeat(MAX_BODY_BYTES) } });
    assert.equal(result.status, 413);
  });

  test('JSON array body → 400', () => {
    assert.equal(readJsonBody({ headers: {}, body: '[1,2]' }).status, 400);
  });
});

// ---------------------------------------------------------------------------
// Rate limiting
// ---------------------------------------------------------------------------

describe('rate limiting', () => {
  test('clientIp prefers the first x-forwarded-for entry, then x-real-ip', () => {
    assert.equal(clientIp({ headers: { 'x-forwarded-for': '1.1.1.1, 2.2.2.2' } }), '1.1.1.1');
    assert.equal(clientIp({ headers: { 'x-real-ip': '3.3.3.3' } }), '3.3.3.3');
    assert.equal(clientIp({ headers: {} }), 'unknown');
  });

  test('blocks after the limit with a Retry-After', async () => {
    const kv = createFakeKv();
    const opts = { scope: 'create', ip: '1.1.1.1', limit: 2, windowSeconds: 600, nowMs: 1_000_000_000 };
    assert.equal((await checkRateLimit(kv, opts)).allowed, true);
    assert.equal((await checkRateLimit(kv, opts)).allowed, true);
    const third = await checkRateLimit(kv, opts);
    assert.equal(third.allowed, false);
    assert.ok(third.retryAfter > 0 && third.retryAfter <= 600);
    // Expiry was set once on the window key.
    assert.ok([...kv.ttls.entries()].some(([k, v]) => k.startsWith('rl:create:1.1.1.1:') && v === 600));
  });

  test('fails open when KV throws', async () => {
    const kv = { incr: async () => { throw new Error('kv down'); }, expire: async () => 1 };
    const original = console.error;
    console.error = () => {};
    try {
      const result = await checkRateLimit(kv, { scope: 'read', ip: 'x', limit: 1, windowSeconds: 60 });
      assert.equal(result.allowed, true);
    } finally {
      console.error = original;
    }
  });

  test('POST returns 429 once the per-IP limit is exceeded', async () => {
    const kv = createFakeKv();
    const deps = { kv, rateLimit: { limit: 2, windowSeconds: 600 }, now: () => 1_000_000_000 };
    for (let i = 0; i < 2; i += 1) {
      const res = createRes();
      await handleCreateShare(postReq(validBody()), res, deps);
      assert.equal(res.statusCode, 201);
    }
    const res = createRes();
    await handleCreateShare(postReq(validBody()), res, deps);
    assert.equal(res.statusCode, 429);
    assert.ok(Number(res.headers['retry-after']) > 0);
    assert.equal(res.headers['x-robots-tag'], 'noindex, nofollow');
  });

  test('GET returns 429 once the per-IP limit is exceeded', async () => {
    const kv = createFakeKv();
    kv.store.set('share:AbC234', JSON.stringify({ name: 'L', items: [] }));
    const deps = { kv, rateLimit: { limit: 1, windowSeconds: 60 }, now: () => 1_000_000_000 };
    const first = createRes();
    await handleGetShare(getReq('AbC234'), first, deps);
    assert.equal(first.statusCode, 200);
    const second = createRes();
    await handleGetShare(getReq('AbC234'), second, deps);
    assert.equal(second.statusCode, 429);
    assert.ok(second.headers['retry-after']);
  });
});

// ---------------------------------------------------------------------------
// Handlers
// ---------------------------------------------------------------------------

describe('handleCreateShare', () => {
  test('stores with nx + 90-day TTL and returns the backward-compatible shape', async () => {
    const kv = createFakeKv();
    const res = createRes();
    await handleCreateShare(postReq(validBody()), res, { kv, now: () => Date.UTC(2026, 11, 10) });
    assert.equal(res.statusCode, 201);
    assert.equal(res.body.id.length, 12);
    assert.equal(res.body.url, `https://smartgrocerylists.app/s/${res.body.id}`);
    assert.equal(res.body.expiresInDays, 90);
    assert.equal(res.headers['x-robots-tag'], 'noindex, nofollow');

    const setCall = kv.calls.find(([op]) => op === 'set');
    assert.deepEqual(setCall[2], { ex: SHARE_TTL_SECONDS, nx: true });
    const stored = JSON.parse(kv.store.get(`share:${res.body.id}`));
    assert.equal(stored.name, 'Weekend');
    assert.equal(stored.createdAt, '2026-12-10T00:00:00.000Z');
    assert.equal(stored.items.length, 2);
  });

  test('retries with a new id on collision', async () => {
    const kv = createFakeKv();
    kv.store.set('share:AAAAAAAAAAAA', 'existing');
    kv.store.set('share:BBBBBBBBBBBB', 'existing');
    const ids = ['AAAAAAAAAAAA', 'BBBBBBBBBBBB', 'CCCCCCCCCCCC'];
    const res = createRes();
    await handleCreateShare(postReq(validBody()), res, { kv, generateId: () => ids.shift() });
    assert.equal(res.statusCode, 201);
    assert.equal(res.body.id, 'CCCCCCCCCCCC');
    assert.equal(kv.store.get('share:AAAAAAAAAAAA'), 'existing');
  });

  test('returns 503 after 5 collisions', async () => {
    const kv = createFakeKv();
    kv.store.set('share:AAAAAAAAAAAA', 'existing');
    let attempts = 0;
    const res = createRes();
    await handleCreateShare(postReq(validBody()), res, {
      kv,
      generateId: () => { attempts += 1; return 'AAAAAAAAAAAA'; },
    });
    assert.equal(res.statusCode, 503);
    assert.equal(attempts, 5);
  });

  test('malformed JSON → 400, not 500', async () => {
    const res = createRes();
    await handleCreateShare(postReq('{"name":'), res, { kv: createFakeKv() });
    assert.equal(res.statusCode, 400);
  });

  test('oversize body → 413', async () => {
    const res = createRes();
    const big = JSON.stringify({ name: 'L', items: [{ name: 'x'.repeat(70 * 1024) }] });
    await handleCreateShare(postReq(big), res, { kv: createFakeKv() });
    assert.equal(res.statusCode, 413);
  });

  test('validation failure → 400 without echoing contents', async () => {
    const res = createRes();
    await handleCreateShare(postReq({ name: 'Secret list', items: [{ name: 'Secret item', quantity: -1 }] }), res, { kv: createFakeKv() });
    assert.equal(res.statusCode, 400);
    assert.ok(!JSON.stringify(res.body).includes('Secret'));
  });

  test('wrong method → 405 with Allow header', async () => {
    const res = createRes();
    await handleCreateShare({ method: 'GET', headers: {} }, res, { kv: createFakeKv() });
    assert.equal(res.statusCode, 405);
    assert.equal(res.headers.allow, 'POST');
  });

  test('not configured → 503', async () => {
    const res = createRes();
    await handleCreateShare(postReq(validBody()), res, { kv: createFakeKv(), configured: false });
    assert.equal(res.statusCode, 503);
  });

  test('storage errors are logged without list contents', async () => {
    const kv = createFakeKv();
    kv.set = async () => { throw new Error('connection reset'); };
    const logs = [];
    const original = console.error;
    console.error = (...args) => logs.push(args.join(' '));
    try {
      const res = createRes();
      await handleCreateShare(postReq({ name: 'Private name', items: [{ name: 'Private item' }] }), res, { kv });
      assert.equal(res.statusCode, 500);
    } finally {
      console.error = original;
    }
    assert.ok(logs.length > 0);
    assert.ok(logs.every((line) => !line.includes('Private')));
  });
});

describe('handleGetShare', () => {
  test('returns a legacy 6-char share with private caching', async () => {
    const kv = createFakeKv();
    const payload = { name: 'Old list', items: [{ name: 'Milk', quantity: null, completed: false }], createdAt: '2026-01-01T00:00:00.000Z' };
    kv.store.set('share:AbC234', JSON.stringify(payload));
    const res = createRes();
    await handleGetShare(getReq('AbC234'), res, { kv });
    assert.equal(res.statusCode, 200);
    assert.deepEqual(res.body, payload);
    assert.equal(res.headers['cache-control'], 'private, max-age=60');
    assert.equal(res.headers['x-robots-tag'], 'noindex, nofollow');
  });

  test('handles KV returning an already-parsed object', async () => {
    const kv = createFakeKv();
    kv.store.set('share:AbC234AbC234', { name: 'L', items: [] });
    const res = createRes();
    await handleGetShare(getReq('AbC234AbC234'), res, { kv });
    assert.equal(res.statusCode, 200);
    assert.equal(res.body.name, 'L');
  });

  for (const bad of ['abc', 'abc-def', 'a'.repeat(13), '', undefined]) {
    test(`invalid id ${JSON.stringify(bad)} → 400`, async () => {
      const kv = createFakeKv();
      const res = createRes();
      await handleGetShare(getReq(bad), res, { kv });
      assert.equal(res.statusCode, 400);
      assert.equal(kv.calls.length, 0);
    });
  }

  test('unknown id → 404', async () => {
    const res = createRes();
    await handleGetShare(getReq('ZZZZZZ'), res, { kv: createFakeKv() });
    assert.equal(res.statusCode, 404);
  });

  test('wrong method → 405', async () => {
    const res = createRes();
    await handleGetShare({ method: 'POST', headers: {}, query: { id: 'AbC234' } }, res, { kv: createFakeKv() });
    assert.equal(res.statusCode, 405);
  });
});
