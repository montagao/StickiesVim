import SwiftUI
import SwiftData

struct NoteWindowScene: Scene {
    let persistence: PersistenceController

    var body: some Scene {
        WindowGroup(id: "note", for: UUID.self) { $noteID in
            NoteWindowContainer(noteID: $noteID)
        }
        .modelContainer(persistence.container)
        .defaultSize(width: 280, height: 240)
        .windowStyle(.hiddenTitleBar)
        .commands {
            NoteCommands()
        }

        WindowGroup("All Notes") {
            NoteLibraryView()
        }
        .modelContainer(persistence.container)
        .defaultSize(width: 360, height: 500)
    }
}

private struct StartupRestorerView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.openWindow) private var openWindow
    private let primaryNoteID: UUID?
    @State private var hasRestored = false
    private static var didRestore = false

    init(primaryNoteID: UUID?) {
        self.primaryNoteID = primaryNoteID
    }

    var body: some View {
        Color.clear
            .task {
                guard !hasRestored else { return }
                hasRestored = true
                await restoreNotesIfNeeded()
            }
    }

    @MainActor
    private func restoreNotesIfNeeded() async {
        guard !Self.didRestore else { return }

        let descriptor = FetchDescriptor<Note>(
            sortBy: [SortDescriptor(\.updatedAt, order: .reverse)]
        )
        guard let notes = try? modelContext.fetch(descriptor), !notes.isEmpty else {
            Self.didRestore = true
            return
        }

        Self.didRestore = true

        for note in notes where note.uuid != primaryNoteID {
            openWindow(id: "note", value: note.uuid)
        }
    }
}

private struct NoteWindowContainer: View {
    @Environment(\.modelContext) private var modelContext
    @Binding var noteID: UUID?
    @State private var note: Note?

    var body: some View {
        Group {
            if let note {
                NoteWindowView(note: note)
                    .background(StartupRestorerView(primaryNoteID: note.uuid))
            } else {
                ProgressView()
            }
        }
        .id(note?.backgroundHex ?? "loading")
        .task(id: noteID) {
            await MainActor.run {
                resolveNote()
            }
        }
    }

    @MainActor
    private func resolveNote() {
        let descriptor = FetchDescriptor<Note>(
            sortBy: [SortDescriptor(\.updatedAt, order: .reverse)]
        )
        let existingNotes = (try? modelContext.fetch(descriptor)) ?? []
        func makeDefaultNote() -> Note {
            let preferences = AppPreferences.shared
            let defaultFontSize = min(max(preferences.defaultFontSize, Note.minFontSize), Note.maxFontSize)
            return Note(fontSize: defaultFontSize)
        }

        guard let noteID else {
            if let firstExisting = existingNotes.first {
                note = firstExisting
                self.noteID = firstExisting.uuid
                return
            }

            let newNote = makeDefaultNote()
            modelContext.insert(newNote)
            note = newNote
            self.noteID = newNote.uuid
            do {
                try modelContext.save()
            } catch {
                assertionFailure("Failed to save new note: \\(error)")
            }
            return
        }

        if let existing = existingNotes.first(where: { $0.uuid == noteID }) {
            note = existing
        } else {
            let newNote = makeDefaultNote()
            modelContext.insert(newNote)
            note = newNote
            self.noteID = newNote.uuid
            do {
                try modelContext.save()
            } catch {
                assertionFailure("Failed to save new note: \\(error)")
            }
        }
    }
}
