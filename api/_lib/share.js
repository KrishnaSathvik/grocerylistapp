// Pure share-link logic shared by the /api/share endpoints.
//
// Everything here takes the KV client (and other environment details) as
// parameters so it can be unit-tested with a fake store. The endpoint files in
// api/share/ stay thin and pass in the real `kv` from '@vercel/kv'.
//
// Directories prefixed with an underscore are not deployed as functions on
// Vercel, so this module is only ever imported, never routed to.

export const ID_ALPHABET = 'ABCDEFGHJKLMNPQRSTUVWXYZabcdefghjkmnpqrstuvwxyz23456789';
export const ID_LENGTH = 12;
export const SHARE_TTL_DAYS = 90;
export const SHARE_TTL_SECONDS = SHARE_TTL_DAYS * 24 * 60 * 60;
export const MAX_ID_ATTEMPTS = 5;
export const MAX_BODY_BYTES = 64 * 1024;
export const PUBLIC_SHARE_BASE_URL = 'https://smartgrocerylists.app/s';

// Accept legacy 6-character ids as well as the current 12-character ids.
export const SHARE_ID_PATTERN = /^[A-Za-z0-9]{6,12}$/;

export const LIMITS = {
  nameMax: 100,
  itemsMin: 1,
  itemsMax: 50,
  itemNameMax: 200,
  quantityMin: 1,
  quantityMax: 9999,
  quantityTextMax: 40,
  identifierMax: 64,
  notesMax: 500,
};

export const RATE_LIMITS = {
  create: { limit: 20, windowSeconds: 10 * 60 },
  read: { limit: 120, windowSeconds: 60 },
};

const IDENTIFIER_PATTERN = /^[A-Za-z0-9_-]+$/;

// Largest multiple of the alphabet size that fits in a byte. Bytes at or above
// this value are discarded so every character is equally likely.
const REJECTION_THRESHOLD = 256 - (256 % ID_ALPHABET.length);

function defaultRandomBytes(length) {
  return globalThis.crypto.getRandomValues(new Uint8Array(length));
}

/**
 * Generate a share id with a CSPRNG and rejection sampling (no modulo bias).
 */
export function generateShareId(randomBytes = defaultRandomBytes, length = ID_LENGTH) {
  let id = '';
  while (id.length < length) {
    // Request a few extra bytes so one batch normally suffices.
    const bytes = randomBytes(length * 2);
    for (let i = 0; i < bytes.length && id.length < length; i += 1) {
      const byte = bytes[i];
      if (byte < REJECTION_THRESHOLD) {
        id += ID_ALPHABET[byte % ID_ALPHABET.length];
      }
    }
  }
  return id;
}

export function isValidShareId(id) {
  return typeof id === 'string' && SHARE_ID_PATTERN.test(id);
}

export function shareKey(id) {
  return `share:${id}`;
}

// ---------------------------------------------------------------------------
// Request helpers
// ---------------------------------------------------------------------------

function headerValue(req, name) {
  const headers = req?.headers || {};
  const value = typeof headers.get === 'function' ? headers.get(name) : headers[name];
  if (Array.isArray(value)) return value[0];
  return value == null ? undefined : String(value);
}

export function clientIp(req) {
  const forwarded = headerValue(req, 'x-forwarded-for');
  if (forwarded) {
    const first = forwarded.split(',')[0].trim();
    if (first) return first;
  }
  const realIp = headerValue(req, 'x-real-ip');
  if (realIp && realIp.trim()) return realIp.trim();
  return 'unknown';
}

function byteLength(text) {
  return Buffer.byteLength(text, 'utf8');
}

/**
 * Read the JSON body of a request.
 *
 * On Vercel Node functions `req.body` is a lazily parsed getter: it may already
 * be an object, a string (non-JSON content types), a Buffer, or it may throw
 * when the JSON is malformed. All of these are handled here.
 *
 * Returns { ok: true, value } or { ok: false, status, error }.
 */
export function readJsonBody(req) {
  const declaredLength = Number(headerValue(req, 'content-length'));
  if (Number.isFinite(declaredLength) && declaredLength > MAX_BODY_BYTES) {
    return { ok: false, status: 413, error: 'Payload too large' };
  }

  let raw;
  try {
    raw = req.body;
  } catch {
    return { ok: false, status: 400, error: 'Malformed JSON' };
  }

  if (raw == null || raw === '') {
    return { ok: false, status: 400, error: 'Missing request body' };
  }

  let value = raw;
  if (typeof raw === 'string' || (typeof Buffer !== 'undefined' && Buffer.isBuffer(raw))) {
    const text = typeof raw === 'string' ? raw : raw.toString('utf8');
    if (byteLength(text) > MAX_BODY_BYTES) {
      return { ok: false, status: 413, error: 'Payload too large' };
    }
    try {
      value = JSON.parse(text);
    } catch {
      return { ok: false, status: 400, error: 'Malformed JSON' };
    }
  } else {
    let serialized;
    try {
      serialized = JSON.stringify(raw);
    } catch {
      return { ok: false, status: 400, error: 'Malformed JSON' };
    }
    if (serialized && byteLength(serialized) > MAX_BODY_BYTES) {
      return { ok: false, status: 413, error: 'Payload too large' };
    }
  }

  if (!value || typeof value !== 'object' || Array.isArray(value)) {
    return { ok: false, status: 400, error: 'Invalid share payload' };
  }

  return { ok: true, value };
}

