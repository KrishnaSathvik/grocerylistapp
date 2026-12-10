# Groceries 2.0 — Technical Changes

Branch `claude/great-clarke-pw0uvu`. Audit IDs refer to `BASELINE_AUDIT.md`; status lives in `IMPLEMENTATION_CHECKLIST.md`.
**No iOS code in this branch has been compiled or run** (no Swift toolchain in the working environment). Web code was built and tested; see `TEST_REPORT.md`.

## 1. Data safety (iOS)

### Shared-list import (`e1f1a1c`)
- `ImportConfirmSheet` offers **Add to "<list>"** (primary), **Save as New List**, and a destructive **Replace Items in "<list>"…** that first asks for confirmation, showing the item count. With no lists, only Save as New List is shown, and importing creates a list (B-8).
- `ListImportService.replaceItems` returns a `ReplaceUndo` (snapshots of the removed items plus the ids of the inserted ones). After a replace, an alert offers **Undo Replace**. `undoReplace` is guarded by the list id.
- Short-link fetch failures show a message instead of failing silently (B-7).

### Schema and recovery (`a454863`)
- `Persistence/SchemaVersions.swift`: `GroceriesSchemaV1` (1.0.0) is the shipping 1.0.1 schema, unchanged. `GroceriesMigrationPlan` has no stages. **Rules for future model changes are in that file's doc comment:** add a V2 and a stage; never edit V1.
- The container is created with `Schema(versionedSchema:)` and `migrationPlan:`.
- The error screen offers **Try Again**, **Export Database Files** (share sheet over the store, `-wal`, `-shm` and support files), and **Start Fresh…**, which asks for confirmation. Start Fresh moves files to `Application Support/Recovered Databases/<timestamp>/` instead of deleting them. `resetPersistentStore` is removed.
- ⏳ Needs an upgrade test: install 1.0.1, add data, then install this build.

### Backup & Restore (`8159ee6`)
- More › Sharing & Data › **Backup & Restore**.
- Export: a JSON file (`com.krishnasathvik.groceries.backup` v1) with lists, items, custom stores, custom categories, category order and learned rules.
- Restore is **additive**. A list whose id already exists is skipped. A colliding item id gets a new UUID. Stores, categories and rules are added only if missing. A preview with counts is shown before restoring.
- Decoding rejects non-backup files, newer format versions and files over 20 MB.

## 2. Parser (iOS, `8713bf1`)
- `GroceryPhraseGuard`: built-in "and" phrases (half and half, mac and cheese, …), plus catalog keywords containing "and", plus store names. Masking matches whole words only.
- `in` / `at` / `from`: a store is created only for a known store or, after at/from, a store-like name (store words or a possessive, at most 4 words). "Tea in bags" stays one item.
- A bare trailing alias no longer eats food names ("brussels sprouts"). Fuzzy store matching requires an exact match for one-letter tokens.
- Learned category rules:
  - Matching is whole-token and contiguous; there is no reverse matching.
  - A rule is recorded only when the user explicitly picks a category different from the detected one; otherwise the rule is forgotten.
  - Renaming re-detects the category only if it was automatic.
- Category ties follow catalog `sortOrder`, so results are deterministic.
- Quantities:
  - New fractions with units ("1/2 lb ham").
  - Leading "1" is a quantity ("1 milk" → milk).
  - Trailing labels like "size 3" are not quantities.
  - Integer quantities require letters in the name.

## 3. Sharing

### Wire contract (iOS ⇄ web)
- Offline link: `https://smartgrocerylists.app/app#import=<standard base64>`. The list rides in the URL **fragment**, which browsers never send to the server. 1.0.1 iOS and the old web app read this form.
- Slim keys `t,q,c,s,k` plus optional **`u`** (quantity text). When `u` is present, `q` is omitted, so older readers don't show "500x".
- Decoders accept `#import=` and `?import=`, percent-encoding, `+` turned into spaces, and base64url. Limits: 50 items, names up to 200 characters, `u` up to 40, ids up to 64 characters.
- Short links `/s/<id>`: new ids are 12 characters; readers accept 6–12.

### iOS (`3478079`)
- Opening the Share sheet uploads **nothing** (B-10).
  - **Send Link** creates the hosted link; its caption says it lasts 90 days.
  - **Show QR Code** uses the offline link when it is 2,000 characters or less (QR 40-M holds 2,331 bytes). For a longer list, the user is asked before a hosted link is created.
- `ShareLinkService`:
  - Runs on `@MainActor` and sends items in sort order.
  - Clips the payload to the server's limits.
  - Sanitizes fetched lists.
- QR scanner: Groceries codes are picked up on recognition (U-5). Other codes still need a tap.
- In-app privacy policy describes hosted links and backups.

