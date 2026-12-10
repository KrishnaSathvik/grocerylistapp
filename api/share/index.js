import { kv } from '@vercel/kv';
import { handleCreateShare } from '../_lib/share.js';

export default function handler(req, res) {
  return handleCreateShare(req, res, {
    kv,
    configured: Boolean(process.env.KV_REST_API_URL),
  });
}
