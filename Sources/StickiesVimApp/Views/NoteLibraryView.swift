import SwiftUI
import SwiftData

struct NoteLibraryView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.openWindow) private var openWindow
    @Query(sort: \Note.updatedAt, order: .reverse) private var notes: [Note]

    var body: some View {
        NavigationStack {
            List {
                ForEach(notes) { note in
                    Button {
                        openWindow(id: "note", value: note.uuid)
                    } label: {
                        HStack {
                            VStack(alignment: .leading) {
                                Text(note.title)
                                    .font(.headline)
                                Text(note.updatedAt, format: .dateTime)
                                    .font(.footnote)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Circle()
                                .fill(Color(hex: note.backgroundHex))
                                .frame(width: 14, height: 14)
                        }
                    }
                    .buttonStyle(.plain)
                    .contextMenu {
                        Button("Duplicate") { duplicate(note) }
                        Button("Delete", role: .destructive) { delete(note) }
                    }
                }
                .onDelete(perform: delete)
            }
            .navigationTitle("Notes")
            .toolbar {
                ToolbarItemGroup(placement: .primaryAction) {
                    Button(action: createNote) {
                        Label("New Note", systemImage: "square.and.pencil")
                    }
                }
            }
            .overlay {
                if notes.isEmpty {
                    ContentUnavailableView(
                        "No Notes",
                        systemImage: "sticky.note",
                        description: Text("Create a new sticky with ⌘N.")
                    )
                }
            }
        }
    }

    private func createNote() {
        let preferences = AppPreferences.shared
        let defaultFontSize = min(max(preferences.defaultFontSize, Note.minFontSize), Note.maxFontSize)
        let note = Note(fontSize: defaultFontSize)
        modelContext.insert(note)
        do {
            try modelContext.save()
        } catch {
            assertionFailure("Failed to save note: \\(error)")
        }
        openWindow(id: "note", value: note.uuid)
    }

    private func duplicate(_ note: Note) {
        let copy = Note(
            text: note.text,
            windowX: note.windowX + 20,
            windowY: note.windowY - 20,
            windowWidth: note.windowWidth,
            windowHeight: note.windowHeight,
            backgroundHex: note.backgroundHex,
            isFloating: note.isFloating,
            title: note.title + " Copy",
            fontSize: note.fontSize
        )
        modelContext.insert(copy)
        do {
            try modelContext.save()
        } catch {
            assertionFailure("Failed to duplicate: \\(error)")
        }
        openWindow(id: "note", value: copy.uuid)
    }

    private func delete(_ note: Note) {
        modelContext.delete(note)
        do {
            try modelContext.save()
        } catch {
            assertionFailure("Failed to delete note: \\(error)")
        }
    }

    private func delete(at offsets: IndexSet) {
        for offset in offsets {
            let note = notes[offset]
            modelContext.delete(note)
        }
        do {
            try modelContext.save()
        } catch {
            assertionFailure("Failed to delete notes: \\(error)")
        }
    }
}
