import SwiftUI
import SwiftData

/// "Add Recent Groceries": pick groceries checked off before and add them to this list.
struct RecentGroceriesSheet: View {
    @Environment(\.dismiss) private var dismiss

    let list: GroceryList
    let onAdd: ([RecentGroceryEntry]) -> Void

    @State private var entries: [RecentGroceryEntry] = []
    @State private var selectedKeys: Set<String> = []
    @State private var searchText = ""

    private var openKeys: Set<String> {
        DuplicateItemDetector.openItemKeys(in: list)
    }

    private var filteredEntries: [RecentGroceryEntry] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return entries }
        return entries.filter { $0.name.localizedStandardContains(query) }
    }

    private var selectableEntries: [RecentGroceryEntry] {
        filteredEntries.filter { !openKeys.contains($0.matchKey) }
    }

    var body: some View {
        NavigationStack {
            Group {
                if entries.isEmpty {
                    ContentUnavailableView(
                        "No recent groceries yet",
                        systemImage: "clock.arrow.circlepath",
                        description: Text("Items you check off while shopping show up here, so you can add them again next time.")
                    )
                } else {
                    List {
                        Section {
                            ForEach(filteredEntries) { entry in
                                row(for: entry)
                            }
                            .onDelete(perform: forget)
                        } footer: {
                            Text("Swipe to remove an item from your history. History stays on this device.")
                        }
                    }
                    .searchable(text: $searchText, prompt: "Search recent groceries")
                }
            }
            .navigationTitle("Recent Groceries")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(selectedKeys.isEmpty ? "Add" : "Add (\(selectedKeys.count))") {
                        let chosen = entries.filter { selectedKeys.contains($0.matchKey) }
                        onAdd(chosen)
                        dismiss()
                    }
                    .fontWeight(.semibold)
                    .disabled(selectedKeys.isEmpty)
                }
                if !selectableEntries.isEmpty {
                    ToolbarItem(placement: .bottomBar) {
                        Button(allSelected ? "Deselect All" : "Select All") {
                            if allSelected {
                                selectedKeys.subtract(selectableEntries.map(\.matchKey))
                            } else {
                                selectedKeys.formUnion(selectableEntries.map(\.matchKey))
                            }
                        }
                    }
                }
            }
            .onAppear {
                entries = RecentGroceriesStore.shared.recent(limit: RecentGroceriesStore.maxEntries)
            }
        }
        .adaptiveSheetPresentation(.page)
    }

    private var allSelected: Bool {
        !selectableEntries.isEmpty && selectableEntries.allSatisfy { selectedKeys.contains($0.matchKey) }
    }

    @ViewBuilder
    private func row(for entry: RecentGroceryEntry) -> some View {
        let onList = openKeys.contains(entry.matchKey)
        let isSelected = selectedKeys.contains(entry.matchKey)
        Button {
            guard !onList else { return }
            if isSelected {
                selectedKeys.remove(entry.matchKey)
            } else {
                selectedKeys.insert(entry.matchKey)
            }
            HapticsService.selection()
        } label: {
            HStack(spacing: 12) {
                Image(systemName: onList ? "checkmark.circle" : (isSelected ? "checkmark.circle.fill" : "circle"))
                    .font(.system(size: 22))
                    .foregroundStyle(onList ? AppColors.inkTertiary : (isSelected ? AppColors.accentSuccess : AppColors.inkTertiary))

                VStack(alignment: .leading, spacing: 2) {
                    Text(entry.name)
                        .font(AppTypography.itemTitle)
                        .foregroundStyle(onList ? AppColors.inkSecondary : AppColors.ink)
                    Text(detail(for: entry, onList: onList))
                        .font(AppTypography.metadata)
                        .foregroundStyle(AppColors.inkSecondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .accessibilityHint(onList ? "Already on this list" : "")
    }

    private func detail(for entry: RecentGroceryEntry, onList: Bool) -> String {
        var parts: [String] = []
        if onList { parts.append("On list") }
        if let text = entry.quantityText, !text.isEmpty {
            parts.append(text)
        } else if let value = entry.quantityValue, value > 1 {
            parts.append("×\(value)")
        }
        parts.append(CategoryService.label(for: entry.categoryId))
        if let storeId = entry.storeId {
            parts.append(SeedData.storeLabel(for: storeId))
        }
        parts.append(entry.completionCount == 1 ? "checked off once" : "checked off \(entry.completionCount)×")
        return parts.joined(separator: " · ")
    }

    private func forget(at offsets: IndexSet) {
        let keys = offsets.map { filteredEntries[$0].matchKey }
        for key in keys {
            RecentGroceriesStore.shared.remove(matchKey: key)
            selectedKeys.remove(key)
        }
        entries.removeAll { keys.contains($0.matchKey) }
    }
}