// ---------------------------------------------------------------------------
// Validation
// ---------------------------------------------------------------------------

function isAbsent(value) {
  return value === undefined || value === null;
}

function optionalString(value, max) {
  if (isAbsent(value)) return { ok: true, value: null };
  if (typeof value !== 'string' || value.length > max) return { ok: false };
  return { ok: true, value };
}

function optionalIdentifier(value) {
  if (isAbsent(value)) return { ok: true, value: null };
  if (
    typeof value !== 'string'
    || value.length === 0
    || value.length > LIMITS.identifierMax
    || !IDENTIFIER_PATTERN.test(value)
  ) {
    return { ok: false };
  }
  return { ok: true, value };
}

function sanitizeItem(item) {
  if (!item || typeof item !== 'object' || Array.isArray(item)) return null;

  if (typeof item.name !== 'string') return null;
  const name = item.name.trim();
  if (!name || name.length > LIMITS.itemNameMax) return null;

  let quantity = null;
  if (!isAbsent(item.quantity)) {
    if (
      !Number.isInteger(item.quantity)
      || item.quantity < LIMITS.quantityMin
      || item.quantity > LIMITS.quantityMax
    ) {
      return null;
    }
    quantity = item.quantity;
  }

  const quantityText = optionalString(item.quantityText, LIMITS.quantityTextMax);
  const categoryId = optionalIdentifier(item.categoryId);
  const storeId = optionalIdentifier(item.storeId);
  const notes = optionalString(item.notes, LIMITS.notesMax);
  if (!quantityText.ok || !categoryId.ok || !storeId.ok || !notes.ok) return null;

  if (!isAbsent(item.completed) && typeof item.completed !== 'boolean') return null;

  // Only known fields are kept; anything else in the request is dropped.
  return {
    name,
    quantity,
    quantityText: quantityText.value,
    categoryId: categoryId.value,
    storeId: storeId.value,
    notes: notes.value,
    completed: item.completed === true,
  };
}

/**
 * Validate a share-creation body. Returns { ok: true, value } with a sanitized
 * payload (unknown fields dropped) or { ok: false, error } with a generic
 * message that never echoes list contents.
 */
export function validateSharePayload(body) {
  const invalid = { ok: false, error: 'Invalid share payload' };
  if (!body || typeof body !== 'object' || Array.isArray(body)) return invalid;

  if (typeof body.name !== 'string') return invalid;
  const name = body.name.trim();
  if (!name || name.length > LIMITS.nameMax) return invalid;

  if (!Array.isArray(body.items)) return invalid;
  if (body.items.length < LIMITS.itemsMin || body.items.length > LIMITS.itemsMax) return invalid;

  const items = [];
  for (const raw of body.items) {
    const item = sanitizeItem(raw);
    if (!item) return invalid;
    items.push(item);
  }

  return { ok: true, value: { name, items } };
}

// ---------------------------------------------------------------------------
// Rate limiting (fixed window, KV counters)
// ---------------------------------------------------------------------------

/**
 * Fixed-window rate limit using kv.incr + kv.expire.
 * Fails open (allows the request) if the KV calls throw.
 */
export async function checkRateLimit(kv, { scope, ip, limit, windowSeconds, nowMs = Date.now() }) {
  const nowSeconds = Math.floor(nowMs / 1000);
  const windowStart = nowSeconds - (nowSeconds % windowSeconds);
  const key = `rl:${scope}:${ip}:${windowStart}`;
  try {
    const count = await kv.incr(key);
    if (count === 1) {
      await kv.expire(key, windowSeconds);
    }
    if (count > limit) {
      return { allowed: false, retryAfter: Math.max(1, windowStart + windowSeconds - nowSeconds) };
    }
    return { allowed: true };
  } catch (error) {
    logError('Rate limit check failed (allowing request)', error);
    return { allowed: true };
  }
}

// ---------------------------------------------------------------------------
// Storage
// ---------------------------------------------------------------------------

/**
 * Store a sanitized payload under a fresh id, retrying on collision.
 * Returns the id, or null if every attempt collided.
 */