### Share API (`597a33f`)
- New file `api/_lib/share.js`:
  - 12-character ids from `crypto.getRandomValues` with rejection sampling.
  - Stored with `set … nx ex`, retried 5 times, then 503.
  - Strict validation; unknown fields are dropped.
  - 64 KB body cap.
  - Fixed-window KV rate limits: 20 creates per 10 min, 120 reads per min, per IP. They fail open.
  - `X-Robots-Tag: noindex` on every response; no list contents in logs.
- The response shape is unchanged.
- 57 `node:test` cases.

### Web app (`ce1dd64`, `3ad6aa5`)
- `src/shareCodec.js` is the single codec. Import failures show a toast instead of crashing (W-3), and import parameters are always removed from the URL. Replacing a list asks first.
- The QR modal catches overflow ("M", then "L") and offers Share Link or Copy as Text (W-2).
- `localStorage` access is guarded (W-8), and an error boundary is added.

## 4. Web platform, SEO, privacy
- Vercel Analytics removed (`e5987ef`). The privacy page and README now describe the third-party requests that actually happen: Google Fonts, Google's favicon service, and Apple's App Store badge.
- PWA scope is `/app`, with an app-only precache; `finalize-dist` enforces it.
- The sitemap duplicate is fixed and `/app` is listed. `/s/*` and `/api/*` are noindex, and `/s/` has no canonical.
- The catch-all rewrite is removed and a real `404.html` added. Security headers apply to all routes.
- The homepage forwards `?import=`, `#import=` and `?share=` to `/app`.
- The AASA adds `#import=*` on `/app` and `/app/`. **The iOS app must be reinstalled or updated for iOS to re-fetch the AASA.**
- Dialog semantics and labels for icon-only buttons (`aa4c0ab`).

## 5. UX fixes (iOS)
| ID | Change | Commit |
|---|---|---|
| U-1 | New `AppColors.inverseInk` (white in light mode, navy in dark) for text on `ink` surfaces: undo banner and toasts | `324a238` |
| U-2 | Stores/Categories cards count picked-up items (real progress); rows still list only items to buy | `c03a1eb` |
| U-3 | `StoreLabelRegistry`: custom store labels everywhere ids are labelled; readable fallback; bundled store JSON decoded once | `b03b805` |
| U-4 | Edit preview uses the draft name; the saved photo is reused only if the name is unchanged | `79cae8c` |
| U-6 | `CategoryService.addCustomCategoryResult` reports duplicates (built-in or custom, by id or name) inline | `79cae8c` |
| U-7 | Focused "Picked up" header: label, expanded state, hint | `79cae8c` |
| U-8 | "Rename" and "Change Color & Icon" merged into "Edit Name & Icon" | `79cae8c` |
| B-13 | Multi-delete undo restores every item | `f5ddf81` |
| — | List Options › **Select Items** / **Reorder Items**; a mode bar with Select All and Done replaces quick-add while active | `f5ddf81` |

## 6. Phase 4 features (iOS)
- **Quick add** (`26e6524`):
  - Focus is restored after Return, so the keyboard stays up between adds.
  - A batch add shows "Added N items", and VoiceOver announces every add.
  - Helper text, the live preview and recent chips share one reserved slot (two footnote lines, scaled with Dynamic Type). The multi-item preview is a header plus one line.
- **Duplicates** (`ae6857c`):
  - `DuplicateItemDetector.matchKey` ignores case and spacing and handles simple plurals on the last word ("tomatoes" matches "tomato").
  - Only items still to buy count.
  - If an add contains duplicates, nothing is added until the user chooses in `DuplicateAddAlert`.
  - `addItems(skippingMatchKeys:)` implements "Add Only New Items".
- **Search** (`e8280d9`):
  - A header button swaps quick add for a search field.
  - `ListDetailViewModel.item(_:matches:)` matches case- and accent-insensitively on name, notes, quantity, category label and store label.
  - Picked-up matches are always shown.
- **Recent Groceries** (`c96a7f2`; renamed and hardened later — see section 8):
  - `RecentGroceriesStore` is a JSON file at `Application Support/recent_groceries.json`, capped at 300 entries and protected by a lock. An item is recorded when it is checked off. Checking off is not proof of purchase, so the feature is named "Recent Groceries" / "checked off N×", never "purchase history".
  - In the UI, `RecentItemChips` sit in the quick-add slot, and List Options gains "Add Recent Groceries" (`RecentGroceriesSheet`): a searchable multi-select picker that adds the chosen groceries to the current list. It is **not** a "repeat previous shopping trip" flow: trips are not recorded, so there is nothing to replay.
  - Backups carry an optional `recentGroceries` array that restore merges. Older backups still decode.
  - More › Sharing & Data gains Clear Recent Groceries, and the privacy text (in-app and `public/privacy`) was updated.

