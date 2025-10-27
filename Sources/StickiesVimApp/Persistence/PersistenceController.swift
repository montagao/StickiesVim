import Foundation
import SwiftData

@MainActor
struct PersistenceController {
    static let shared = PersistenceController()

    let container: ModelContainer

    init(inMemory: Bool = false) {
        let schema = Schema([Note.self])
        let storeName = "StickiesVim"
        var configurations: [ModelConfiguration]
        if inMemory {
            configurations = [ModelConfiguration("Preview", isStoredInMemoryOnly: true)]
        } else {
            let storeURL = Self.storeURL(named: storeName)
            configurations = [
                ModelConfiguration(
                    storeName,
                    url: storeURL
                )
            ]
        }

        if !inMemory {
            Self.preparePersistentStoreUpgrade()
        }

        Self.ensureStoreDirectoryExists()

        let resolvedContainer: ModelContainer
        do {
            resolvedContainer = try ModelContainer(for: schema, configurations: configurations)
        } catch {
            resolvedContainer = Self.resetAndRebuildContainer(schema: schema, configurations: configurations, error: error, inMemory: inMemory)
        }
        container = resolvedContainer

        if inMemory {
            try? seedPreviewData(in: container.mainContext)
        }
    }

    static func preview() -> PersistenceController {
        PersistenceController(inMemory: true)
    }

    private func seedPreviewData(in context: ModelContext) throws {
        let samples: [Note] = [
            Note(text: "Neovim-powered editing.\nPress :help for commands.", title: "Vim sample"),
            Note(text: "This note floats on top.", backgroundHex: "#FFEE58", isFloating: true, title: "Floating"),
            Note(title: "Pinned")
        ]
        samples.forEach(context.insert)
        try context.save()
    }

    private static func resetAndRebuildContainer(schema: Schema, configurations: [ModelConfiguration], error: any Error, inMemory: Bool) -> ModelContainer {
        if inMemory {
            fatalError("Failed to create SwiftData container: \(error.localizedDescription)")
        }

        removePersistentStore(named: "StickiesVim")

        do {
            return try ModelContainer(for: schema, configurations: configurations)
        } catch {
            fatalError("Failed to recreate SwiftData container: \(error.localizedDescription)")
        }
    }

    private static func removePersistentStore(named name: String) {
        let fm = FileManager.default
        let baseURL = storeURL(named: name)
        let candidates = [
            baseURL,
            baseURL.appendingPathExtension("shm"),
            baseURL.appendingPathExtension("wal")
        ]
        for url in candidates {
            try? fm.removeItem(at: url)
        }
    }

    private static func storeURL(named name: String) -> URL {
        let fm = FileManager.default
        let appSupport = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        let bundleID = Bundle.main.bundleIdentifier ?? "StickiesVim"
        let directory = appSupport.appendingPathComponent(bundleID, isDirectory: true)
        try? fm.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory.appendingPathComponent("\(name).store")
    }

    private static func preparePersistentStoreUpgrade() {
        let defaults = UserDefaults.standard
        let schemaVersionKey = "StickiesVimSchemaVersion"
        let currentVersion = 3
        let storedVersion = defaults.integer(forKey: schemaVersionKey)
        if storedVersion < currentVersion {
            removePersistentStore(named: "StickiesVim")
            defaults.set(currentVersion, forKey: schemaVersionKey)
        }
    }

    private static func ensureStoreDirectoryExists() {
        _ = storeURL(named: "StickiesVim")
    }
}
