import SwiftUI
import SwiftData

struct AssignToListSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext

    @Query(
        filter: #Predicate<GroceryList> { !$0.isArchived },
        sort: [SortDescriptor(\GroceryList.sortOrder), SortDescriptor(\GroceryList.name)]
    )
    private var lists: [GroceryList]

    let currentListId: UUID
    /// The items being moved, used to warn when some are already open on the target.
    var movingItems: [GroceryItem] = []
    /// Called with the target and whether to leave the target's duplicates behind.
    let onAssign: (_ target: GroceryList, _ skippingDuplicates: Bool) -> Void

    @State private var searchText = ""
    @State private var isCreatingList = false
    @State private var duplicateTarget: GroceryList?

    private func choose(_ target: GroceryList) {
        if GroceryItemService.duplicatesWhenMoving(movingItems, to: target).isEmpty {
            onAssign(target, false)
            dismiss()
        } else {
            duplicateTarget = target
            let count = GroceryItemService.duplicatesWhenMoving(movingItems, to: target).count
            lastDuplicateTitle = "\(count) item\(count == 1 ? " is" : "s are") already on \u{201C}\(target.name)\u{201D}"
        }
    }

    private var filteredLists: [GroceryList] {
        let others = lists.filter { $0.id != currentListId }
        guard !searchText.isEmpty else { return others }
        return others.filter { $0.name.localizedCaseInsensitiveContains(searchText) }
    }

    var body: some View {
        NavigationStack {
            List {
                ForEach(filteredLists) { list in
                    Button {
                        choose(list)
                    } label: {
                        HStack {
                            ListCardView(list: list)
                        }
                    }
                    .buttonStyle(.plain)
                    .listRowInsets(EdgeInsets(top: 4, leading: 16, bottom: 4, trailing: 16))
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
                }
            }
            .listStyle(.plain)
            .adaptiveContentWidth(alignment: .top)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .searchable(text: $searchText, prompt: "Search lists")
            .navigationTitle("Assign to List")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .primaryAction) {
                    Button {
                        isCreatingList = true
                    } label: {
                        Image(systemName: AppIcons.add)
                    }
                }
            }
            .sheet(isPresented: $isCreatingList) {
                EditListSheet(mode: .create) { name, description, icon, tint in
                    if let list = GroceryListService.createList(
                        name: name,
                        description: description,
                        iconName: icon,
                        tintHex: tint,
                        context: modelContext
                    ) {
                        // A new list is empty, so there's nothing to collide with.
                        onAssign(list, false)
                        dismiss()
                    }
                }
            }
            .alert(
                duplicateAlertTitle,
                isPresented: Binding(
                    get: { duplicateTarget != nil },
                    set: { if !$0 { duplicateTarget = nil } }
                ),
                presenting: duplicateTarget
            ) { target in
                let duplicates = GroceryItemService.duplicatesWhenMoving(movingItems, to: target)
                Button("Move All") {
                    onAssign(target, false)
                    dismiss()
                }
                if duplicates.count < movingItems.count {
                    Button("Move Only the Others") {
                        onAssign(target, true)
                        dismiss()
                    }
                }
                Button("Cancel", role: .cancel) {}
            } message: { target in
                Text(duplicateAlertMessage(for: target))
            }
        }
        .presentationDetents([.medium, .large])
    }

    /// Kept while the alert animates away, so its title doesn't go blank.
    @State private var lastDuplicateTitle = ""

    private var duplicateAlertTitle: String {
        guard let target = duplicateTarget else { return lastDuplicateTitle }
        let count = GroceryItemService.duplicatesWhenMoving(movingItems, to: target).count
        return "\(count) item\(count == 1 ? " is" : "s are") already on \u{201C}\(target.name)\u{201D}"
    }

    private func duplicateAlertMessage(for target: GroceryList) -> String {
        let duplicates = GroceryItemService.duplicatesWhenMoving(movingItems, to: target)
        let names = duplicates.prefix(4).map(\.name).joined(separator: ", ")
            + (duplicates.count > 4 ? " and \(duplicates.count - 4) more" : "")
        var message = "\(names) \(duplicates.count == 1 ? "is" : "are") already on that list and not checked off. Move All keeps both entries; nothing is merged."
        if duplicates.count < movingItems.count {
            message += " Move Only the Others leaves \(duplicates.count == 1 ? "it" : "them") here."
        }
        return message
    }
}