## 7. Project and repository
- `PrivacyInfo.xcprivacy`:
  - No tracking.
  - UserDefaults declared with reason CA92.1.
  - "Other user content" declared for hosted links: not linked to identity, used for app functionality.
  - Registered as an app resource.
- `project.yml` mirrors the shipping `.xcodeproj`: team, entitlements, display name, camera string, test target, Swift 5.0. `scripts/generate-xcodeproj.py` is removed because it would have changed the bundle id.
- Removed the committed `.playwright-mcp/` logs and `qr-modal.png`, and ignored them. Git history is not rewritten.

## 8. Release hardening (iOS, after Phase 4 review)

### Recent Groceries storage
- Renamed throughout: `PurchaseHistoryStore` → `RecentGroceriesStore`, `PurchaseHistoryEntry` → `RecentGroceryEntry`, `purchaseCount` → `completionCount`, `lastPurchasedAt` → `lastCompletedAt`, file `purchase_history.json` → `recent_groceries.json`, backup key `purchaseHistory` → `recentGroceries`. The Phase 4 build was never released, so no shipped file or backup uses the old names.
- **Atomic writes:** `Data.write(options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])`. A crash mid-write leaves the previous file intact.
- **Data protection:** file protection class "until first user authentication", matching the default for app data, so it remains readable for background work after the first unlock.
- **Device backup:** the file is in Application Support and is *not* excluded from iCloud/computer backups, like the rest of the app's data. It's never uploaded by the app.
- **Corruption:** an undecodable file is moved to `recent_groceries.corrupt.json` (not overwritten) and history starts empty; the next check-off writes a fresh file.
- **Clear:** More › Sharing & Data › Clear Recent Groceries empties the cache and deletes the file.
- **Counts:** `completionCount` counts separate check-offs. Re-checking within 10 minutes is the same completion; un-checking within 10 minutes (`revertRecentCompletion`, given the item's own `completedAt`, which must be the entry's latest check-off) takes the check-off back — the entry is removed if it was the first, otherwise the count and date are restored from `previousCompletedAt`. Un-checking later leaves history alone.
- **List deletion / Clear Completed** never touch history. **Restore** merges: entries are only added, or replaced by a *newer* entry with the same key; nothing is removed or downgraded.
- **Test isolation:** every test that writes history passes its own temp-file store; `.shared` is only the production default.

### Check-off settling (row jumping)
- Before: checking an item moved it out of "To Get" in the same frame, so the row under the finger vanished and the next row slid into its place (easy to check the wrong item when tapping quickly).
- `ViewModels/CompletionSettler.swift`: each list view model owns one. After a toggle to completed the item's id is held for 1.2 s, then removed with a 0.3 s animation (none with Reduce Motion). Un-checking while settling cancels it.
- `AllItemsListContent`, `CategoryGroupedListContent`, `StoreGroupedListContent` and `FocusedShoppingView` keep settling items in the open section. Rows there now pass `isCompleted: item.isCompleted`, so the settling row shows the existing checked style (green circle, strikethrough). Counts and the shopping progress bar use the real state immediately. In reorder mode nothing settles, so drag indices match the open items exactly.
- Side effect: the Stores view with "show completed" on now draws completed rows in the completed style; before, they looked open (empty circle) although they were checked.
- No colors, layout or components changed.

### Duplicate-safe import (shared lists)
- `ListImportService.duplicates(in:against:)`: imported items whose match key equals an **open** item on the destination.
- `ListImportService.addItems(_:to:skippingDuplicates:context:)` returns `(added, skipped)`. Default adds everything; existing items are never modified or merged.
- `ImportConfirmSheet` shows a card ("N items are already on “X”", their names, toggle "Don’t add these again", **off by default**) only when there are duplicates; the Add button reads "Add N Items to “X”" when the toggle is on, and is disabled if that would add nothing. Checked-off imported items never count as duplicates. Replace and Save as New List are unchanged.

### Duplicate-safe move between lists
- `GroceryItemService.duplicatesWhenMoving(_:to:)`: open selected items whose match key equals an open item on the target.
- `AssignToListSheet` (now given the selected items) asks before moving when there are duplicates: **Move All** (both entries kept), **Move Only the Others** (shown when some aren't duplicates; the duplicates stay on the current list), **Cancel**. Creating a new list from the sheet never asks.
- `ListDetailViewModel.assignSelected(to:from:skippingDuplicates:context:)`.

### Tests
- `Phase4Tests` (+8): corrupt file quarantine, Clear deletes the file, accidental check taken back, un-checking an old same-named item on another list keeps the recent check, revert restores the previous completion, list deletion / Clear Completed keep history, restore never removes or downgrades, backups without `recentGroceries` decode.
- `ReleaseHardeningTests` (9): settling (settles, un-check cancels), import duplicates (open only, checked-off imports ignored, default adds all, skip only when asked), move duplicates (detection, Move All, Move Only the Others).
