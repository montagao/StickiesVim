import Foundation
import Combine
import AppKit

@MainActor
final class AppPreferences: ObservableObject {
    struct Snapshot {
        var fontName: String
        var defaultFontSize: Double
        var autoSaveEnabled: Bool
        var autoSaveInterval: Double
        var backupsEnabled: Bool
        var backupFolderPath: String?
    }

    static let shared = AppPreferences()

    static let systemFontIdentifier = "__system__"

    @Published var fontName: String
    @Published var defaultFontSize: Double
    @Published var autoSaveEnabled: Bool
    @Published var autoSaveInterval: Double
    @Published var backupsEnabled: Bool
    @Published var backupFolderPath: String?

    private let saveDebounce: UInt64 = 200_000_000
    private var saveTask: Task<Void, Never>?
    private var cancellables: Set<AnyCancellable> = []

    private init() {
        let snapshot = Self.loadSnapshot() ?? Self.defaultSnapshot()
        self.fontName = snapshot.fontName
        self.defaultFontSize = snapshot.defaultFontSize
        self.autoSaveEnabled = snapshot.autoSaveEnabled
        self.autoSaveInterval = snapshot.autoSaveInterval
        self.backupsEnabled = snapshot.backupsEnabled
        self.backupFolderPath = snapshot.backupFolderPath
        observeChanges()
    }

    // MARK: - Public helpers

    func editorFont(ofSize size: CGFloat) -> NSFont {
        if fontName == Self.systemFontIdentifier {
            return NSFont.monospacedSystemFont(ofSize: size, weight: .regular)
        }
        if let font = NSFont(name: fontName, size: size) {
            return font
        }
        return NSFont.monospacedSystemFont(ofSize: size, weight: .regular)
    }

    func resolvedBackupFolderURL() -> URL? {
        guard backupsEnabled else { return nil }
        guard let path = backupFolderPath?.trimmingCharacters(in: .whitespacesAndNewlines),
              !path.isEmpty else { return nil }
        let expanded = (path as NSString).expandingTildeInPath
        return URL(fileURLWithPath: expanded, isDirectory: true)
    }

    func backupFileURL(for note: Note) -> URL? {
        guard let folder = resolvedBackupFolderURL() else { return nil }
        let filename = Self.backupFilename(for: note)
        return folder.appendingPathComponent(filename, isDirectory: false)
    }

    func writeBackupIfNeeded(for note: Note, contents: String) {
        guard let url = backupFileURL(for: note) else { return }
        do {
            try ensureDirectoryExists(url.deletingLastPathComponent())
            try contents.write(to: url, atomically: true, encoding: .utf8)
        } catch {
            NSLog("[StickiesVim][Preferences] Failed to write backup: \(error)")
        }
    }

    func setBackupFolder(url: URL) {
        backupFolderPath = url.path
    }

    func availableFontOptions() -> [String] {
        var options: [String] = []
        options.append(Self.systemFontIdentifier)
        let manager = NSFontManager.shared
        var seen = Set<String>()
        for family in manager.availableFontFamilies {
            guard let members = manager.availableMembers(ofFontFamily: family) else { continue }
            for member in members {
                guard let name = member.first as? String else { continue }
                if let font = NSFont(name: name, size: 12), font.isFixedPitch {
                    seen.insert(font.fontName)
                }
            }
        }
        options.append(contentsOf: seen.sorted())
        return options
    }

    func displayName(forFont option: String) -> String {
        if option == Self.systemFontIdentifier {
            return "SF Mono (System)"
        }
        return option
    }

    var autoSaveIntervalNanoseconds: UInt64 {
        let clamped = max(0.1, autoSaveInterval)
        return UInt64(clamped * 1_000_000_000)
    }

    var configFileURL: URL {
        let home = FileManager.default.homeDirectoryForCurrentUser
        let configDir = home.appendingPathComponent(".config", isDirectory: true)
        return configDir.appendingPathComponent("stickiesvim.conf", isDirectory: false)
    }

    func flushToDisk() {
        writeSnapshot(currentSnapshot())
    }

    // MARK: - Private

    private static func defaultSnapshot() -> Snapshot {
        Snapshot(
            fontName: systemFontIdentifier,
            defaultFontSize: 15,
            autoSaveEnabled: true,
            autoSaveInterval: 0.5,
            backupsEnabled: false,
            backupFolderPath: nil
        )
    }

