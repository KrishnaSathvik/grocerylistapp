# Groceries 2.0 — Test Report

Environment: Linux cloud container, Node 22, Chromium + Playwright. **No macOS, Xcode or Swift toolchain** (download.swift.org is blocked by the network policy).

## Run and passing (web)
| Check | Result |
|---|---|
| `npm test` (`node --test`) | **84 / 84 pass**: 57 share-API (`api/_lib/share.test.js`), 27 codec (`src/shareCodec.test.js`) |
| `npm run build` | passes; `finalize-dist` reports homepage at `/`, web app at `/app` |
| `verify-category-detection` | 35 / 35 |
| `verify-product-resolution` | 21 / 21 |
| `dist/` inspection | manifest scope and start_url `/app`; SW registered with scope `/app`; precache app-only; 404, sitemap and robots present; AASA is valid JSON |
| Playwright smoke against `vite preview` | 36 / 36 checks. Covered: import with bad and garbage payloads, `?import=` containing `+`, QR at 40, 50 and 60 items, the Replace confirmation, `?share=` with a mocked API (200 and 404), corrupt localStorage, homepage forwarding, `/s/` noindex, layout at 360 px |

The web checks were re-run after the commits landed; the results match.

## Written but NOT run (iOS XCTest) ⏳
211 test functions exist in `GroceryListTests`. New or changed in this branch:
- `DataSafetyTests` (9): replace and undo, backup round trip and additive restore, store files moved aside.
- `ParserRegressionTests` (16): "and" phrases, in/at/from, aliases, learned rules, ties, quantities.
- `ListCodecTests` (+11, 27 total): fragment URL, `u` round trip, sort order, `+` as space, base64url, percent-encoding, pasted fragment link, caps, sanitizing, short-id validation, QR length.
- `UXFixTests` (9): U-1 contrast, U-2 grouping, U-3 labels, U-6 duplicates, B-13 undo, reorder, corrected-category rename.
- `Phase4Tests` (23): quick-add feedback and compact preview, duplicate keys and flows, search matching, Recent Groceries (persistence, bound, merge, corruption quarantine, clear deletes the file, accidental-check revert, same-named item on another list, list deletion, restore merge, old backups), add from Recent Groceries.
- `ReleaseHardeningTests` (9): check-off settling, duplicate-safe import (checked-off imports ignored), duplicate-safe move.
- Updated: `QuantityParserServiceTests.testLeadingOneIsQuantityOfOne`; `AuditFixTests` learning reset (fixes B-12).

**None of these have been compiled or executed.** The code was reviewed by reading only. Expect some compile fixes on the first Xcode build.

## Not verified — needs Mac / device / deploy
- Xcode build of the app and test targets; the full XCTest run.
- Upgrade test: a 1.0.1 store opened by this build (VersionedSchema V1 must match exactly).
- Simulator screenshots in light and dark mode (U-1, U-2, share sheet, import sheet, backup screen, selection and reorder bar).
- QR on a device: offline QR scan of a 40–50 item list; auto-pickup without a tap.
- Universal links for `#import=` fragment links. This needs the AASA deployed, and iOS fetches it at install time.
- VoiceOver and Dynamic Type for the new controls (selection/reorder bar, search field, recent chips, duplicate alerts, import duplicates card, move alert).
- Check-off settling timing and animation on a device (1.2 s hold; Reduce Motion).
- The full step-by-step list is in `RELEASE_VALIDATION.md`.
- Keyboard staying up after Return in quick add (focus re-assert timing is device-dependent).
- Vercel-only behaviour: real KV rate limiting and `nx`, `404.html` serving, headers, rewrites.
- Safari smart-banner `app-argument` set by script.
- `xcodegen generate` from the reconciled `project.yml`.

## Known gaps (not fixed)
- "salt and pepper" still splits into two items. That is intentional for now; it is a product decision.
- The web `parseQty` keeps "1 milk" as the name "1 milk", while iOS now gives "milk".
- The catalog has fuzzy gaps (for example, "pampers" → produce on both platforms).
- `@vercel/kv` is deprecated upstream; plan a migration to Upstash Redis.
- 19 `npm audit` findings, all in dev tooling.
