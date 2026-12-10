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
- [x] Replace-import: confirmation naming the destination list + Undo restore (iOS) — `e1f1a1c` ⏳
- [x] Import with no lists creates a new list instead of discarding (B-8) — `e1f1a1c` ⏳
- [x] Database error screen: Try Again, export data files, reset only after confirmation, files moved aside not deleted — `a454863` ⏳
- [x] Real backup & restore (JSON export/import, additive restore — never deletes) — `8159ee6` ⏳
- [x] `VersionedSchema` V1 + migration plan matching the shipping schema — `a454863` ⏳ upgrade test from a 1.0.1 store
- [x] Web crash fixes: QR overflow (W-2), import validation (W-3), localStorage guard (W-8), error boundary — `ce1dd64`
- [x] Web "Replace my list" confirmation — `ce1dd64`

## Phase 2 — Parser & sharing correctness
- [x] "and" splitting protects grocery phrases / catalog items / store names (B-2) — `8713bf1` ⏳
- [x] "in/at/from" only creates stores for known stores or store-like names (B-1) — `8713bf1` ⏳
- [x] Trailing store alias doesn't eat food names ("brussels sprouts") (B-3) — `8713bf1` ⏳
- [x] Learned rules: whole-word matching; record only on explicit category change (B-4) — `8713bf1` ⏳
- [x] Deterministic category ties (B-5) — `8713bf1` ⏳
- [x] Quantity parser: "1 milk", "1/2 lb ham", "size 3" (B-11) — `8713bf1` ⏳
- [x] Unit quantities survive links (`u` key) (B-6) — iOS `3478079` ⏳, web `ce1dd64`
- [x] Unicode-safe links both directions (B-9) — iOS `3478079` ⏳, web `ce1dd64`
- [x] Short-link failures show a message (B-7) — `e1f1a1c` ⏳
- [x] Share sheet uploads only on explicit Send Link; QR offline when it fits (B-10) — `3478079` ⏳
- [x] QR scanner recognizes Groceries codes without tapping (U-5) — `3478079` ⏳ device test
- [x] ShareLinkService builds payload on main actor; items in sort order; payload clipped to server limits — `3478079` ⏳
- [x] Share API: 12-char ids, `nx` collision retry, validation, 400/413, rate limiting, noindex — `597a33f` ⏳ live KV
- [x] Remove Vercel Analytics; privacy policy + README accuracy — `e5987ef`; in-app privacy text `3478079`
- [~] Regression tests: web `node --test` 84/84 run; XCTest written ⏳ not run

## Phase 3 — Existing UX fixes
- [x] Dark-mode contrast of undo banner / toasts (U-1) — `324a238` ⏳ screenshot
- [x] Stores/Categories progress counts include completed items (U-2) — `c03a1eb` ⏳
- [x] Custom store display names (U-3) — `b03b805` ⏳
- [x] Edit sheet preview follows draft name (U-4) — `79cae8c` ⏳
- [x] Duplicate custom category feedback (U-6) — `79cae8c` ⏳
- [x] Focused "Picked up" header accessibility (U-7) — `79cae8c` ⏳ VoiceOver
- [x] Duplicate menu actions merged (U-8) — `79cae8c`
- [x] Multi-delete undo (B-13); Select Items + Reorder Items exposed via List Options — `f5ddf81` ⏳
- [ ] **Decision:** filter pills (All / By Store / By Category) in list detail — left unexposed (duplicates the Stores/Categories tabs)

## Phase 4 — Modernization & features
- [x] Quick add keeps the keyboard up; batch toast + VoiceOver announcement; stable helper/preview slot — `26e6524` ⏳
- [x] Duplicate detection on quick add (open items, simple plurals; Add Again / Add Only New / Cancel) — `ae6857c` ⏳
- [x] Search within a list (header button; name, notes, quantity, category, store) — `e8280d9` ⏳
- [x] Recent Groceries: on-device list of recently checked-off items (JSON file, 300 max), quick-add chips, Add Recent Groceries picker, backup + clear (not a purchase history, not a repeat-trip flow) — `c96a7f2`, review fixes `8b36473` ⏳
- [x] Recent Groceries renamed (no "purchase" wording) and storage hardened: atomic protected writes, corrupt file moved aside, Clear deletes the file, accidental check taken back — `0167da2` ⏳
- [x] Check-off no longer jumps: a checked row stays in place ~1.2 s, then moves to Picked up (all list views + Focused Shopping) — release hardening ⏳
- [x] Duplicate-safe shared-list import (opt-in "Don't add these again", off by default) and Move to list (Move All / Move Only the Others / Cancel); nothing merged or discarded — release hardening ⏳
- [x] Whole-row tap evaluated and **not** adopted (accidental check-offs) — see `RELEASE_VALIDATION.md`
- [ ] Deferred: unit-quantity stepper; keep-screen-awake in shopping (no confirmed defect)

## Phase 5 — Release
- [x] `PrivacyInfo.xcprivacy` — `6bef40c` ⏳ App Store Connect privacy labels must match
- [x] Reconcile `project.yml`; stale `generate-xcodeproj.py` removed — `6bef40c` ⏳ `xcodegen` not run
- [x] SEO: sitemap, canonical, robots, 404, `/s/` noindex, metadata — `3ad6aa5` ⏳ Vercel preview
- [x] Repo cleanup (Playwright logs, stray screenshot) — `4383980`
- [x] Release-validation checklist written — `RELEASE_VALIDATION.md`
- [ ] ⏳ **Next milestone:** work through `RELEASE_VALIDATION.md` in Xcode: build + XCTest, upgrade test from 1.0.1, device flows, screenshots, VoiceOver/Dynamic Type, version bump
- [ ] Deploy web/API (needs owner approval) · submit iOS build (needs owner approval)