export async function storeShare(kv, payload, { generateId = generateShareId, attempts = MAX_ID_ATTEMPTS } = {}) {
  const serialized = JSON.stringify(payload);
  for (let attempt = 0; attempt < attempts; attempt += 1) {
    const id = generateId();
    const result = await kv.set(shareKey(id), serialized, { ex: SHARE_TTL_SECONDS, nx: true });
    if (result !== null && result !== undefined) {
      return id;
    }
  }
  return null;
}

export async function loadShare(kv, id) {
  const raw = await kv.get(shareKey(id));
  if (raw === null || raw === undefined) return null;
  return typeof raw === 'string' ? JSON.parse(raw) : raw;
}

// ---------------------------------------------------------------------------
// Logging — never include list contents.
// ---------------------------------------------------------------------------

export function logError(context, error) {
  const name = error && typeof error === 'object' && 'name' in error ? error.name : 'Error';
  const message = error && typeof error === 'object' && 'message' in error ? error.message : String(error);
  console.error(`${context}: ${name}: ${message}`);
}

// ---------------------------------------------------------------------------
// Handlers
// ---------------------------------------------------------------------------

function setCommonHeaders(res) {
  res.setHeader('X-Robots-Tag', 'noindex, nofollow');
}

function sendError(res, status, error, extraHeaders = {}) {
  for (const [key, value] of Object.entries(extraHeaders)) {
    res.setHeader(key, value);
  }
  res.setHeader('Cache-Control', 'no-store');
  return res.status(status).json({ error });
}

/**
 * POST /api/share
 * deps: { kv, configured, now, generateId, rateLimit }
 */
export async function handleCreateShare(req, res, deps) {
  const {
    kv,
    configured = true,
    now = () => Date.now(),
    generateId = generateShareId,
    rateLimit = RATE_LIMITS.create,
  } = deps;

  setCommonHeaders(res);

  if (req.method !== 'POST') {
    return sendError(res, 405, 'Method not allowed', { Allow: 'POST' });
  }

  if (!configured) {
    return sendError(res, 503, 'Share service not configured');
  }

  const limited = await checkRateLimit(kv, {
    scope: 'create',
    ip: clientIp(req),
    limit: rateLimit.limit,
    windowSeconds: rateLimit.windowSeconds,
    nowMs: now(),
  });
  if (!limited.allowed) {
    return sendError(res, 429, 'Too many requests', { 'Retry-After': String(limited.retryAfter) });
  }

  const body = readJsonBody(req);
  if (!body.ok) {
    return sendError(res, body.status, body.error);
  }

  const validated = validateSharePayload(body.value);
  if (!validated.ok) {
    return sendError(res, 400, validated.error);
  }

  try {
    const payload = {
      ...validated.value,
      createdAt: new Date(now()).toISOString(),
    };
    const id = await storeShare(kv, payload, { generateId });
    if (!id) {
      return sendError(res, 503, 'Share service busy, please retry');
    }

    res.setHeader('Cache-Control', 'no-store');
    return res.status(201).json({
      id,
      url: `${PUBLIC_SHARE_BASE_URL}/${id}`,
      expiresInDays: SHARE_TTL_DAYS,
    });
  } catch (error) {
    logError('Failed to create share', error);
    return sendError(res, 500, 'Failed to create share');
  }
}

/**
 * GET /api/share/:id
 * deps: { kv, configured, now, rateLimit }
 */
export async function handleGetShare(req, res, deps) {
  const {
    kv,
    configured = true,
    now = () => Date.now(),
    rateLimit = RATE_LIMITS.read,
  } = deps;

  setCommonHeaders(res);

  if (req.method !== 'GET') {
    return sendError(res, 405, 'Method not allowed', { Allow: 'GET' });
  }

  const rawId = req.query?.id;
  const id = Array.isArray(rawId) ? rawId[0] : rawId;
  if (!isValidShareId(id)) {
    return sendError(res, 400, 'Invalid share id');
  }

  if (!configured) {
    return sendError(res, 503, 'Share service not configured');
  }

  const limited = await checkRateLimit(kv, {
    scope: 'read',
    ip: clientIp(req),
    limit: rateLimit.limit,
    windowSeconds: rateLimit.windowSeconds,
    nowMs: now(),
  });
  if (!limited.allowed) {
    return sendError(res, 429, 'Too many requests', { 'Retry-After': String(limited.retryAfter) });
  }

  try {
    const payload = await loadShare(kv, id);
    if (!payload) {
      return sendError(res, 404, 'Share not found or expired');
    }
    res.setHeader('Cache-Control', 'private, max-age=60');
    return res.status(200).json(payload);
  } catch (error) {
    logError('Failed to fetch share', error);
    return sendError(res, 500, 'Failed to fetch share');
  }
}
