import SwiftUI
import SwiftData
import UIKit

struct ListDetailView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @Query(
        filter: #Predicate<GroceryList> { !$0.isArchived },
        sort: [SortDescriptor(\GroceryList.sortOrder), SortDescriptor(\GroceryList.name)]
    )
    private var allLists: [GroceryList]

    @Bindable var list: GroceryList
    @Bindable var viewModel: ListDetailViewModel
    var onSwitchList: ((UUID) -> Void)?

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @FocusState private var isQuickAddFocused: Bool
    @FocusState private var isSearchFocused: Bool
    @State private var showShareSheet = false
    @State private var showSelectedShareSheet = false
    @State private var selectedShareText = ""
    @State private var showAddItem = false
    @State private var addItemPrefill = ""
    @State private var showRenameSheet = false
    @State private var showClearCompletedAlert = false
    @State private var showDeleteListAlert = false
    @State private var showRecentItems = false
    /// Two footnote lines; scales with Dynamic Type.
    @ScaledMetric(relativeTo: .footnote) private var quickAddSlotHeight: CGFloat = 42

    init(list: GroceryList, viewModel: ListDetailViewModel, onSwitchList: ((UUID) -> Void)? = nil) {
        self.list = list
        self.viewModel = viewModel
        self.onSwitchList = onSwitchList
    }

    init(list: GroceryList, onSwitchList: ((UUID) -> Void)? = nil) {
        self.init(list: list, viewModel: ListDetailViewModel(), onSwitchList: onSwitchList)
    }

    var body: some View {
        AdaptiveScreenShell {
            VStack(spacing: 0) {
                VStack(alignment: .leading, spacing: 12) {
                    ListDetailHeader(
                        listName: list.name,
                        lists: allLists,
                        canClearCompleted: !completedItems.isEmpty,
                        showCompletedItems: viewModel.showCompletedItems,
                        onBack: {
                            endTransientModes()
                            dismiss()
                        },
                        onSelectList: switchToList,
                        onShareList: { showShareSheet = true },
                        onRenameList: { showRenameSheet = true },
                        onToggleCompletedVisibility: {
                            viewModel.showCompletedItems.toggle()
                            HapticsService.selection()
                        },
                        onClearCompleted: { showClearCompletedAlert = true },
                        onDeleteList: { showDeleteListAlert = true },
                        canSelectItems: !isListEmpty,
                        canReorderItems: activeItems.count > 1,
                        onSelectItems: { viewModel.enterSelectionMode() },
                        onReorderItems: { viewModel.enterReorderMode() },
                        onSearch: isListEmpty ? nil : {
                            viewModel.startSearch()
                            isSearchFocused = true
                        },
                        onAddRecent: { showRecentItems = true }
                    )

                    if viewModel.isSearching {
                        ListSearchBar(text: $viewModel.searchText, focus: $isSearchFocused) {
                            viewModel.endSearch()
                            isSearchFocused = false
                        }
                    } else if viewModel.isSelectionMode || viewModel.isReorderMode {
                        ListEditModeBar(
                            title: editModeTitle,
                            selectAllTitle: viewModel.isSelectionMode ? selectAllTitle : nil,
                            onSelectAll: toggleSelectAll,
                            onDone: {
                                viewModel.exitSelectionMode()
                                viewModel.exitReorderMode()
                            }
                        )
                    } else {
                        VStack(alignment: .leading, spacing: 6) {
                            QuickAddBar(text: $viewModel.draftText, focus: $isQuickAddFocused, onSubmit: {
                                viewModel.addItem(to: list, context: modelContext)
                            })

                            // One reserved slot for helper text or the live preview, so the
                            // list below keeps its position while typing.
                            ZStack(alignment: .topLeading) {
                                if viewModel.draftText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                                    if isQuickAddFocused {
                                        let recents = recentSuggestions
                                        if recents.isEmpty {
                                            QuickAddHelperText()
                                                .transition(.opacity)
                                        } else {
                                            RecentItemChips(entries: recents) { entry in
                                                viewModel.addRecent([entry], to: list, context: modelContext)
                                            }
                                            .transition(.opacity)
                                        }
                                    }
                                } else {
                                    AddItemDetectionPreview(text: viewModel.draftText, modelContext: modelContext)
                                }
                            }
                            .padding(.leading, 4)
                            .frame(minHeight: isQuickAddFocused ? quickAddSlotHeight : 0, alignment: .topLeading)
                            .animation(reduceMotion ? nil : .easeInOut(duration: 0.2), value: viewModel.draftText.isEmpty)
                        }
                        .animation(reduceMotion ? nil : .easeInOut(duration: 0.2), value: isQuickAddFocused)
                    }
                }
                .adaptiveHorizontalPadding()
                .padding(.top, 8)
                .padding(.bottom, 12)

                if isListEmpty {
                    ImageEmptyStateHero(
                        imageName: "empty_list_illustration",
                        fallbackSystemImage: "checklist",
                        title: "Your list is empty",
                        subtitle: "Add your first item above and we'll keep everything organized for shopping."
                    )
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    List {
                        AllItemsListContent(
                            list: list,
                            viewModel: viewModel,
                            modelContext: modelContext
                        )
                    }
                    .listStyle(.insetGrouped)
                    .scrollContentBackground(.hidden)
                    .environment(\.editMode, .constant(viewModel.isReorderMode ? .active : .inactive))
                }
            }
        } bottomOverlay: {
            Group {
                if viewModel.isSelectionMode, !viewModel.selectedItemIds.isEmpty {
                    SelectionToolbar(
                        selectedCount: viewModel.selectedItemIds.count,
                        onAssign: { viewModel.showAssignSheet = true },
                        onShare: shareSelected,
                        onCopy: copySelected,
                        onDelete: { viewModel.deleteSelected(in: list, context: modelContext) }
                    )
                    .padding(.bottom, 12)
                    .transition(reduceMotion ? .identity : .move(edge: .bottom).combined(with: .opacity))
                } else if let message = viewModel.toastMessage {
                    if viewModel.undoSnapshot != nil {
                        UndoBanner(message: message) {
                            viewModel.undoDelete(in: list, context: modelContext)
                        }
                        .padding(.bottom, 16)
                        .transition(reduceMotion ? .identity : .move(edge: .bottom).combined(with: .opacity))
                    } else {
                        ToastBanner(message: message)
                            .padding(.bottom, 16)
                            .transition(reduceMotion ? .identity : .move(edge: .bottom).combined(with: .opacity))
                    }
                }
            }
        }
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.25), value: viewModel.toastMessage)
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.25), value: viewModel.isSelectionMode)
        .onAppear {
            ActiveListResolver.setActive(list)
        }

        .toolbar(.hidden, for: .navigationBar)
        .adaptiveSheet(isPresented: $showShareSheet) {
            ShareListSheet(list: list)
        }
        .adaptiveSheet(isPresented: $showRenameSheet) {
            EditListSheet(mode: .edit(list)) { name, description, icon, tint in
                GroceryListService.updateList(
                    list,
                    name: name,
                    description: description,
                    iconName: icon,
                    tintHex: tint,
                    context: modelContext
                )
            }
        }
        .fullScreenCover(item: $viewModel.editingItem) { item in
            EditItemSheet(
                item: item,
                lists: allLists,
                onSave: { draft in
                    viewModel.saveEdit(for: item, draft: draft, context: modelContext)
                },
                onDuplicate: {
                    viewModel.duplicateFromEdit(item, in: list, context: modelContext)
                },
                onDelete: {
                    viewModel.deleteFromEdit(item, context: modelContext)
                }
            )
        }
        .adaptiveSheet(isPresented: $viewModel.showAssignSheet) {
            AssignToListSheet(
                currentListId: list.id,
                movingItems: viewModel.selectedItems(in: list)
            ) { target, skippingDuplicates in
                viewModel.assignSelected(
                    to: target,
                    from: list,
                    skippingDuplicates: skippingDuplicates,
                    context: modelContext
                )
            }
        }
        .sheet(isPresented: $showSelectedShareSheet) {
            ActivityShareSheet(items: [selectedShareText]) {
                viewModel.exitSelectionMode()
            }
        }
        .adaptiveSheet(isPresented: $showAddItem) {
            AddItemSheet(list: list, initialText: addItemPrefill)
        }
        .onChange(of: showAddItem) { _, isShowing in
            if !isShowing { addItemPrefill = "" }
        }
        .adaptiveSheet(isPresented: $showRecentItems) {
            RecentGroceriesSheet(list: list) { entries in
                viewModel.addRecent(entries, to: list, context: modelContext)
            }
        }
        .duplicateAddAlert(
            pending: $viewModel.pendingDuplicateAdd,
            onAddAll: { viewModel.confirmDuplicateAdd($0, newOnly: false, to: list, context: modelContext) },
            onAddNewOnly: { viewModel.confirmDuplicateAdd($0, newOnly: true, to: list, context: modelContext) }
        )
        .alert("Clear Completed Items?", isPresented: $showClearCompletedAlert) {
            Button("Clear", role: .destructive) {
                viewModel.clearCompleted(in: list, context: modelContext)
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This removes completed items from \"\(list.name)\".")
        }
        .alert("Delete List?", isPresented: $showDeleteListAlert) {
            Button("Delete", role: .destructive) {
                deleteList()
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This will permanently delete \"\(list.name)\" and all its items.")
        }
    }

    private var activeItems: [GroceryItem] {
        list.items.filter { !$0.isCompleted && !$0.isArchived }
    }

    /// Recently checked-off groceries that aren't already waiting on this list.
    private var recentSuggestions: [RecentGroceryEntry] {
        RecentGroceriesStore.shared.recent(limit: 8, excludingKeys: DuplicateItemDetector.openItemKeys(in: list))
    }

    private var selectableItems: [GroceryItem] {
        list.items.filter { !$0.isArchived && (viewModel.showCompletedItems || !$0.isCompleted) }
    }

    private var editModeTitle: String {
        if viewModel.isReorderMode { return "Drag items to reorder" }
        let count = viewModel.selectedItemIds.count
        return count == 0 ? "Select items" : "\(count) selected"
    }

    private var allSelected: Bool {
        !selectableItems.isEmpty && selectableItems.allSatisfy { viewModel.selectedItemIds.contains($0.id) }
    }

    private var selectAllTitle: String {
        allSelected ? "Deselect All" : "Select All"
    }

    private func toggleSelectAll() {
        if allSelected {
            viewModel.selectedItemIds.removeAll()
        } else {
            viewModel.selectedItemIds = Set(selectableItems.map(\.id))
        }
        HapticsService.selection()
    }

    private var completedItems: [GroceryItem] {
        list.items.filter { $0.isCompleted && !$0.isArchived }
    }

    private var isListEmpty: Bool {
        list.items.filter { !$0.isArchived }.isEmpty
    }

    /// Search, selection and reorder end when leaving the list (not on `onDisappear`,
    /// which also fires when the edit-item cover is shown over the list).
    private func endTransientModes() {
        viewModel.exitSelectionMode()
        viewModel.exitReorderMode()
        viewModel.endSearch()
    }

    private func switchToList(_ target: GroceryList) {
        guard target.id != list.id else { return }
        endTransientModes()
        ActiveListResolver.setActive(target)
        onSwitchList?(target.id)
    }

    private func deleteList() {
        _ = GroceryListService.deleteList(list, context: modelContext)
        HapticsService.selection()
        dismiss()
    }

    private func shareSelected() {
        let items = viewModel.selectedItems(in: list)
        selectedShareText = ShareTextFormatter.formatSelectedItems(items, listName: list.name)
        showSelectedShareSheet = true
    }

    private func copySelected() {
        let items = viewModel.selectedItems(in: list)
        UIPasteboard.general.string = ShareTextFormatter.formatSelectedItems(items, listName: list.name)
        viewModel.toastMessage = "Copied!"
        HapticsService.selection()
    }
}

