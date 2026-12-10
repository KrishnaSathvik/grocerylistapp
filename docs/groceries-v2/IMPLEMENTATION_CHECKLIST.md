# Groceries 2.0 — Implementation Checklist

Derived from `BASELINE_AUDIT.md` and the owner's decisions of 2026-12-10.
IDs refer to the audit. Status: `[ ]` todo · `[x]` done in source · `[~]` partial · `⏳` needs Mac/Xcode verification.

## Owner decisions (2026-12-10)
1. Remove Vercel Analytics. 2. Fix parser ("and", "in/at/from", aliases) with regression tests. 3. Hosted links only on explicit user action; QR offline where possible. 4. 12-char CSPRNG share IDs, collision-safe, validated, rate-limited, old links preserved. 5. Shipping `.xcodeproj` is the source of truth. 6. Keep four tabs + design identity. 7. `/app` indexable with its own canonical; `/s/*` noindex. 8. Remove tracked logs/temporary artifacts, keep design references; no history rewrite.

## Shared wire contract (iOS ⇄ web)
- New long links: `https://smartgrocerylists.app/app#import=<standard base64, not percent-encoded>` (fragment never reaches the server).
- Decoders on both platforms accept: `#import=` and `?import=`; percent-encoded or raw; `+` turned into space; base64url (`-`,`_`, no padding).
- Slim item keys unchanged (`t,q,c,s,k`) plus optional `u` = quantity text (e.g. `"500 g"`). Old decoders ignore `u`.
- Limits: ≤ 50 items; name ≤ 200 chars; `u` ≤ 40; ids `c`/`s` ≤ 64 chars.
- Short links `/s/<id>`: new ids 12 chars; readers accept 6–12.

## Phase 1 — Data safety & critical fixes
- [ ] Replace-import: confirmation naming the destination list + Undo restore (iOS)
- [ ] Import with no lists creates a new list instead of discarding (B-8)
- [ ] Database error screen: Try Again, export data files, reset only after confirmation, and reset moves files aside instead of deleting
- [ ] Real backup & restore (JSON export/import, additive restore — never deletes)
- [ ] `VersionedSchema` V1 + migration plan matching the shipping schema ⏳ upgrade test from 1.0.1 store
- [ ] Web crash fixes: QR overflow (W-2), import validation (W-3), localStorage guard (W-8), error boundary
- [ ] Web "Replace my list" confirmation

## Phase 2 — Parser & sharing correctness
- [ ] "and" splitting protects grocery phrases / catalog items / store names (B-2)
- [ ] "in/at/from" only creates stores for known stores or store-like names (B-1)
- [ ] Trailing store alias doesn't eat food names ("brussels sprouts") (B-3)
- [ ] Learned rules: whole-word matching; record only on explicit category change (B-4)
- [ ] Deterministic category ties (B-5)
- [ ] Quantity parser: "1 milk", "1/2 lb ham", "size 3" (B-11)
- [ ] Unit quantities survive links (`u` key) (B-6)
- [ ] Unicode-safe links both directions (B-9)
- [ ] Short-link failures show a message (B-7)
- [ ] Share sheet uploads only on explicit Share Link tap; QR offline when it fits (B-10)
- [ ] QR scanner recognizes codes without tapping (U-5)
- [ ] ShareLinkService builds payload on main actor; items in sort order
- [ ] Share API: 12-char ids, `nx` collision retry, validation, 400/413, rate limiting, noindex
- [ ] Remove Vercel Analytics; privacy policy + README accuracy
- [ ] Regression tests (XCTest ⏳; web `node --test` runnable)

## Phase 3 — Existing UX fixes
- [ ] Dark-mode contrast of undo banner / toast (U-1)
- [ ] Stores/Categories progress counts include completed items (U-2)
- [ ] Custom store display names (U-3)
- [ ] Edit sheet preview follows draft name (U-4)
- [ ] Duplicate custom category feedback (U-6)
- [ ] Focused "Picked up" header accessibility (U-7)
- [ ] Duplicate menu actions (U-8)
- [ ] Fix multi-delete undo (B-13), then evaluate exposing selection, bulk actions, reorder, filters

## Phase 4 — Modernization & features
- [ ] Quick-add keyboard retention, batch feedback, layout stability
- [ ] Search, duplicate detection, recent groceries (history model), repeat shopping

## Phase 5 — Release
- [ ] `PrivacyInfo.xcprivacy`
- [ ] Reconcile `project.yml` / remove stale generator against shipping project
- [ ] SEO: sitemap, canonical, robots, 404s, metadata
- [ ] Repo cleanup
- [ ] ⏳ Xcode build + XCTest, simulator screenshots, upgrade test, VoiceOver/Dynamic Type, App Store assets
