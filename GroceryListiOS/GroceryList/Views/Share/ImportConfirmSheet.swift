import SwiftUI

struct ImportConfirmSheet: View {
    @Environment(\.dismiss) private var dismiss

    let items: [ImportedListItem]
    /// The list "Add" and "Replace" act on. `nil` when the user has no lists yet.
    let destinationListName: String?
    /// Number of items currently in the destination list (shown before replacing).
    let destinationItemCount: Int
    let onAdd: () -> Void
    let onReplace: () -> Void
    let onCreateNew: () -> Void

    @State private var isConfirmingReplace = false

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

                    VStack(spacing: 10) {
                        if let destinationListName {
                            Button("Add to \u{201C}\(destinationListName)\u{201D}") {
                                onAdd()
                                dismiss()
                            }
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
        onAdd: {},
        onReplace: {},
        onCreateNew: {}
    )
}