#Preview {
    NavigationStack {
        ListDetailView(list: GroceryList(name: "Weekly Groceries"))
    }
    .modelContainer(try! ModelContainerSetup.makeContainer(inMemory: true))
}

/// Replaces the quick-add bar while selecting or reordering, so the way out ("Done")
/// is always visible. Uses the existing type and colour tokens.
private struct ListEditModeBar: View {
    let title: String
    let selectAllTitle: String?
    let onSelectAll: () -> Void
    let onDone: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            Text(title)
                .font(AppTypography.metadata.weight(.semibold))
                .foregroundStyle(AppColors.inkSecondary)
                .accessibilityAddTraits(.updatesFrequently)

            Spacer(minLength: 8)

            if let selectAllTitle {
                Button(selectAllTitle, action: onSelectAll)
                    .font(AppTypography.button)
                    .foregroundStyle(AppColors.accentPrimary)
                    .frame(minHeight: AppSpacing.minTapTarget)
            }

            Button("Done", action: onDone)
                .font(AppTypography.button.weight(.semibold))
                .foregroundStyle(AppColors.accentPrimary)
                .frame(minHeight: AppSpacing.minTapTarget)
        }
        .padding(.horizontal, 4)
        .frame(minHeight: 48)
    }
}

/// Search field shown in place of quick add; same capsule look as `QuickAddBar`.
private struct ListSearchBar: View {
    @Binding var text: String
    var focus: FocusState<Bool>.Binding
    let onDone: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            HStack(spacing: 10) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(AppColors.inkTertiary)
                    .frame(width: 20)
                    .accessibilityHidden(true)

                TextField("Search this list", text: $text)
                    .font(AppTypography.bodyMedium)
                    .foregroundStyle(AppColors.ink)
                    .submitLabel(.search)
                    .autocorrectionDisabled()
                    .focused(focus)
                    .onAppear {
                        // The field doesn't exist yet when the search button sets focus.
                        DispatchQueue.main.async { focus.wrappedValue = true }
                    }

                if !text.isEmpty {
                    Button {
                        text = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(AppColors.inkTertiary)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Clear search")
                }
            }
            .padding(.horizontal, 16)
            .frame(height: AppSpacing.addBarHeight)
            .background(AppColors.addBarBackground, in: Capsule())
            .overlay(Capsule().stroke(AppColors.cardBorder, lineWidth: 1))

            Button("Done", action: onDone)
                .font(AppTypography.button.weight(.semibold))
                .foregroundStyle(AppColors.accentPrimary)
                .frame(minHeight: AppSpacing.minTapTarget)
        }
    }
}
