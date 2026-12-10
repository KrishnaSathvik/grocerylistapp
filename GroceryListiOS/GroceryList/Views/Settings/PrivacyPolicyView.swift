import SwiftUI

struct PrivacyPolicyView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Privacy Policy")
                            .font(AppTypography.onboardingTitle)
                            .foregroundStyle(AppColors.ink)
                        Text("Last updated: December 2026")
                            .font(AppTypography.caption)
                            .foregroundStyle(AppColors.inkSecondary)
                    }

                    policySection(
                        title: "Your data stays on your device",
                        body: "Grocery lists, items, stores, and preferences are stored locally on your iPhone. No account is required."
                    )

                    policySection(
                        title: "Sharing and import",
                        body: "Lists are only shared when you choose to share them. QR codes, Copy as Text and offline links carry the list inside the code or text itself; nothing is uploaded. The other person receives their own copy."
                    )

                    policySection(
                        title: "Hosted share links",
                        body: "When you tap Send Link (or create a link for a long list's QR code), a copy of that list — item names, quantities, notes, categories, stores and checked state — is uploaded to smartgrocerylists.app to create a short link. Anyone with the link can open it for 90 days, after which it is deleted automatically. Nothing is uploaded just by opening the Share screen."
                    )

                    policySection(
                        title: "Backups",
                        body: "Backup files you export are saved wherever you choose (for example Files or iCloud Drive). The app does not upload them."
                    )

                    policySection(
                        title: "Recent groceries",
                        body: "To suggest groceries again, the app remembers up to 300 items you have checked off (name, category, store, quantity, how often and when). It does not know whether you bought them. This stays on your device, is included in backups you export, and can be cleared in More › Sharing & Data › Clear Recent Groceries."
                    )

                    policySection(
                        title: "Feedback",
                        body: "If you send feedback by email, your message and optional diagnostics (app version, iOS version, device model) are sent only when you choose to send. Grocery list contents are not included by default."
                    )

                    policySection(
                        title: "No selling of data",
                        body: "We do not sell your personal data. This app does not include advertising or third-party tracking in the current version."
                    )

                    if let url = AppConfig.privacyPolicyURL {
                        Button {
                            openURL(url)
                        } label: {
                            HStack(spacing: 8) {
                                Text("View full policy on the web")
                                Image(systemName: "arrow.up.right")
                                    .font(.caption.weight(.semibold))
                            }
                            .font(AppTypography.button)
                            .foregroundStyle(AppColors.accentPrimary)
                        }
                        .buttonStyle(.plain)
                        .padding(.top, 4)
                    }

                    Text("Questions? Contact \(AppConfig.feedbackEmail)")
                        .font(AppTypography.caption)
                        .foregroundStyle(AppColors.inkSecondary)
                        .padding(.top, 8)
                }
                .adaptiveScreenContent()
                .padding(.vertical, 16)
                .padding(.bottom, 24)
            }
            .background(AppColors.backgroundGrouped)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                        .fontWeight(.semibold)
                }
            }
        }
    }

    private func policySection(title: String, body: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(AppTypography.itemTitle.weight(.semibold))
                .foregroundStyle(AppColors.ink)
            Text(body)
                .font(AppTypography.metadata)
                .foregroundStyle(AppColors.inkSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(AppColors.backgroundPrimary)
        .clipShape(RoundedRectangle(cornerRadius: AppSpacing.cardCornerRadius, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: AppSpacing.cardCornerRadius, style: .continuous)
                .stroke(AppColors.cardBorder, lineWidth: 1)
        )
    }
}

#Preview {
    PrivacyPolicyView()
}
