# Groceries 2.0 — Baseline Audit

**Date:** 2026-12-10 · **Baseline commit:** `3e6e06c` (main, 2026-07-07) · **Shipping version:** iOS 1.0.1 (build 4), App Store ID 6785659442
**Status:** Phase 1 checkpoint — no product code has been changed. This document needs owner review before UI work begins.

---

## 0. How this audit was done, and what it could not verify

| Check | Status |
|---|---|
| Full static read of iOS Models, Persistence, Services, ViewModels, Views, Components, DesignSystem, Tests | ✅ Done |
| Full static read of web app (`src/`), marketing pages (`public/`), Vercel functions (`api/share`), `vercel.json`, `vite.config.js`, scripts | ✅ Done |
| `npm ci` + `npm run build` | ✅ **Ran — succeeded** (296.7 kB JS / 92 kB gzip, 17 precache entries) |
| `npm run verify-category-detection` | ✅ **Ran — 35/35 pass** |
| `npm run verify-product-resolution` | ✅ **Ran — 21/21 pass** |
| `npm audit` | ✅ Ran — 19 findings (1 critical), **all dev/build tooling**; `--omit=dev` = 0 |
| iOS build (`xcodebuild`) | ❌ **Not run** — Linux container, no Xcode, no Mac attached |
| iOS XCTest suite | ❌ **Not run** — same reason. One test is traced statically as failing (see B-12) |
| Simulator launch / baseline screenshots (light + dark) | ❌ **Not captured** — no simulator |
| Running Swift parsers on Linux | ❌ Not possible — Swift toolchain download host is blocked by this environment's network policy |
| VoiceOver / Dynamic Type / contrast on device | ❌ Not verified; accessibility findings below are from code |

Everything labelled **Confirmed** below was traced through the source to concrete inputs → wrong behaviour, and the key ones were re-checked by hand. "Confirmed" here means *confirmed by code reading*, not by running the app. Items needing a device are labelled **Likely**.

**Required before any UI change:** build + run the existing XCTest suite and capture baseline screenshots on a Mac (`GroceryListiOS/scripts/capture_screenshots.sh` exists for this).

---

## 1. Existing functionality

### iOS (SwiftUI + SwiftData, iOS 17.0, iPhone portrait + iPad all orientations)
- **Tabs:** Lists · Stores · Categories · More (`Views/MainTabView.swift`).
- **My Lists:** active-list card, other lists, starter templates, context menu (duplicate, rename, color/icon).
- **List detail:** natural-language quick add with live "Will add:" preview; multi-item input (comma / newline / " and "); quantity parsing (`2 milk`, `2x milk`, `milk x2`, `2 lb chicken`, `1 dozen eggs`); store tagging (`@costco`, `from/at/in <store>`, trailing store name); auto category (17 categories, ~1,400 keywords incl. strong Indian/Asian coverage); learned category corrections; "To Get" / "Picked up" sections; swipe-to-delete with 3.5 s single undo; quantity stepper; options sheet (clear completed, delete list, share).
- **Stores / Categories tabs:** active list grouped by store / category → drill-in to **Focused Shopping** (store → grouped by category, category → grouped by store) with a contextual, pre-filled add bar.
- **Item editing:** name, quantity, unit text, category, store, notes (`EditItemSheet`).
- **Sharing:** copy as text; short link `/s/<id>` via `/api/share` (90-day TTL); long link `/app?import=<base64>`; `GLIST1:` compressed code; QR display; QR scan (VisionKit DataScanner); paste import; universal links (AASA covers `/s/*`, `/app?import=`).
- **More:** custom stores & categories (create only), alternate app icons (6), haptics toggle, about, feedback, privacy.
- **Onboarding:** 4 pages, Skip on every page, completion in UserDefaults `hasCompletedOnboarding`.
- **Assets:** 148 image sets — 63 product photos, 17 category illustrations, 46 store logos, 3 empty-state illustrations, 4 onboarding images (with dark variants), 6 app-icon sets.

