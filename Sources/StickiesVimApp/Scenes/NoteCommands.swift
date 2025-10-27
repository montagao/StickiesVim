import SwiftUI
import SwiftData

private struct EditorFontSizeFocusedKey: FocusedValueKey {
    typealias Value = Binding<Double>
}

extension FocusedValues {
    var editorFontSize: Binding<Double>? {
        get { self[EditorFontSizeFocusedKey.self] }
        set { self[EditorFontSizeFocusedKey.self] = newValue }
    }
}

struct NoteCommands: Commands {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.openWindow) private var openWindow
    @FocusedValue(\.editorFontSize) private var editorFontSize: Binding<Double>?

    private let fontStep: Double = 1

    var body: some Commands {
        CommandMenu("Stickies") {
            Button("New Note") {
                let preferences = AppPreferences.shared
                let defaultFontSize = min(max(preferences.defaultFontSize, Note.minFontSize), Note.maxFontSize)
                let note = Note(fontSize: defaultFontSize)
                modelContext.insert(note)
                try? modelContext.save()
                openWindow(id: "note", value: note.uuid)
            }
            .keyboardShortcut("n", modifiers: [.command])

            Divider()

            Button("Zoom In") { adjustFont(by: fontStep) }
                .keyboardShortcut("=", modifiers: [.command])
                .disabled(editorFontSize == nil)
            Button("Zoom Out") { adjustFont(by: -fontStep) }
                .keyboardShortcut("-", modifiers: [.command])
                .disabled(editorFontSize == nil)
            Button("Actual Size") {
                let preferences = AppPreferences.shared
                editorFontSize?.wrappedValue = min(max(preferences.defaultFontSize, Note.minFontSize), Note.maxFontSize)
            }
                .keyboardShortcut("0", modifiers: [.command])
                .disabled(editorFontSize == nil)
        }
    }

    private func adjustFont(by delta: Double) {
        guard let editorFontSize else { return }
        let candidate = editorFontSize.wrappedValue + delta
        editorFontSize.wrappedValue = min(Note.maxFontSize, max(Note.minFontSize, candidate))
    }
}
