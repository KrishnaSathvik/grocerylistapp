export { detectCategory } from "./detectCategory.js";

export function parseQty(raw) {
  const t = raw.trim();
  let m = t.match(/^(\d+)\s*[xX]\s+(.+)$/);
  if (m) return { qty: parseInt(m[1]), text: m[2].trim() };
  m = t.match(/^[xX](\d+)\s+(.+)$/);
  if (m) return { qty: parseInt(m[1]), text: m[2].trim() };
  m = t.match(/^(.+?)\s+[xX](\d+)$/);
  if (m) return { qty: parseInt(m[2]), text: m[1].trim() };
  m = t.match(/^(\d+)\s+(.+)$/);
  if (m && parseInt(m[1]) > 1 && parseInt(m[1]) < 100) return { qty: parseInt(m[1]), text: m[2].trim() };
  m = t.match(/^(.+?)\s+(\d+)$/);
  if (m && parseInt(m[2]) > 1 && parseInt(m[2]) < 100) return { qty: parseInt(m[2]), text: m[1].trim() };
  return { qty: 1, text: t };
}

export const APP_STORE_URL = "https://apps.apple.com/app/id6785659442";

// Share-link encoding/decoding lives in shareCodec.js (React-free, unit tested).
export {
  SHARE_BASE_URL,
  encodeList,
  decodeList,
  buildShareURL,
  extractImportPayload,
  extractShareId,
  urlWithoutImportParams,
  fetchSharedList,
} from "./shareCodec.js";
