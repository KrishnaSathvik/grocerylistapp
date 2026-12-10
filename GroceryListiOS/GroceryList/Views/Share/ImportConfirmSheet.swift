import SwiftUI

struct ImportConfirmSheet: View {
    @Environment(\.dismiss) private var dismiss

    let items: [ImportedListItem]
    /// The list "Add" and "Replace" act on. `nil` when the user has no lists yet.
    let destinationListName: String?
    /// Number of items currently in the destination list (shown before replacing).
    let destinationItemCount: Int
    /// Imported items already open on the destination list. Empty when there are none.
    var duplicateNames: [String] = []
    /// Called with whether the user chose to leave out the duplicates.
    let onAdd: (_ skipDuplicates: Bool) -> Void
    let onReplace: () -> Void
    let onCreateNew: () -> Void

    @State private var isConfirmingReplace = false
    /// Off by default: every imported item is added unless the user opts out.
    @State private var skipDuplicates = false

    private var previewItems: [ImportedListItem] {
        Array(items.prefix(12))
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 20) {
                    Image(systemName: "tray.and.arrow.down.fill")
                        .font(.system(size: 44))
                        .foregroundStyle(AppColors.accentSuccess)
                        .padding(.top, 8)
                        .accessibilityHidden(true)

                    VStack(spacing: 6) {
                        Text("Import grocery list")
                            .font(AppTypography.onboardingTitle)
                            .foregroundStyle(AppColors.ink)
                        Text("\(items.count) item\(items.count == 1 ? "" : "s") ready to import")
                            .font(AppTypography.metadata)
                            .foregroundStyle(AppColors.inkSecondary)
                    }

                    VStack(alignment: .leading, spacing: 0) {
                        ForEach(Array(previewItems.enumerated()), id: \.element.id) { index, item in
                            if index > 0 {
                                Divider().padding(.leading, 16)
                            }
                            ImportedItemPreviewRow(item: item)
                        }

                        if items.count > previewItems.count {
                            Divider().padding(.leading, 16)
                            Text("+ \(items.count - previewItems.count) more item\(items.count - previewItems.count == 1 ? "" : "s")")
                                .font(AppTypography.metadata)
                                .foregroundStyle(AppColors.inkSecondary)
                                .padding(.horizontal, 16)
                                .padding(.vertical, 12)
                        }
                    }
                    .background(AppColors.backgroundPrimary)
                    .clipShape(RoundedRectangle(cornerRadius: AppSpacing.cardCornerRadius, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: AppSpacing.cardCornerRadius, style: .continuous)
                            .stroke(AppColors.cardBorder, lineWidth: 1)
                    )

                    if let destinationListName, !duplicateNames.isEmpty {
                        duplicatesCard(listName: destinationListName)
                    }

                    VStack(spacing: 10) {
                        if let destinationListName {
                            Button(addButtonTitle(listName: destinationListName)) {
                                onAdd(skipDuplicates)
                                dismiss()
                            }
                            // Everything is already on the list and the user chose to skip it.
                            .disabled(skipDuplicates && duplicateNames.count >= items.count)
                            .buttonStyle(PrimaryButtonStyle())
                            .accessibilityLabel("Add imported items to \(destinationListName)")

                            Button("Save as New List") {
                                onCreateNew()
                                dismiss()
                            }
                            .modifier(ImportSecondaryButton())

                            if destinationItemCount > 0 {
                                Button("Replace Items in \u{201C}\(destinationListName)\u{201D}\u{2026}") {
                                    isConfirmingReplace = true
                                }
                                .font(AppTypography.button)
                                .foregroundStyle(AppColors.accentDestructive)
                                .frame(minHeight: 44)
                                .accessibilityLabel("Replace all items in \(destinationListName) with the imported items")
                            }
                        } else {
                            Button("Save as New List") {
                                onCreateNew()
                                dismiss()
                            }
                            .buttonStyle(PrimaryButtonStyle())
                        }
                    }
                    .padding(.bottom, 24)
                }
                .adaptiveScreenContent()
            }
            .background(AppColors.backgroundGrouped)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
        .confirmationDialog(
            replaceDialogTitle,
            isPresented: $isConfirmingReplace,
            titleVisibility: .visible
        ) {
            Button("Replace \(destinationItemCount) Item\(destinationItemCount == 1 ? "" : "s")", role: .destructive) {
                onReplace()
                dismiss()
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("The \(destinationItemCount) item\(destinationItemCount == 1 ? "" : "s") in this list will be removed and replaced with \(items.count) imported item\(items.count == 1 ? "" : "s"). You can undo this right after.")
        }
    }

    private func addButtonTitle(listName: String) -> String {
        guard skipDuplicates, !duplicateNames.isEmpty else {
            return "Add to \u{201C}\(listName)\u{201D}"
        }
        let count = items.count - duplicateNames.count
        return "Add \(count) Item\(count == 1 ? "" : "s") to \u{201C}\(listName)\u{201D}"
    }

    /// Lists the imported items already on the destination and lets the user leave them out.
    private func duplicatesCard(listName: String) -> some View {
        let count = duplicateNames.count
        let shown = duplicateNames.prefix(4).joined(separator: ", ")
        let more = count > 4 ? " and \(count - 4) more" : ""
        return VStack(alignment: .leading, spacing: 8) {
            Text("\(count) item\(count == 1 ? " is" : "s are") already on \u{201C}\(listName)\u{201D}")
                .font(AppTypography.metadata.weight(.semibold))
                .foregroundStyle(AppColors.ink)
            Text(shown + more)
                .font(AppTypography.metadata)
                .foregroundStyle(AppColors.inkSecondary)
            Toggle(isOn: $skipDuplicates) {
                Text("Don\u{2019}t add \(count == 1 ? "it" : "these") again")
                    .font(AppTypography.metadata)
                    .foregroundStyle(AppColors.ink)
            }
            .tint(AppColors.accentSuccess)
            .accessibilityHint("When off, every imported item is added, including ones already on the list.")
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(AppColors.backgroundPrimary)
        .clipShape(RoundedRectangle(cornerRadius: AppSpacing.cardCornerRadius, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: AppSpacing.cardCornerRadius, style: .continuous)
                .stroke(AppColors.cardBorder, lineWidth: 1)
        )
    }

    private var replaceDialogTitle: String {
        "Replace all items in \u{201C}\(destinationListName ?? "this list")\u{201D}?"
    }
}

private struct ImportSecondaryButton: ViewModifier {
    func body(content: Content) -> some View {
        content
            .font(AppTypography.largeButton)
            .foregroundStyle(AppColors.ink)
            .frame(maxWidth: .infinity)
            .frame(minHeight: 52)
            .background(AppColors.backgroundPrimary)
            .clipShape(RoundedRectangle(cornerRadius: AppSpacing.buttonCornerRadius, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: AppSpacing.buttonCornerRadius, style: .continuous)
                    .stroke(AppColors.cardBorder, lineWidth: 1)
            )
            .contentShape(Rectangle())
    }
}

#Preview {
    ImportConfirmSheet(
        items: [
            ImportedListItem(name: "Milk", quantityValue: 2, categoryId: "dairy", storeId: "costco", isCompleted: false),
            ImportedListItem(name: "Eggs", quantityValue: nil, categoryId: "dairy", storeId: nil, isCompleted: true),
        ],
        destinationListName: "Weekly Groceries",
        destinationItemCount: 8,
        duplicateNames: ["Milk"],
        onAdd: { _ in },
        onReplace: {},
        onCreateNew: {}
    )
}
