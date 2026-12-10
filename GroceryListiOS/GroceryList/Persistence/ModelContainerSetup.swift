import Foundation
import SwiftData

enum ModelContainerSetup {
    static let schema = Schema(versionedSchema: GroceriesSchemaV1.self)

    static func makeContainer(inMemory: Bool = false) throws -> ModelContainer {
        let configuration = ModelConfiguration(
            schema: schema,
            isStoredInMemoryOnly: inMemory
        )
        return try ModelContainer(
            for: schema,
            migrationPlan: GroceriesMigrationPlan.self,
            configurations: [configuration]
        )
    }

    /// The on-disk store and its SQLite side files.
    /// Note: SQLite names its side files `<store>-wal` / `<store>-shm` (a hyphen, not a path extension).
    static var storeFileURLs: [URL] {
        let url = ModelConfiguration(schema: schema).url
        let directory = url.deletingLastPathComponent()
        let name = url.lastPathComponent
        return [
            url,
            directory.appendingPathComponent(name + "-wal"),
            directory.appendingPathComponent(name + "-shm"),
            directory.appendingPathComponent("." + url.deletingPathExtension().lastPathComponent + "_SUPPORT", isDirectory: true),
        ]
    }

    /// Store files that currently exist on disk (used for "Export Database Files").
    static var existingStoreFileURLs: [URL] {
        storeFileURLs.filter { FileManager.default.fileExists(atPath: $0.path) }
    }

    /// Folder that holds stores moved aside by `moveStoreAside()`.
    static var recoveryDirectory: URL {
        URL.applicationSupportDirectory.appendingPathComponent("Recovered Databases", isDirectory: true)
    }

    /// Moves the current store into a timestamped recovery folder so the app can start with
    /// an empty database. Nothing is deleted: the old files stay on the device.
    /// - Returns: the folder the files were moved to.
    @discardableResult
    static func moveStoreAside(now: Date = .now) throws -> URL {
        let fileManager = FileManager.default
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withFullDate, .withTime, .withColonSeparatorInTime]
        let stamp = formatter.string(from: now).replacingOccurrences(of: ":", with: "-")
        let destination = recoveryDirectory.appendingPathComponent(stamp, isDirectory: true)
        try fileManager.createDirectory(at: destination, withIntermediateDirectories: true)

        for source in existingStoreFileURLs {
            let target = destination.appendingPathComponent(source.lastPathComponent)
            try fileManager.moveItem(at: source, to: target)
        }
        return destination
    }
}