### Web
- `/` marketing homepage (`public/home` copied to `dist/index.html` by `scripts/finalize-dist.mjs`).
- `/app` React 18 PWA (notepad aesthetic, localStorage, text/link/QR sharing, `?import=`/`#import=` import).
- `/privacy`, `/support`, `/s/<id>` (client-rendered share landing page), `/api/share` (POST) and `/api/share/:id` (GET) on Vercel KV.

### Not present despite README claims
README lists features that are **not reachable or not implemented** in iOS: All/Store/Category filter modes in list detail, selection mode, reorder, **JSON backup & restore / `BackupExportService`**, "Reorder Categories", "Reset onboarding". README also says "39 stores" (actual: 46) and "your data never leaves your device / zero tracking" (inaccurate — see §7).

---

## 2. Confirmed bugs

### iOS — data, parsing, sharing
| ID | Bug | Evidence |
|---|---|---|
| B-1 | **"tuna in water" creates a permanent custom store named "Water".** Any `X in/at/from Y` is treated as an explicit store; unknown `Y` becomes a persisted `GroceryStore`. Also "chicken in curry sauce" → store "Curry Sauce". | `StoreDetectionService.swift:170` regex `^(.+?)\s+(?:from\|at\|in)\s+(.+)$`; `ItemInputParser.swift:40-41`; `GroceryItemService.swift:80-82` → `StoreService.ensureCustomStore` |
| B-2 | **" and " always splits items.** "half and half" → 2× "half"; "mac and cheese" → "mac" + "cheese"; "Stop and Shop" not protected. | `MultiItemInputParser.swift:68` |
| B-3 | **Trailing food words that equal store aliases are stripped as stores.** "brussels sprouts" → item "brussels" @ Sprouts; "bean sprouts" → "bean" @ Sprouts. | `StoreAliasService.swift:48,120` (`hasSuffix(alias)`) |
| B-4 | **Learned category rules match by raw substring and beat keyword detection.** Rule "tea"→drinks makes "steak" drinks; "ham" makes "shampoo" meat. Rules are recorded on every Edit-sheet save with a non-misc category, even if the category wasn't touched, so pollution accumulates silently. | `CategoryLearningService.swift:64`; precedence `CategoryDetectionService.swift:9-11`; `GroceryItemService.swift:235` |
| B-5 | **Non-deterministic category for keywords in two categories** (pepper, rosemary, thyme, beef jerky, canned tuna): first match while iterating a Swift `Dictionary`, whose order is randomized per launch. | `CategoryDetectionService.swift:90-97` |
| B-6 | **Long links / QR lose unit quantities:** "500 g paneer" is shared as "500x paneer"; "2 lb chicken" as "2x chicken". The slim payload has no quantity text. Hits the QR (uses the long link until the short link resolves) and every short-link failure fallback. | `ListCodec.swift:69-91`; `QuantityParserService.swift:22,59` |
| B-7 | **Failed short-link imports are silent** (offline, expired after 90 days, invalid id) — nothing is shown. | `ImportCoordinator.swift:11-23`; result discarded at `AppRootView.swift:32-36` |
| B-8 | **Universal-link import is discarded when the user has no lists** ("Create a list before importing." then `clearPending()`), even though `GroceryListService.importSharedList` can create one. | `AppRootView.swift:64-68` |
| B-9 | **iOS → web long links break for non-ASCII/emoji names.** Standard base64 `+` is not percent-encoded by `URLQueryItem`; web `URLSearchParams.get` turns `+` into space → decode fails. (e.g. `[{"t":"牛奶"}]` → `W3sidCI6IueJm+WltiJ9XQ==`.) | `ListCodec.swift:134`; `src/utils.js:72,94-95` |
| B-10 | **Opening the Share sheet uploads the list** (POST to `/api/share`, stored 90 days) before the user picks any share option; a new record every open. Contradicts in-app privacy copy "Lists are only shared when you choose to share them." | `ShareListSheet.swift:73-75` |
| B-11 | **Quantity parser edge cases:** "1 milk" keeps name "1 milk" (qty 1 rejected); "pampers size 3" → "pampers size" ×3 (and categorized produce via fuzzy "peppers"); "1/2 lb ham" → no quantity. | `QuantityParserService.swift:16-39` |
| B-12 | **A unit test fails as written** (traced, not run): records a rule with `categoryId: "misc"` then asserts rules are non-empty, but `record` returns early for misc. | `AuditFixTests.swift:279-280` vs `CategoryLearningService.swift:22` |
| B-13 | *(Latent — code currently unreachable)* Multi-select delete snapshots only the last item, so Undo restores 1 of N while the toast says "Deleted N items". Will become live if selection mode is re-enabled. | `ListDetailViewModel.swift:154-162` |

