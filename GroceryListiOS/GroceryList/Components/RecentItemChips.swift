import SwiftUI

/// One row of recently bought groceries under the quick-add bar; tap to add.
struct RecentItemChips: View {
    let entries: [PurchaseHistoryEntry]
    let onAdd: (PurchaseHistoryEntry) -> Void

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                Text("Recent")
                    .font(AppTypography.metadata)
                    .foregroundStyle(AppColors.inkSecondary)
                    .accessibilityHidden(true)

                ForEach(entries) { entry in
                    Button {
                        onAdd(entry)
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "plus")
                                .font(.system(size: 10, weight: .bold))
                            Text(entry.name)
                                .lineLimit(1)
                        }
                        .font(AppTypography.caption.weight(.semibold))
                        .foregroundStyle(AppColors.ink)
                        .padding(.horizontal, 12)
                        .frame(minHeight: 30)
                        .background(AppColors.filterUnselected, in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Add \(entry.name)")
                    .accessibilityHint("Recently bought")
                }
            }
        }
        .scrollClipDisabled()
    }
}