    private static func loadSnapshot() -> Snapshot? {
        let url = sharedConfigURL()
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        guard let contents = try? String(contentsOf: url, encoding: .utf8) else { return nil }
        var values: [String: String] = [:]
        for rawLine in contents.components(separatedBy: .newlines) {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            guard !line.isEmpty, !line.hasPrefix("#") else { continue }
            let parts = line.split(separator: "=", maxSplits: 1).map { String($0).trimmingCharacters(in: .whitespaces) }
            guard parts.count == 2 else { continue }
            values[parts[0]] = parts[1]
        }

        func boolValue(for key: String, default defaultValue: Bool) -> Bool {
            guard let raw = values[key]?.lowercased() else { return defaultValue }
            return ["1", "true", "yes", "on"].contains(raw)
        }

        func doubleValue(for key: String, default defaultValue: Double) -> Double {
            guard let raw = values[key], let value = Double(raw) else { return defaultValue }
            return value
        }

        let snapshot = Snapshot(
            fontName: values["font_name"] ?? systemFontIdentifier,
            defaultFontSize: doubleValue(for: "default_font_size", default: 15),
            autoSaveEnabled: boolValue(for: "auto_save_enabled", default: true),
            autoSaveInterval: max(0.1, doubleValue(for: "auto_save_interval", default: 0.5)),
            backupsEnabled: boolValue(for: "backups_enabled", default: false),
            backupFolderPath: values["backup_folder"].flatMap { $0.isEmpty ? nil : $0 }
        )
        return snapshot
    }

    private func observeChanges() {
        [$fontName.eraseToVoid(),
         $defaultFontSize.eraseToVoid(),
         $autoSaveEnabled.eraseToVoid(),
         $autoSaveInterval.eraseToVoid(),
         $backupsEnabled.eraseToVoid(),
         $backupFolderPath.eraseToVoid()]
            .forEach { publisher in
                publisher
                    .receive(on: RunLoop.main)
                    .sink { [weak self] in self?.scheduleSave() }
                    .store(in: &cancellables)
            }
    }

    private func scheduleSave() {
        saveTask?.cancel()
        saveTask = Task { @MainActor [weak self] in
            guard let self else { return }
            try? await Task.sleep(nanoseconds: saveDebounce)
            if Task.isCancelled { return }
            writeSnapshot(currentSnapshot())
        }
    }

    private func writeSnapshot(_ snapshot: Snapshot) {
        let url = configFileURL
        do {
            try Self.ensureDirectoryExists(url.deletingLastPathComponent())
            let formatter = DateFormatter()
            formatter.dateFormat = "yyyy-MM-dd HH:mm:ss"
            let header = "# StickiesVim configuration\n# Updated \(formatter.string(from: Date()))\n"
            let entries: [String] = [
                "font_name=\(snapshot.fontName)",
                "default_font_size=\(String(format: "%.2f", snapshot.defaultFontSize))",
                "auto_save_enabled=\(snapshot.autoSaveEnabled ? "true" : "false")",
                "auto_save_interval=\(String(format: "%.2f", snapshot.autoSaveInterval))",
                "backups_enabled=\(snapshot.backupsEnabled ? "true" : "false")",
                "backup_folder=\(snapshot.backupFolderPath ?? "")"
            ]
            let text = header + entries.joined(separator: "\n") + "\n"
            try text.write(to: url, atomically: true, encoding: .utf8)
        } catch {
            NSLog("[StickiesVim][Preferences] Failed to write config: \(error)")
        }
    }

    private func currentSnapshot() -> Snapshot {
        Snapshot(
            fontName: fontName,
            defaultFontSize: defaultFontSize,
            autoSaveEnabled: autoSaveEnabled,
            autoSaveInterval: max(0.1, autoSaveInterval),
            backupsEnabled: backupsEnabled,
            backupFolderPath: backupFolderPath
        )
    }

    private static func sanitizeFileComponent(_ text: String) -> String {
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-_ "))
        let mapped = text.unicodeScalars.map { scalar -> Character in
            if allowed.contains(scalar) {
                return Character(String(scalar))
            } else {
                return "_"
            }
        }
        let collapsed = String(mapped).replacingOccurrences(of: " +", with: " ", options: .regularExpression)
        return collapsed.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: " ", with: "_")
    }

    private static func backupFilename(for note: Note) -> String {
        let sanitizedTitle = sanitizeFileComponent(note.title)
        let base: String
        if sanitizedTitle.isEmpty {
            base = "Note"
        } else {
            base = sanitizedTitle
        }
        let suffix = note.uuid.uuidString.prefix(8)
        return "\(base)-\(suffix).md"
    }

    private static func ensureDirectoryExists(_ url: URL) throws {
        var isDir: ObjCBool = false
        if FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir) {
            if isDir.boolValue { return }
            throw NSError(domain: NSPOSIXErrorDomain, code: Int(EEXIST))
        }
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    }

    private func ensureDirectoryExists(_ url: URL) throws {
        try Self.ensureDirectoryExists(url)
    }

    private static func sharedConfigURL() -> URL {
        let home = FileManager.default.homeDirectoryForCurrentUser
        let configDir = home.appendingPathComponent(".config", isDirectory: true)
        return configDir.appendingPathComponent("stickiesvim.conf", isDirectory: false)
    }
}

private extension Published.Publisher where Value == String? {
    func eraseToVoid() -> AnyPublisher<Void, Never> {
        map { _ in () }.eraseToAnyPublisher()
    }
}

private extension Published.Publisher {
    func eraseToVoid() -> AnyPublisher<Void, Never> {
        map { _ in () }.eraseToAnyPublisher()
    }
}
