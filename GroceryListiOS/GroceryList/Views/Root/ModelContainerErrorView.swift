import SwiftUI

/// Shown when the local database can't be opened.
/// Recovery never deletes data: users can retry, export the database files, or — after an
/// explicit confirmation — move the unreadable database aside and start with an empty one.
struct ModelContainerErrorView: View {
    let error: Error
    let onRetry: () -> Void
    let onStartFresh: () -> Void

    @State private var isConfirmingStartFresh = false
    @State private var showsDetails = false

    private var exportableFiles: [URL] {
        ModelContainerSetup.existingStoreFileURLs.filter { !$0.hasDirectoryPath }
    }

    var body: some View {
        ZStack {
            AppColors.backgroundGrouped.ignoresSafeArea()

            ScrollView {
                VStack(spacing: 24) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: 56))
                        .foregroundStyle(AppColors.accentDestructive)
                        .accessibilityHidden(true)

                    VStack(spacing: 8) {
                        Text("Couldn't Load Your Lists")
                            .font(AppTypography.onboardingTitle)
                            .foregroundStyle(AppColors.ink)
                            .multilineTextAlignment(.center)

                        Text("Groceries couldn't open its local database. Your lists haven't been deleted. Try again first — if the problem continues, export a copy of the database before starting fresh.")
                            .font(AppTypography.metadata)
                            .foregroundStyle(AppColors.inkSecondary)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 8)
                    }

                    VStack(spacing: 12) {
                        Button {
                            onRetry()
                        } label: {
                            Text("Try Again")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(PrimaryButtonStyle())

                        if !exportableFiles.isEmpty {
                            ShareLink(items: exportableFiles) {
                                Label("Export Database Files", systemImage: "square.and.arrow.up")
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
                            }
                            .accessibilityHint("Saves a copy of the database files so they can be recovered later.")
                        }

                        Button("Start Fresh\u{2026}") {
                            isConfirmingStartFresh = true
                        }
                        .font(AppTypography.button)
                        .foregroundStyle(AppColors.accentDestructive)
                        .frame(minHeight: 44)

                        Button(showsDetails ? "Hide Technical Details" : "Show Technical Details") {
                            showsDetails.toggle()
                        }
                        .font(AppTypography.metadata)
                        .foregroundStyle(AppColors.inkSecondary)
                        .frame(minHeight: 44)

                        if showsDetails {
                            Text(String(describing: error))
                                .font(.caption)
                                .foregroundStyle(AppColors.inkSecondary)
                                .multilineTextAlignment(.center)
                                .textSelection(.enabled)
                        }
                    }
                    .padding(.horizontal, 32)
                }
                .adaptiveScreenContent(alignment: .center)
                .padding(24)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .confirmationDialog(
            "Start with an empty database?",
            isPresented: $isConfirmingStartFresh,
            titleVisibility: .visible
        ) {
            Button("Start Fresh", role: .destructive) {
                onStartFresh()
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Your current database will be moved to a recovery folder on this device — it won't be deleted — and Groceries will start with no lists. If you have a backup file, you can restore it from More \u{203A} Backup & Restore.")
        }
    }
}

#Preview {
    ModelContainerErrorView(error: NSError(domain: "test", code: 1), onRetry: {}, onStartFresh: {})
}
