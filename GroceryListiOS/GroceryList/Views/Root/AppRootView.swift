import SwiftUI
import SwiftData

struct AppRootView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(ImportCoordinator.self) private var importCoordinator

    @AppStorage(AppSettings.Keys.hasCompletedOnboarding) private var hasCompletedOnboarding = false
    @AppStorage(AppSettings.Keys.preferredColorScheme) private var colorSchemeRaw = AppColorSchemePreference.system.rawValue

    @Query(
        filter: #Predicate<GroceryList> { !$0.isArchived },
        sort: [SortDescriptor(\GroceryList.sortOrder), SortDescriptor(\GroceryList.name)]
    )
    private var lists: [GroceryList]

    /// Undo record captured while the import sheet is still on screen.
    @State private var stagedReplaceUndo: ListImportService.ReplaceUndo?
    /// Shown as an alert once the sheet has fully dismissed.
    @State private var pendingReplaceUndo: ListImportService.ReplaceUndo?

    private enum ImportMode {
        case add(skippingDuplicates: Bool)
        case replace
        case newList
    }

    private var destinationList: GroceryList? {
        ActiveListResolver.resolve(from: lists)
    }

    private var colorScheme: ColorScheme? {
        AppColorSchemePreference(rawValue: colorSchemeRaw)?.colorScheme
    }

    var body: some View {
        Group {
            if hasCompletedOnboarding {
                MainTabView()
            } else {
                OnboardingView {
                    hasCompletedOnboarding = true
                }
            }
        }
        .preferredColorScheme(colorScheme)
        .onOpenURL { url in
            Task {
                _ = await importCoordinator.loadAsync(from: url.absoluteString)
            }
        }
        .sheet(isPresented: importSheetPresented, onDismiss: {
            if let staged = stagedReplaceUndo {
                stagedReplaceUndo = nil
                pendingReplaceUndo = staged
            }
        }) {
            if let items = importCoordinator.pendingItems {
                ImportConfirmSheet(
                    items: items,
                    destinationListName: destinationList?.name,
                    destinationItemCount: destinationList?.totalItemCount ?? 0,
                    duplicateNames: destinationList.map {
                        ListImportService.duplicates(in: items, against: $0).map(\.name)
                    } ?? [],
                    onAdd: { skipDuplicates in
                        applyImport(.add(skippingDuplicates: skipDuplicates), items: items)
                    },
                    onReplace: { applyImport(.replace, items: items) },
                    onCreateNew: { applyImport(.newList, items: items) }
                )
            }
        }
        .alert(
            "Items Replaced",
            isPresented: Binding(
                get: { pendingReplaceUndo != nil },
                set: { if !$0 { pendingReplaceUndo = nil } }
            ),
            presenting: pendingReplaceUndo
        ) { undo in
            Button("Undo Replace") { undoReplace(undo) }
            Button("Keep Imported Items", role: .cancel) {}
        } message: { undo in
            Text("\u{201C}\(undo.listName)\u{201D} now contains the imported items. \(undo.removed.count) previous item\(undo.removed.count == 1 ? " was" : "s were") removed — tap Undo Replace to bring \(undo.removed.count == 1 ? "it" : "them") back.")
        }
        .alert("Import", isPresented: Binding(
            get: { importCoordinator.statusMessage != nil && importCoordinator.pendingItems == nil },
            set: { if !$0 { importCoordinator.clearStatus() } }
        )) {
            Button("OK", role: .cancel) { importCoordinator.clearStatus() }
        } message: {
            Text(importCoordinator.statusMessage ?? "")
        }
    }

    private var importSheetPresented: Binding<Bool> {
        Binding(
            get: { importCoordinator.pendingItems != nil },
            set: { if !$0 { importCoordinator.clearPending() } }
        )
    }

    private func applyImport(_ mode: ImportMode, items: [ImportedListItem]) {
        let sharedName = importCoordinator.pendingListName
        defer { importCoordinator.clearPending() }

        switch (mode, destinationList) {
        case (.add(let skippingDuplicates), let list?):
            ListImportService.addItems(items, to: list, skippingDuplicates: skippingDuplicates, context: modelContext)
        case (.replace, let list?):
            let undo = ListImportService.replaceItems(items, in: list, context: modelContext)
            if !undo.removed.isEmpty {
                stagedReplaceUndo = undo
            }
        case (.newList, _), (_, nil):
            // No destination (or the user asked for a new list): never discard the import.
            let trimmed = sharedName?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let name = trimmed.isEmpty ? "Shared List" : trimmed
            guard let list = GroceryListService.importSharedList(name: name, items: items, context: modelContext) else {
                importCoordinator.statusMessage = "The list couldn't be saved. Please try again."
                return
            }
            ActiveListResolver.setActive(list)
        }
        HapticsService.importSuccess()
    }

    private func undoReplace(_ undo: ListImportService.ReplaceUndo) {
        guard let list = lists.first(where: { $0.id == undo.listId }) else { return }
        ListImportService.undoReplace(undo, in: list, context: modelContext)
    }
}

#Preview("Onboarding") {
    AppRootView()
        .modelContainer(try! ModelContainerSetup.makeContainer(inMemory: true))
        .environment(ImportCoordinator())
}

#Preview("Main") {
    AppRootView()
        .modelContainer(try! ModelContainerSetup.makeContainer(inMemory: true))
        .environment(ImportCoordinator())
        .onAppear { AppSettings.hasCompletedOnboarding = true }
}
