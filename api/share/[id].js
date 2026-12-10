import { kv } from '@vercel/kv';
import { handleGetShare } from '../_lib/share.js';

export default function handler(req, res) {
  return handleGetShare(req, res, {
    kv,
    configured: Boolean(process.env.KV_REST_API_URL),
  });
}
