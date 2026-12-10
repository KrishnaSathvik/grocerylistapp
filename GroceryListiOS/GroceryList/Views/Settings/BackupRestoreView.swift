import SwiftUI
import SwiftData
import UniformTypeIdentifiers

/// More › Backup & Restore. Exports a JSON backup through the system Files exporter and
/// restores one additively (nothing on the device is deleted or overwritten).
struct BackupRestoreView: View {
    @Environment(\.modelContext) private var modelContext

    @State private var exportDocument: GroceriesBackupDocument?
    @State private var isExporting = false
    @State private var isImporting = false
    @State private var pendingRestore: GroceriesBackup?
    @State private var pendingSummary: BackupService.RestoreSummary?
    @State private var message: String?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text("Save a copy of all your lists, custom stores, custom categories and learned category corrections as a file. Backups stay wherever you save them — nothing is uploaded.")
                    .font(AppTypography.metadata)
                    .foregroundStyle(AppColors.inkSecondary)
                    .padding(.horizontal, 4)
                    .fixedSize(horizontal: false, vertical: true)

                VStack(spacing: 0) {
                    Button {
                        prepareExport()
                    } label: {
                        SettingsRow(
                            title: "Export Backup",
                            subtitle: "Save a backup file to Files or iCloud Drive.",
                            icon: "arrow.up.doc",
                            iconColor: AppColors.accentSuccess
                        )
                    }
                    .buttonStyle(.plain)

                    SettingsDivider()

                    Button {
                        isImporting = true
                    } label: {
                        SettingsRow(
                            title: "Restore from Backup",
                            subtitle: "Adds lists from a backup file. Nothing is deleted.",
                            icon: "arrow.down.doc",
                            iconColor: AppColors.accentPrimary
                        )
                    }
                    .buttonStyle(.plain)
                }
                .appCard(padding: 0)
            }
            .adaptiveScreenContent()
            .padding(.vertical, 16)
            .padding(.bottom, 8)
        }
        .background(AppColors.backgroundGrouped)
        .navigationTitle("Backup & Restore")
        .navigationBarTitleDisplayMode(.inline)
        .settingsSubpageStyle()
        .fileExporter(
            isPresented: $isExporting,
            document: exportDocument,
            contentType: .json,
            defaultFilename: BackupService.suggestedFilename()
        ) { result in
            exportDocument = nil
            switch result {
            case .success:
                message = "Backup saved."
            case .failure(let error):
                if (error as NSError).code != NSUserCancelledError {
                    message = "The backup couldn't be saved. \(error.localizedDescription)"
                }
            }
        }
        .fileImporter(isPresented: $isImporting, allowedContentTypes: [.json]) { result in
            switch result {
            case .success(let url):
                loadBackup(from: url)
            case .failure(let error):
                message = "The file couldn't be opened. \(error.localizedDescription)"
            }
        }
        .confirmationDialog(
            "Restore this backup?",
            isPresented: Binding(
                get: { pendingRestore != nil },
                set: { if !$0 { pendingRestore = nil; pendingSummary = nil } }
            ),
            titleVisibility: .visible
        ) {
            Button("Restore") { performRestore() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(pendingSummary.map(Self.previewText) ?? "")
        }
        .alert("Backup & Restore", isPresented: Binding(
            get: { message != nil },
            set: { if !$0 { message = nil } }
        )) {
            Button("OK", role: .cancel) { message = nil }
        } message: {
            Text(message ?? "")
        }
    }

    private func prepareExport() {
        do {
            let backup = try BackupService.makeBackup(context: modelContext)
            exportDocument = GroceriesBackupDocument(data: try BackupService.encode(backup))
            isExporting = true
        } catch {
            message = "The backup couldn't be created. \(error.localizedDescription)"
        }
    }

    private func loadBackup(from url: URL) {
        let didAccess = url.startAccessingSecurityScopedResource()
        defer {
            if didAccess { url.stopAccessingSecurityScopedResource() }
        }
        do {
            let data = try Data(contentsOf: url)
            let backup = try BackupService.decode(data)
            let summary = BackupService.preview(backup, context: modelContext)
            if summary.isEmpty {
                message = summary.listsSkipped > 0
                    ? "Everything in this backup is already on this device. Nothing was changed."
                    : "This backup is empty."
                return
            }
            pendingSummary = summary
            pendingRestore = backup
        } catch {
            message = error.localizedDescription
        }
    }

    private func performRestore() {
        guard let backup = pendingRestore else { return }
        let summary = BackupService.restore(backup, context: modelContext)
        pendingRestore = nil
        pendingSummary = nil
        HapticsService.importSuccess()
        message = "Restored \(Self.count(summary.listsAdded, "list")) with \(Self.count(summary.itemsAdded, "item"))."
    }

    static func previewText(_ summary: BackupService.RestoreSummary) -> String {
        var parts = ["Adds \(count(summary.listsAdded, "list")) (\(count(summary.itemsAdded, "item")))"]
        if summary.storesAdded > 0 { parts.append(count(summary.storesAdded, "custom store")) }
        if summary.categoriesAdded > 0 { parts.append(count(summary.categoriesAdded, "custom category", plural: "custom categories")) }
        if summary.rulesAdded > 0 { parts.append(count(summary.rulesAdded, "learned correction")) }
        if summary.recentGroceriesAdded > 0 { parts.append(count(summary.recentGroceriesAdded, "recent grocery", plural: "recent groceries")) }
        var text = parts.joined(separator: ", ") + "."
        if summary.listsSkipped > 0 {
            text += " \(count(summary.listsSkipped, "list")) already on this device will be skipped."
        }
        return text + " Nothing on this device will be deleted or changed."
    }

    private static func count(_ value: Int, _ singular: String, plural: String? = nil) -> String {
        "\(value) \(value == 1 ? singular : (plural ?? singular + "s"))"
    }
}

#Preview {
    NavigationStack {
        BackupRestoreView()
    }
    .modelContainer(try! ModelContainerSetup.makeContainer(inMemory: true))
}