### iOS — UI
| ID | Bug | Evidence |
|---|---|---|
| U-1 | **Undo banner and share toast unreadable in dark mode:** white text on `AppColors.ink`, which is `#F5F5F7` in dark mode. | `UndoBanner.swift:11,18,30,50,55`; `ShareListSheet.swift:65,68`; `AppColors.swift:8` |
| U-2 | **Stores and Categories tab progress bars are always empty** and "picked up" never shows: completed items are excluded (`includeCompleted: false`; `showCompletedInStoreView` defaults false with no UI). A group disappears once all its items are checked. | `CategoriesTabView.swift:18`; `StoreTabView.swift:30`; `AppSettings.swift:64`; `AppCardStyle.swift:457` |
| U-3 | **Custom store names render as slugs** ("Local-Market") in rows, VoiceOver labels and focused-shopping headers — `storeLabel` only knows seed stores. | `SeedData.swift:71-77`; `StoreService.swift:159-163` |
| U-4 | **Edit Item preview shows the old product photo after renaming** (visibility uses `draft.name`, image uses saved `item`). | `EditItemSheet.swift:177-188` |
| U-5 | **QR scanner only fires when the user taps the code** (`didTapOn` implemented, `didAdd` not), with no on-screen hint. | `QRScannerScreen.swift:153` |
| U-6 | **Adding a duplicate custom category closes the sheet as if successful**; an all-symbol name silently does nothing. (Store sheet correctly shows an error.) | `CategoryService.swift:72-74`; `AddCustomCategorySheet.swift:177` |
| U-7 | Focused-shopping "Picked up" header has no VoiceOver label / expanded state (list detail's equivalent does). | `FocusedShoppingView.swift:362-377` vs `AllItemsListContent.swift:92-94` |
| U-8 | "Rename" and "Change Color & Icon" context-menu actions open the identical sheet. | `MyListsView.swift:181-190` |

### Web / API
| ID | Bug | Evidence |
|---|---|---|
| W-1 | **PWA `start_url` `/app` is outside `scope` `/app/`** → browsers ignore scope; SW (scope `/app/`) doesn't control `/app`, so an installed PWA launched offline at `/app` gets no service worker. | `vite.config.js:78-79`; `scripts/finalize-dist.mjs:41` |
| W-2 | **Web QR crashes the whole app for lists over ~25 items** ("code length overflow", no try/catch, no error boundary). Measured: 20 items OK, 30 and 50 throw. | `src/components/QRModal.jsx:9-11`; `src/GroceryList.jsx:212-222` |
| W-3 | **Crafted `?import=` link crashes the web app on every load of that URL** — `decodeList` doesn't validate types (`{"t":{"a":1}}` passes), then `text.toLowerCase()` throws before `replaceState`. No item cap (10,000 decoded fine). | `src/utils.js:70-85`; `GroceryList.jsx:59-62`; `itemIcons.js:286` |
| W-4 | **Sitemap lists the homepage twice**; `/app` missing. | `public/sitemap.xml:4,10` |
| W-5 | `/s/` page Smart App Banner `app-argument` points to the root, losing the share id. | `public/s/index.html:21` |
| W-6 | Malformed JSON to `POST /api/share` returns 500 instead of 400. | `api/share/index.js:39,68` |
| W-7 | Web app can't open `/s/<id>` short links (`fetchSharedListById` / `extractShortShareId` are dead code); non-iOS recipients have no import path. | `src/utils.js:24-55`; `GroceryList.jsx:6` |
| W-8 | Unguarded `localStorage.getItem("onboarding-done")` → app fails to render where storage is blocked. | `src/GroceryList.jsx:37` |

### Build / project configuration
| ID | Bug | Evidence |
|---|---|---|
| P-1 | **Three conflicting project definitions.** The committed `.pbxproj` is the truth (bundle `com.krishnasathvik.grocerylistapp`, team `766WG2GGCA`, display "Smart Groceries", build 4, camera usage string, associated-domains entitlement). `project.yml` lacks the test target, entitlements, team, camera string and says display "Groceries". `scripts/generate-xcodeproj.py` would write bundle `com.grocerylist.app`, "Grocery List", build 1. **Regenerating from either would break QR scanning, universal links, or App Store identity.** | `GroceryListiOS/project.yml`; `scripts/generate-xcodeproj.py:205-206`; `project.pbxproj:943-959` |
| P-2 | `package.json` `generate-app-preview*` scripts `cd remotion-demo`, which doesn't exist. | `package.json` |

---

## 3. UX friction

**My Lists / navigation**
- Active list is reached by Lists tab → tap card; selected tab and navigation path are not restored; no Home Screen quick action; Stores/Categories have no "open list" control.
- *Likely:* active list is a plain UserDefaults value nobody observes, so Stores/Categories can show the previous active list until some data changes (`AppSettings.swift:80-83`, `StoreTabView.swift:12`).
- No delete/archive in the My Lists context menu (only inside list options).

**List Detail (highest priority)**
- *Likely:* keyboard closes after each add — the draft clears but focus isn't re-asserted (`ListDetailView.swift:61-63`).
- Layout jumps: helper text appears on focus, detection preview grows up to 5 lines while typing, empty illustration → list swap on first item.
- Batch add gives only a haptic — no "Added 3 items", no scroll to new items.
- No duplicate check on add or import-add (`GroceryItemService.addItems`).
- No search; filter/grouping (`FilterPillBar`), selection mode, bulk actions and reorder **exist in code but are not wired up**.
- Undo: one level, 3.5 s, second delete replaces first, Clear Completed has no undo, no VoiceOver announcement, can restore into the wrong list if you switch lists within 3.5 s.
- Checked items jump to "Picked up" immediately; only the 44 pt circle toggles (row tap does nothing); every row shows a "1" stepper; unit-quantity items ("2 lb") have no usable stepper (`updateQuantity` silently no-ops).
- Options sheet has a fixed computed height → clips at large Dynamic Type (`ListDetailHeader.swift:158-162`).
- *Likely:* view model held as a plain property instead of `@State`, so draft text / undo / hide-completed can reset on parent re-render (`ListDetailView.swift:15,35-37`).

**Stores / Categories**
- No reorder UI for categories; no edit/delete for custom stores or categories (create-only, and only from More).
- Reassigning an item's category/store requires opening Edit Item.
- Card titles truncate to 1 line.

**Focused Shopping**
- No keep-screen-awake. No item editing (`onEdit` is a no-op). Rows jump between sections on check-off.

**Item editing**
- Cancel discards edits without confirmation; no sheet uses `interactiveDismissDisabled`, so swipe-down loses input.
- Pickers: Cancel and Done behave the same (tapping a row already applies).

**Share / Import**
- **"Replace Current List" is one tap, irreversible, and doesn't name which list it will wipe** (`ImportConfirmSheet.swift:64-66`; target resolved at `AppRootView.swift:70-74`; hard delete in `ListImportService.swift:28-32`).
- The two import paths behave differently: deep link → add/replace into "current list"; More → Import → always new list.
- After import, the app doesn't open the list. Paste preview shows only 5 items. Success alert fires during sheet dismissal and may not appear.

**Onboarding / Settings**
- 4 pages with Skip is reasonable; no swipe between pages; onboarding completion is written in two places (`OnboardingView.swift:49`, `AppRootView.swift:8,27`) — same key, so upgrades are safe.
- App-icon copy says "physical iPhone" though iPad is supported.

---

## 4. Design inconsistencies (within the existing identity)
- Tokens bypassed: 75 literal `cornerRadius:` values (8/10/11/12/14/18) alongside `AppSpacing` radii; 60 `.font(.system(size:))` across 35 files; 6 inline hex colors outside `AppColors`; several unused tokens.
- Card/field styling hand-copied in ~15 places instead of `.appCard()`; two swatch-picker implementations; AddCustomStoreSheet vs AddCustomCategorySheet are near-duplicates with different error handling; ImportConfirmSheet has two Cancel buttons; disabled buttons dimmed twice.
- Detail screens draw a custom header/back button; settings use the system nav bar.
- **Dark mode:** category pastel tints have no dark variants; `accentCTA` is fixed navy and nearly vanishes on `#000`/`#111114`; empty-state illustrations have no dark versions; app icon has no dark/tinted variant.
- An extra 88 pt of bottom spacing under every iPhone tab screen.
- No Liquid Glass / iOS 26 adoption. `AppAppearance` forces an opaque-ish blurred tab bar (0.92 alpha) that would override the system glass tab bar when built with the iOS 26 SDK — this needs a deliberate decision, not a silent change.

---

## 5. Accessibility gaps (from code; not verified on device)
- Counts: 64 `accessibilityLabel`, 2 `accessibilityAction`, **0** `accessibilityAdjustableAction`, **0** announcements, **0** `@ScaledMetric`.
- **Fixed-size text that ignores Dynamic Type:** 11 pt badge token, 12 pt stepper value / 9 pt glyph, 12 pt swipe "Delete", fixed UIFont sizes in nav/tab appearance, fixed 52 pt primary button height; `minimumScaleFactor` used where wrapping is needed.
- **Tap targets < 44 pt:** quantity stepper (~35×28 effective), Undo (~24 pt tall), onboarding Skip (~33 pt), color swatches (32–34 pt), "Picked up" headers.
- **Unlabelled controls:** list color swatches and icon buttons, store color buttons, category colors read as hex ("Color #4A7C59"), haptics `Toggle("")`, store logos.
- **Contrast:** completed item text `#9CA3AF` on `#F3F4F6` ≈ 2.3:1; plus U-1 (dark-mode banners).
- *Likely:* VoiceOver may be unable to check items off (check button hidden; action sits on a `.contain` container) and may hear a "Delete" button under every row (`SwipeToDeleteRow` always renders it unhidden).
- Reduce Motion is largely respected (25 checks); a few unguarded animations (`QuickAddBar.swift:51`, `OnboardingTheme.swift:95`).
- **Web:** 34 `<button>`s, 0 `aria-label`s; modals lack `role="dialog"`/focus trap/Escape; viewport sets `user-scalable=no` (blocks zoom, WCAG 1.4.4).

---

## 6. Performance concerns
- `SeedData.loadStoreDefinitions()` / `loadCategories()` **re-read and decode bundle JSON on every call** with no cache — called from row bodies, logo views, accessibility text and grouping (`SeedData.swift:32-36,62-69`).
- Per-row SwiftData fetches: `ConfigurableItemRow` fetches all stores and categories per row; `StoreService.label/colorHex/iconSymbol` each fetch all stores.
- Per keystroke: detection preview fetches learning rules + stores and runs Levenshtein fuzzy matching across the catalog.
- Stores/Categories cards render every item in a non-lazy `VStack`.
- First thumbnail/logo render scans every pixel on the main thread before caching (`CatalogBadgeImage.swift:35-84`).
- None of these were measured; they matter most for the "hundreds of items" test case.

---

## 7. Data, privacy & security risks

**Data safety (iOS)**
- **No `VersionedSchema` / `SchemaMigrationPlan`.** Additive optional/defaulted properties or new models will lightweight-migrate; anything else fails container load and drops the user on the error screen.
- **That error screen's only action is "Reset Local Data"**, which deletes `default.store` + WAL/SHM with no confirmation, no export, no retry (`ModelContainerSetup.swift:21-33`, `ModelContainerErrorView.swift:40-44`). It is not automatic, but a failed 2.0 migration would funnel users straight to it.
- **No backup/restore exists** (README claims otherwise).
- Hard deletes everywhere: list delete cascades; Clear Completed hard-deletes; only single-item undo.
- `ShareLinkService.createShortLink` reads main-context SwiftData models off the main actor (data race under strict concurrency). Share payloads iterate `list.items` unsorted.
- *Risk:* renaming an item in Edit re-runs category detection unless the category was changed in the same session, which can override an earlier explicit choice.

**Share API (`api/share`)**
- IDs: 6 chars from a 55-char alphabet ≈ **34.7 bits**, with modulo bias; **no collision check** (`kv.set` without `nx`) → a collision silently overwrites another user's list.
- **No rate limiting**, `Cache-Control: public` on GET, and `/s/` pages are **indexable** → lists are enumerable in practice.
- Validation covers only `name` and `item.name`; other fields stored as-is, any type/size; no field length caps; body bounded only by the platform (~4.5 MB) for 90 days.
- Logs don't include list contents (good). TTL (90 days) matches privacy policy but is never shown to users; iOS ignores `expiresInDays`.
- `@vercel/kv` is deprecated (Vercel KV → Upstash Redis via Marketplace); migration needed.

**Privacy disclosure accuracy**
- **Vercel Web Analytics ships in the web app** (`src/main.jsx:3,9`) but the privacy page says no third-party analytics and the README says "no tracking / data never leaves your device".
- Web share links put the whole list in a **query string** (`/app?import=`), which reaches server logs (README still says hash).
- Privacy policy is iOS-only; doesn't cover the web PWA or Google Fonts (loaded on every page).
- B-10: iOS uploads on Share-sheet open, contradicting "only shared when you choose".

**Release compliance**
- **No `PrivacyInfo.xcprivacy`** in the app target, while the app uses `UserDefaults` (a required-reason API; 22 usages). Needs to be added before the next submission.

---

## 8. Features worth adding (mapped to the brief, with what exists today)

| Feature | Today | Implication |
|---|---|---|
| **Recent items** | No history. `GroceryItem` has `createdAt`/`completedAt`/`normalizedName`/`categoryId`/`storeId`, but Clear Completed and delete are hard deletes; `isArchived` exists but is never set. `CategoryLearningRule` is only written on edits. | Needs a small, additive history model (e.g. `PurchaseHistoryEntry` keyed by normalized name, bounded count) — existing records don't survive long enough. Requires a V1 `VersionedSchema` first. |
| **Repeat shopping** | Only "Duplicate List". | Build on the history model + existing `duplicateList`/import-preview UI; preview with per-item selection. |
| **Duplicate detection** | None (add, import-add, assign). | Use `normalizedName` (+ simple plural/alias normalization) per list; prompt add-again / merge quantity / cancel; respect variants and units. |
| **Search** | None in list detail (only `.searchable` over lists in `AssignToListSheet`). | `.searchable` over the current list's items, honoring sections. |
| **Quick open active list** | — | Restore tab/path; observable active list; optional Home Screen quick action (P2). |
| **Keep screen awake** | `isIdleTimerDisabled` unused. | Opt-in setting in Focused Shopping. |
| **Revive existing dead code** | Selection mode, bulk move/delete, reorder, filter pills, inline category/store chips are implemented but unreachable. | Cheaper than new code; fix B-13 when reviving. |

Future (document only, per brief): widgets, App Shortcuts/Siri, barcode scanning, household sync, pantry, price comparison, AI.

---

## 9. Must not change

- **Visual identity:** navy ink `#1A1F36`, sage `#4A7C59`/`#5E9A6E`, grays `#F5F5F7`/`#111114`, borders `#E5E7EB`/`#38383A`, mint hero `#E8F5EC`, category pastel set; continuous-corner cards (16/18) with 1 pt border + soft shadow; capsule quick-add bar; SF Rounded titles.
- **Imagery:** all 148 asset sets (product photos, category illustrations, store logos, onboarding art, 6 app icons + alternate icon names).
- **Structure:** 4 tabs with current icons; active-list card + starter templates; "To Get" / "Picked up"; focused-shopping cross-grouping; live "Will add:" preview.
- **Persisted identifiers:** UserDefaults keys (`hasCompletedOnboarding`, `activeListId`, `customCategories`, `categoryOrder`, …); `@Model` class/property names and types; default store location/config name; category and store id strings stored on items.
- **Wire formats in circulation:** slim JSON keys `t/q/c/s/k`; `GLIST1:` v1; `/app?import=` and `#import=` acceptance; `/s/<id>`; `/api/share` payload fields; `smartgrocerylists.app` + AASA paths. (B-6/B-9 must be fixed **additively**, e.g. an optional new key, URL-safe encoding with tolerant decoding.)
- **App identity:** bundle id `com.krishnasathvik.grocerylistapp`, team `766WG2GGCA`, associated-domains entitlement, App Store ID 6785659442.

---

## 10. Repo hygiene (low priority, noted for completeness)
- Committed artifacts: `qr-modal.png`, `.playwright-mcp/` logs, `.product-sources/` (22 MB), `GroceryListiOS/DesignReferences/` (~25 MB of reference PNGs). `.git` is 187 MB.
- No CI (`.github/` absent); the two web verify scripts and XCTest never run automatically.
- Orphans: `public/site.webmanifest`, `public/marketing/footer.html`, `src/components/Pagination.jsx`, ~12 unused SwiftUI views/components.
- No security headers in `vercel.json` (CSP, `X-Content-Type-Options`, `Referrer-Policy`); unknown URLs return 200 with the homepage (soft 404s).

---

## 11. Proposed next phases

1. **Safety net first (no behavior change):** add `VersionedSchema` V1 matching today's exact schema; add `PrivacyInfo.xcprivacy`; make the generated project reproducible from one source (P-1); regression tests pinning current parser behavior plus failing tests for B-1…B-11; fix B-12. Run XCTest on a Mac and capture baseline screenshots.
2. **P0 fixes:** data-safety (replace-import confirmation + undo, safer error screen with export-before-reset), dark-mode banners (U-1), progress bars (U-2), slug labels (U-3), share-on-open (B-10), share link encoding/quantity (B-6, B-9), silent import failures (B-7, B-8), web crashes (W-2, W-3, W-8), PWA scope (W-1).
3. **P0 List Detail flow:** keyboard retention, layout stability, batch feedback, undo, check-off behavior, accessibility of rows/stepper.
4. **P1 features:** search → duplicate detection → recent items (history model) → repeat shopping; revive selection/reorder.
5. **P1 hardening & release:** share API (longer IDs, `nx`, rate limiting, validation, noindex, KV migration), privacy-policy/README corrections, SEO fixes, App Store assets from real simulator captures.

## 12. Decisions needed from the owner before proceeding

1. **Web analytics:** keep Vercel Analytics and disclose it (and strip `import` params), or remove it?
2. **Parser behavior:** OK to change "and"-splitting and "in/at/from" store detection (e.g. only treat as a store when it matches a known/custom store; protect common phrases like "half and half", "mac and cheese")? This changes existing user-visible behavior.
3. **Share links:** create the short link only when the user taps Share Link / QR (not on sheet open)? QR would appear after a brief delay.
4. **Share IDs:** lengthen new IDs to 10–12 chars (old 6-char links keep working)?
5. **Project source of truth:** keep the hand-maintained `.pbxproj` and delete `generate-xcodeproj.py`, or adopt `project.yml`/XcodeGen fully?
6. **iOS 26 tab bar:** keep the current custom tab-bar appearance, or let the system Liquid Glass tab bar show when built with the iOS 26 SDK (behind availability)?
7. **`/app` indexing:** should the web app be in the sitemap, or `noindex` it and keep only marketing pages indexed?
8. **Repo cleanup:** OK to remove committed screenshots/logs/reference images from the tree (history size won't shrink without a rewrite, which I would not do)?
