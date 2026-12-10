# Groceries 2.0 — iOS Release Validation Checklist

Status: **nothing on this page has been done yet.** All iOS work on `claude/great-clarke-pw0uvu` was written and reviewed by reading only; it has never been compiled or run. This checklist is the gate between that and a release. Work through it on a Mac with Xcode 16+ and at least one physical iPhone.

Rules for this pass:
- Do not submit to App Store Connect or deploy the website until every **Blocker** row is checked and the owner approves.
- Record each result (pass / fail + note, device, iOS version) in the table, or in `TEST_REPORT.md`.
- A failure gets fixed on the feature branch and the affected rows are re-run.

---

## 0. Preparation

| # | Step | Blocker | Result |
|---|---|---|---|
| 0.1 | Check out `claude/great-clarke-pw0uvu`; open `GroceryListiOS/GroceryList.xcodeproj` (the shipping project; `project.yml` is reference only). | ✔ | |
| 0.2 | Keep an install of the **current App Store build (1.0.1)** on a test device, with real-looking data: 3+ lists, 30+ items, some checked, custom stores, a category correction (learned rule), a backup file exported. | ✔ | |
| 0.3 | Decide the new version. The project still says `MARKETING_VERSION = 1.0.1`, `CURRENT_PROJECT_VERSION = 4`; both must go up before archiving. | ✔ | |

## 1. Build and automated tests

| # | Step | Blocker | Result |
|---|---|---|---|
| 1.1 | Build the app target for an iOS 17 simulator and an iOS 18 simulator with zero errors. Fix compile errors on the branch (expected: some, since nothing was compiled). | ✔ | |
| 1.2 | Review warnings, especially Swift concurrency / actor-isolation warnings in `CompletionSettler`, `RecentGroceriesStore`, view models. | | |
| 1.3 | Run the full XCTest suite (211 test functions): `xcodebuild test -scheme GroceryList -destination 'platform=iOS Simulator,name=iPhone 15'`. All pass. | ✔ | |
| 1.4 | Run the suite once more on an iOS 17.x simulator (deployment target). | ✔ | |
| 1.5 | Confirm tests didn't write to the real Recent Groceries file: after the run, the simulator app's `Application Support/recent_groceries.json` is absent or unchanged. | | |
| 1.6 | Archive a Release build (Product › Archive) with no errors; validate the archive in Organizer (no upload). | ✔ | |
| 1.7 | Web: `npm test`, `npm run build` still pass (they did at the last commit). | | |

## 2. Existing-user upgrade (most important)

Install the new build **over** the 1.0.1 App Store build from 0.2 — do not delete the app first.

| # | Check | Blocker | Result |
|---|---|---|---|
| 2.1 | App launches; no "data couldn't be loaded" state; no crash. | ✔ | |
| 2.2 | Every list, item, quantity, note, checked state, store, category and list order is exactly as before. Compare against screenshots taken before upgrading. | ✔ | |
| 2.3 | Learned category rules still apply (add the corrected item again; it gets the corrected category). | ✔ | |
| 2.4 | Custom stores and store labels unchanged. | ✔ | |
| 2.5 | The 1.0.1 backup file from 0.2 restores into the new build (additive: nothing existing removed). | ✔ | |
| 2.6 | Force-quit and relaunch twice; data still intact. | ✔ | |
| 2.7 | Fresh install (delete app, install new build): onboarding works, starter content as designed. | ✔ | |
| 2.8 | If anything in 2.1–2.4 fails: stop, keep the device untouched, capture the store files from the container (Xcode › Devices › Download Container). The app moves unreadable stores aside rather than deleting them. | | |

## 3. Critical flows (device)

| # | Flow | Blocker | Result |
|---|---|---|---|
| 3.1 | Quick add: "2 milk, eggs and bread" → 3 items with the right quantity and categories; keyboard stays up after Return; toast only for multi-item adds; VoiceOver announces what was added. | ✔ | |
| 3.2 | Duplicate add: adding "Milk" when "milk" is open shows the alert; Add Again / Add Only New Items / Cancel each do what they say. Checked-off items don't trigger it. | ✔ | |
| 3.3 | **Check-off settling:** tap the circle on a row in the middle of the list. The row shows checked immediately and stays put for about a second, then moves to Picked up with an animation; the row below doesn't slide under the finger. Check quickly several rows in a row. Repeat in Categories view, Stores view and Focused Shopping. With Reduce Motion on, the move happens without animation. | ✔ | |
| 3.4 | Un-check from Picked up returns the item to To Get at once. | ✔ | |
| 3.5 | Search: magnifier in the list header; matches name, notes, quantity, category, store; picked-up matches are shown; Back and list switching end search. | ✔ | |
| 3.6 | Select / Reorder: options menu → Select Items → delete, share, move to list; Reorder Items drags open items; Done exits. | ✔ | |
| 3.7 | **Move duplicates:** select "milk" + "eggs", Move to a list with an open "Milk" → alert; Move All gives two milks on the target; Move Only the Others moves only eggs and leaves milk on the source (selected items cleared); Cancel leaves everything. Moving to a brand-new list never alerts. | ✔ | |
| 3.8 | Undo after swipe-delete and after multi-delete restores the items in place. | ✔ | |
| 3.9 | Clear Completed removes only completed items and does not change Recent Groceries. | ✔ | |
| 3.10 | Delete a list: confirmation shown; other lists untouched; Recent Groceries unchanged. | ✔ | |

## 4. Sharing and import

