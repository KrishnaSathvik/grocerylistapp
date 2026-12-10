import Foundation
import SwiftData

@Observable
@MainActor
final class ListDetailViewModel {
    /// Holds just-checked rows in place briefly so the list doesn't jump under the finger.
    let completionSettler = CompletionSettler()

    var draftText = ""
    /// Everything the current Undo restores; several items after a multi-select delete.
    var undoSnapshots: [DeletedItemSnapshot] = []
    var undoSnapshot: DeletedItemSnapshot? { undoSnapshots.last }
    var toastMessage: String?
    var editingItem: GroceryItem?
    var isPickedUpExpanded = true
    var showCompletedItems = true
    var isSelectionMode = false
    var isReorderMode = false
    var selectedItemIds: Set<UUID> = []
    var showAssignSheet = false
    var pendingDuplicateAdd: PendingDuplicateAdd?
    var isSearching = false
    var searchText = ""

    /// Active query, or nil when not searching.
    var searchQuery: String? {
        guard isSearching else { return nil }
        let trimmed = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    func startSearch() {
        exitSelectionMode()
        exitReorderMode()
        isSearching = true
    }

    func endSearch() {
        isSearching = false
        searchText = ""
    }

    /// Case- and accent-insensitive match on name, notes, quantity, category and store.
    static func item(_ item: GroceryItem, matches query: String) -> Bool {
        let fields = [
            item.name,
            item.notes ?? "",
            item.quantityText ?? "",
            CategoryService.label(for: item.categoryId),
            item.storeId.map { SeedData.storeLabel(for: $0) } ?? "",
        ]
        return fields.contains { $0.localizedStandardContains(query) }
    }

    private var undoDismissTask: Task<Void, Never>?

    func addItem(to list: GroceryList, context: ModelContext) {
        let check = DuplicateItemDetector.duplicates(forInput: draftText, in: list, context: context)
        if !check.matches.isEmpty {
            pendingDuplicateAdd = PendingDuplicateAdd(text: draftText, matches: check.matches, totalCount: check.total)
            return
        }
        performAdd(text: draftText, to: list, skipping: [], context: context)
    }

    func confirmDuplicateAdd(_ pending: PendingDuplicateAdd, newOnly: Bool, to list: GroceryList, context: ModelContext) {
        pendingDuplicateAdd = nil
        performAdd(text: pending.text, to: list, skipping: newOnly ? pending.skipKeys : [], context: context)
    }

    private func performAdd(text: String, to list: GroceryList, skipping: Set<String>, context: ModelContext) {
        let created = GroceryItemService.addItems(name: text, to: list, context: context, skippingMatchKeys: skipping)
        guard !created.isEmpty else { return }
        draftText = ""
        HapticsService.add()
        // Keep a pending Undo visible; VoiceOver still hears what was added.
        if let message = QuickAddFeedback.toastMessage(forAddedCount: created.count), undoSnapshots.isEmpty {
            showInfoToast(message)
        }
        QuickAddFeedback.announce(created.map(\.name))
    }

    func addRecent(_ entries: [RecentGroceryEntry], to list: GroceryList, context: ModelContext) {
        let created = GroceryItemService.addFromHistory(entries, to: list, context: context)
        guard !created.isEmpty else { return }
        HapticsService.add()
        // Keep a pending Undo visible; VoiceOver still hears what was added.
        if let message = QuickAddFeedback.toastMessage(forAddedCount: created.count), undoSnapshots.isEmpty {
            showInfoToast(message)
        }
        QuickAddFeedback.announce(created.map(\.name))
    }

    func toggleComplete(_ item: GroceryItem, context: ModelContext) {
        guard showSaveFailureIfNeeded(GroceryItemService.toggleComplete(item, context: context)) else { return }
        completionSettler.itemToggled(item)
        HapticsService.check()
    }

    func incrementQuantity(_ item: GroceryItem, context: ModelContext) {
        let current = max(item.quantityValue ?? 1, 1)
        guard showSaveFailureIfNeeded(
            GroceryItemService.updateQuantity(item, value: min(current + 1, 99), context: context)
        ) else { return }
        HapticsService.stepper()
    }

    func decrementQuantity(_ item: GroceryItem, context: ModelContext) {
        let current = max(item.quantityValue ?? 1, 1)
        let saved: Bool
        if current <= 1 {
            saved = GroceryItemService.updateQuantity(item, value: nil, context: context)
        } else {
            saved = GroceryItemService.updateQuantity(item, value: current - 1, context: context)
        }
        guard showSaveFailureIfNeeded(saved) else { return }
        HapticsService.stepper()
    }

    func deleteItem(_ item: GroceryItem, context: ModelContext) {
        let snapshot = GroceryItemService.deleteItem(item, context: context)
        scheduleUndo(snapshot: snapshot, message: "Deleted \"\(snapshot.name)\"")
        HapticsService.delete()
    }

    func undoDelete(in list: GroceryList, context: ModelContext) {
        guard !undoSnapshots.isEmpty else { return }
        cancelUndoTimer()
        var allRestored = true
        for snapshot in undoSnapshots {
            allRestored = GroceryItemService.restoreItem(snapshot, to: list, context: context) && allRestored
        }
        guard showSaveFailureIfNeeded(allRestored) else { return }
        undoSnapshots = []
        toastMessage = nil
        HapticsService.undo()
    }

    func saveEdit(for item: GroceryItem, draft: ItemEditDraft, context: ModelContext) {
        guard showSaveFailureIfNeeded(GroceryItemService.updateItem(item, draft: draft, context: context)) else { return }
        editingItem = nil
    }

    func deleteFromEdit(_ item: GroceryItem, context: ModelContext) {
        let snapshot = GroceryItemService.deleteItem(item, context: context)
        editingItem = nil
        scheduleUndo(snapshot: snapshot, message: "Deleted \"\(snapshot.name)\"")
        HapticsService.delete()
    }

    func clearCompleted(in list: GroceryList, context: ModelContext) {
        guard showSaveFailureIfNeeded(GroceryItemService.clearCompleted(in: list, context: context)) else { return }
        HapticsService.selection()
    }

    func duplicateItem(_ item: GroceryItem, in list: GroceryList, context: ModelContext) {
        guard showSaveFailureIfNeeded(GroceryItemService.duplicateItem(item, in: list, context: context)) else { return }
        HapticsService.add()
    }

    func duplicateFromEdit(_ item: GroceryItem, in list: GroceryList, context: ModelContext) {
        guard showSaveFailureIfNeeded(GroceryItemService.duplicateItem(item, in: list, context: context)) else { return }
        editingItem = nil
        showInfoToast("Duplicated \(item.name)")
        HapticsService.add()
    }

    func showInfoToast(_ message: String) {
        cancelUndoTimer()
        undoSnapshots = []
        toastMessage = message
        undoDismissTask = Task {
            try? await Task.sleep(for: .seconds(2.5))
            guard !Task.isCancelled else { return }
            toastMessage = nil
        }
    }

    func updateCategory(_ item: GroceryItem, categoryId: String, context: ModelContext) {
        guard showSaveFailureIfNeeded(GroceryItemService.updateCategory(item, categoryId: categoryId, context: context)) else { return }
        HapticsService.selection()
    }

    func updateStore(_ item: GroceryItem, storeId: String?, context: ModelContext) {
        guard showSaveFailureIfNeeded(GroceryItemService.updateStore(item, storeId: storeId, context: context)) else { return }
        HapticsService.selection()
    }

    func moveActiveItems(in list: GroceryList, from source: IndexSet, to destination: Int, context: ModelContext) {
        showSaveFailureIfNeeded(
            GroceryItemService.moveItems(in: list, from: source, to: destination, activeOnly: true, context: context)
        )
    }

    func toggleSelection(for item: GroceryItem) {
        if selectedItemIds.contains(item.id) {
            selectedItemIds.remove(item.id)
        } else {
            selectedItemIds.insert(item.id)
        }
        HapticsService.selection()
    }

    func exitSelectionMode() {
        isSelectionMode = false
        selectedItemIds.removeAll()
    }

    func enterSelectionMode() {
        exitReorderMode()
        endSearch()
        isSelectionMode = true
    }

    func exitReorderMode() {
        isReorderMode = false
    }

    func enterReorderMode() {
        exitSelectionMode()
        endSearch()
        isReorderMode = true
    }

    func selectedItems(in list: GroceryList) -> [GroceryItem] {
        list.items.filter { selectedItemIds.contains($0.id) && !$0.isArchived }
    }

    func deleteSelected(in list: GroceryList, context: ModelContext) {
        let items = selectedItems(in: list)
        guard !items.isEmpty else { return }
        // Undo must bring back every deleted item, not only the last (B-13).
        let snapshots = items.map { GroceryItemService.deleteItem($0, context: context) }
        exitSelectionMode()
        scheduleUndo(snapshots: snapshots, message: "Deleted \(items.count) item\(items.count == 1 ? "" : "s")")
        HapticsService.delete()
    }

    /// Moves the selected items. With `skippingDuplicates` (the user's choice in the move
    /// sheet), items already open on `target` stay on this list; nothing is merged or deleted.
    func assignSelected(
        to target: GroceryList,
        from list: GroceryList,
        skippingDuplicates: Bool = false,
        context: ModelContext
    ) {
        var items = selectedItems(in: list)
        if skippingDuplicates {
            let duplicateIds = Set(GroceryItemService.duplicatesWhenMoving(items, to: target).map(\.id))
            items.removeAll { duplicateIds.contains($0.id) }
        }
        guard !items.isEmpty else {
            exitSelectionMode()
            return
        }
        guard showSaveFailureIfNeeded(GroceryItemService.assignItems(items, to: target, context: context)) else { return }
        exitSelectionMode()
        HapticsService.selection()
    }

    private func scheduleUndo(snapshot: DeletedItemSnapshot, message: String) {
        scheduleUndo(snapshots: [snapshot], message: message)
    }

    private func scheduleUndo(snapshots: [DeletedItemSnapshot], message: String) {
        cancelUndoTimer()
        undoSnapshots = snapshots
        toastMessage = message
        undoDismissTask = Task {
            try? await Task.sleep(for: .seconds(3.5))
            guard !Task.isCancelled else { return }
            undoSnapshots = []
            toastMessage = nil
        }
    }

    private func cancelUndoTimer() {
        undoDismissTask?.cancel()
        undoDismissTask = nil
    }

    @discardableResult
    private func showSaveFailureIfNeeded(_ saved: Bool) -> Bool {
        guard !saved else { return true }
        showInfoToast("Couldn't save. Please try again.")
        return false
    }
}
