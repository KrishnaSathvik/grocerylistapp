import SwiftUI
import SwiftData

struct AllItemsListContent: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Bindable var list: GroceryList
    @Bindable var viewModel: ListDetailViewModel
    let modelContext: ModelContext

    private var visibleItems: [GroceryItem] {
        guard let query = viewModel.searchQuery else { return list.items }
        return list.items.filter { ListDetailViewModel.item($0, matches: query) }
    }

    /// Just-checked items stay in place briefly (not while reordering, where rows must
    /// match the open items exactly).
    private func isSettling(_ item: GroceryItem) -> Bool {
        !viewModel.isReorderMode && viewModel.completionSettler.contains(item)
    }

    private var activeItems: [GroceryItem] {
        visibleItems
            .filter { !$0.isArchived && (!$0.isCompleted || isSettling($0)) }
            .sorted { $0.sortOrder < $1.sortOrder }
    }

    private var openCount: Int {
        activeItems.filter { !$0.isCompleted }.count
    }

    private var completedItems: [GroceryItem] {
        visibleItems
            .filter { $0.isCompleted && !$0.isArchived && !isSettling($0) }
            .sorted { $0.sortOrder < $1.sortOrder }
    }

    /// While searching, picked-up matches are always shown.
    private var showsCompletedSection: Bool {
        viewModel.searchQuery != nil || viewModel.showCompletedItems
    }

    private var completedExpanded: Bool {
        viewModel.searchQuery != nil || viewModel.isPickedUpExpanded
    }

    private var actions: ListItemRowActions {
        ListItemRowActions.from(viewModel: viewModel, list: list, context: modelContext)
    }

    var body: some View {
        if !activeItems.isEmpty {
            Section {
                ForEach(activeItems) { item in
                    ConfigurableItemRow(
                        item: item,
                        isCompleted: item.isCompleted,
                        isSelectionMode: viewModel.isSelectionMode,
                        isSelected: viewModel.selectedItemIds.contains(item.id),
                        isReorderMode: viewModel.isReorderMode,
                        actions: actions
                    )
                    .listRowInsets(EdgeInsets(top: 4, leading: 8, bottom: 4, trailing: 8))
                    .listRowSeparator(.hidden)
                    .listRowBackground(Color.clear)
                }
                .onMove(perform: viewModel.isReorderMode ? { source, destination in
                    viewModel.moveActiveItems(in: list, from: source, to: destination, context: modelContext)
                } : nil)
                .deleteDisabled(true)
            } header: {
                HStack {
                    Text("To Get (\(openCount))")
                        .appSectionLabel()
                    Spacer()
                }
                .textCase(nil)
            }
        }

        if viewModel.searchQuery != nil, activeItems.isEmpty, completedItems.isEmpty {
            Section {
                Text("No items match “\(viewModel.searchQuery ?? "")”")
                    .font(AppTypography.metadata)
                    .foregroundStyle(AppColors.inkSecondary)
                    .frame(maxWidth: .infinity, alignment: .center)
                    .padding(.vertical, 24)
                    .listRowBackground(Color.clear)
            }
        }

        if !completedItems.isEmpty, showsCompletedSection {
            Section {
                if completedExpanded {
                    ForEach(completedItems) { item in
                        ConfigurableItemRow(
                            item: item,
                            isCompleted: true,
                            isSelectionMode: viewModel.isSelectionMode,
                            isSelected: viewModel.selectedItemIds.contains(item.id),
                            actions: actions
                        )
                        .listRowInsets(EdgeInsets(top: 4, leading: 8, bottom: 4, trailing: 8))
                        .listRowSeparator(.hidden)
                        .listRowBackground(Color.clear)
                    }
                }
            } header: {
                pickedUpHeader
            }
        }
    }

    @ViewBuilder
    private var pickedUpHeader: some View {
        HStack {
            Button {
                if reduceMotion {
                    viewModel.isPickedUpExpanded.toggle()
                } else {
                    withAnimation { viewModel.isPickedUpExpanded.toggle() }
                }
            } label: {
                HStack(spacing: 6) {
                    Text("Picked up (\(completedItems.count))")
                        .appSectionLabel()
                    Image(systemName: viewModel.isPickedUpExpanded ? "chevron.up" : "chevron.down")
                        .font(AppTypography.caption.weight(.semibold))
                        .foregroundStyle(AppColors.inkSecondary)
                }
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Picked up, \(completedItems.count) items")
            .accessibilityValue(viewModel.isPickedUpExpanded ? "expanded" : "collapsed")
            .accessibilityHint("Double tap to \(viewModel.isPickedUpExpanded ? "collapse" : "expand")")

            Spacer()
        }
        .textCase(nil)
    }
}