| # | Check | Blocker | Result |
|---|---|---|---|
| 4.1 | Share as text and as QR (offline). Scan the QR of a 40–50 item list with another device's Camera; it opens the app and shows the import sheet. | ✔ | |
| 4.2 | Share Link (hosted, explicit only) produces a 12-character id link; opening it on another device imports. Requires the website deploy (section 8) — run after approval. | | |
| 4.3 | **Import duplicates:** import a list containing items already open on the destination. The card lists them and the toggle is **off**; "Add to “X”" adds every item (duplicates included). Turning the toggle on changes the button to "Add N Items…" and leaves the duplicates out. Existing items are never modified. | ✔ | |
| 4.4 | Replace Items: confirmation dialog, then "Undo Replace" restores the original items. | ✔ | |
| 4.5 | Save as New List creates the list and makes it active. | ✔ | |
| 4.6 | Bad / truncated / garbage links show a clear message, no crash. | ✔ | |
| 4.7 | Universal link `https://smartgrocerylists.app/…#import=` opens the app (needs AASA deployed; iOS fetches it at install). | | |

## 5. Recent Groceries

| # | Check | Blocker | Result |
|---|---|---|---|
| 5.1 | Checking items off adds them to the chips under quick add and to Options › Add Recent Groceries; items already open on the list aren't suggested. | ✔ | |
| 5.2 | Check then immediately un-check an item that was never checked before → it does not appear in Recent Groceries. | ✔ | |
| 5.3 | Count reads "checked off once" / "checked off N×"; re-checking within 10 minutes doesn't increase it. | | |
| 5.4 | Add Recent Groceries adds the chosen items with their last category, store and quantity; nothing is re-parsed. | ✔ | |
| 5.5 | More › Sharing & Data › Clear Recent Groceries asks for confirmation, then chips and sheet are empty; after relaunch still empty (file deleted — verify in the container download). | ✔ | |
| 5.6 | Export a backup, clear Recent Groceries, restore the backup → they come back; restoring again adds nothing. | ✔ | |
| 5.7 | Corruption: replace `recent_groceries.json` in a downloaded container with junk, upload the container, launch → app works, history empty, `recent_groceries.corrupt.json` exists. | | |
| 5.8 | Wording: nowhere in the app says "purchase", "purchase history" or "repeat trip". | ✔ | |

## 6. Accessibility

| # | Check | Blocker | Result |
|---|---|---|---|
| 6.1 | VoiceOver pass through: list detail (rows, check circle, header buttons incl. search), quick add + preview, duplicate alerts, import sheet (duplicates card and toggle), move alert, select/reorder bar, Recent Groceries sheet and chips, backup screen, Settings rows. Every control has a sensible label, value and hint. | ✔ | |
| 6.2 | A checked row that is still settling reads "completed" to VoiceOver. | | |
| 6.3 | Dynamic Type at the largest accessibility size: no clipped or overlapping text in the rows, quick-add slot (42 pt scaled), import sheet, alerts. | ✔ | |
| 6.4 | Contrast in light and dark mode for the U-1 changes and the new duplicates card. | ✔ | |
| 6.5 | Reduce Motion: settling, picked-up expand/collapse and preview animations are off. | | |
| 6.6 | Accessibility Inspector audit on the main screens: no critical issues. | | |

## 7. Visual review and screenshots

| # | Check | Blocker | Result |
|---|---|---|---|
| 7.1 | Compare against 1.0.1: same colors, illustrations, rounded cards, four tabs, typography. No redesign. | ✔ | |
| 7.2 | Screenshots, light and dark, on a 6.7"/6.9" and a 6.1" iPhone: list detail, categories, stores, focused shopping, import sheet with duplicates card, move alert, Recent Groceries sheet, search, select/reorder, backup. | ✔ | |
| 7.3 | iPad (if supported by the target): sheets use the adaptive sizes; nothing stretched. | | |
| 7.4 | Update App Store screenshots only if the owner wants the new features shown. | | |

## 8. Privacy, metadata and web (after approval)

| # | Check | Blocker | Result |
|---|---|---|---|
| 8.1 | `PrivacyInfo.xcprivacy` included in the archive; Xcode privacy report generates without errors. | ✔ | |
| 8.2 | App Store privacy labels still accurate: no tracking, no analytics; data stays on device except an explicit Share Link (list contents sent to the share API). | ✔ | |
| 8.3 | In-app privacy text and `public/privacy/index.html` both describe Recent Groceries (300 max, on device, in backups, clearable). | ✔ | |
| 8.4 | Release notes describe only what exists: quick add improvements, duplicate warnings, search, Recent Groceries picker, select/reorder, safer import/replace with undo. Do not mention purchase history or repeating a trip. | ✔ | |
| 8.5 | Website deploy (separate approval): Vercel preview first; check `/`, `/app`, `/s/<id>` (noindex), `/privacy`, `404`, AASA at `/.well-known/apple-app-site-association` (JSON content-type), headers, KV rate limiting. | | |

## 9. Performance

| # | Check | Blocker | Result |
|---|---|---|---|
| 9.1 | A list with 300+ items scrolls smoothly; checking off rapidly doesn't stutter. | | |
| 9.2 | Launch time on an older supported device (iOS 17) is not noticeably worse than 1.0.1. | | |
| 9.3 | Recent Groceries at the 300-entry cap: chips and sheet open instantly. | | |

---

## Decisions recorded for this release

- **Whole-row tap to check off: not implemented.** Each row already holds several tap targets: the check circle, the category and store chips (menus), the quantity stepper and the edit button, plus swipe-to-delete. Making the rest of the row a check-off target would put check-off a few points from each of those, and scrolling in a store with one hand makes accidental check-offs likely. Revisit only if usability testing shows the circle is hard to hit.
- **Deferred:** unit-based quantity steppers; keep-screen-awake in shopping mode. Neither fixes a confirmed defect.
- **Recent Groceries** is a picker of recently checked-off items. It is not purchase history and not a "repeat previous shopping trip" feature; no trip is recorded.
