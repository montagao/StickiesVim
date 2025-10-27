import SwiftUI
import UniformTypeIdentifiers
import AppKit

struct PreferencesView: View {
    @StateObject private var preferences = AppPreferences.shared
    @State private var fontOptions = AppPreferences.shared.availableFontOptions()
    @State private var isPresentingBackupPicker = false

    private var defaultFontSizeBinding: Binding<Double> {
        Binding(
            get: { preferences.defaultFontSize },
            set: { preferences.defaultFontSize = min(max($0, Note.minFontSize), Note.maxFontSize) }
        )
    }

    private var autoSaveIntervalBinding: Binding<Double> {
        Binding(
            get: { preferences.autoSaveInterval },
            set: { preferences.autoSaveInterval = max(0.1, min($0, 10.0)) }
        )
    }

    var body: some View {
        Form {
            Section("Editor") {
                Picker("Default Font", selection: $preferences.fontName) {
                    ForEach(fontOptions, id: \.self) { option in
                        Text(preferences.displayName(forFont: option)).tag(option)
                    }
                }
                .pickerStyle(.menu)

                Stepper(value: defaultFontSizeBinding, in: Note.minFontSize...Note.maxFontSize, step: 1) {
                    HStack {
                        Text("Default Font Size")
                        Spacer()
                        Text("\(Int(preferences.defaultFontSize)) pt").monospacedDigit()
                    }
                }
                Text("Applied to new notes; existing notes retain their own size. Font changes take effect immediately in open editors.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .padding(.top, 3)
            }

            Section("Saving") {
                Toggle("Enable Auto Save", isOn: $preferences.autoSaveEnabled)
                VStack(alignment: .leading) {
                    HStack {
                        Text("Auto Save Interval")
                        Spacer()
                        Text("\(preferences.autoSaveInterval, format: .number.precision(.fractionLength(1))) s")
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                    }
                    Slider(value: autoSaveIntervalBinding, in: 0.1...5.0, step: 0.1)
                        .disabled(!preferences.autoSaveEnabled)
                }
                Text("When enabled, StickiesVim writes editor changes back to SwiftData on this cadence.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .padding(.top, 3)
            }

            Section("Backups") {
                Toggle("Write Backup Copies", isOn: $preferences.backupsEnabled)
                if preferences.backupsEnabled {
                    HStack(alignment: .firstTextBaseline) {
                        Text("Backup Folder")
                        Spacer()
                        Text(pathDisplay(preferences.backupFolderPath))
                            .foregroundStyle(.secondary)
                    }
                    HStack {
                        Button("Choose Folder…") {
                            isPresentingBackupPicker = true
                        }
                        if let target = preferences.resolvedBackupFolderURL(),
                           FileManager.default.fileExists(atPath: target.path) {
                            Button("Reveal in Finder") {
                                NSWorkspace.shared.activateFileViewerSelecting([target])
                            }
                        }
                    }
                    Text("Each note saves a .md snapshot alongside SwiftData whenever autosave runs or you write the buffer.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .padding(.top, 3)
                }
            }

            Section("Configuration File") {
                HStack {
                    Text("Location")
                    Spacer()
                    Text(formatPath(preferences.configFileURL.path))
                        .foregroundStyle(.secondary)
                }
                Button("Open Config File") {
                    preferences.flushToDisk()
                    NSWorkspace.shared.activateFileViewerSelecting([preferences.configFileURL])
                }
            }
        }
        .formStyle(.grouped)
        .frame(minWidth: 420, minHeight: 360)
        .padding()
        .onAppear {
            fontOptions = AppPreferences.shared.availableFontOptions()
            if !fontOptions.contains(preferences.fontName) {
                fontOptions.append(preferences.fontName)
            }
        }
        .onChange(of: preferences.fontName) { _, newValue in
            if !fontOptions.contains(newValue) {
                fontOptions.append(newValue)
            }
        }
        .fileImporter(
            isPresented: $isPresentingBackupPicker,
            allowedContentTypes: [.folder],
            allowsMultipleSelection: false
        ) { result in
            switch result {
            case .success(let urls):
                if let url = urls.first {
                    preferences.setBackupFolder(url: url)
                }
            case .failure(let error):
                NSLog("[StickiesVim][PreferencesView] Folder selection failed: \(error)")
            }
        }
    }

    private func pathDisplay(_ path: String?) -> String {
        guard let path else { return "Not set" }
        return formatPath(path)
    }

    private func formatPath(_ path: String) -> String {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        if path.hasPrefix(home) {
            let index = path.index(path.startIndex, offsetBy: home.count)
            let suffix = path[index...]
            return "~\(suffix)"
        }
        return path
    }
}
