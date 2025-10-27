import SwiftUI

@main
struct StickiesVimApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    private let persistence = PersistenceController.shared

    var body: some Scene {
        NoteWindowScene(persistence: persistence)
        Settings {
            PreferencesView()
        }
        .modelContainer(persistence.container)
    }
}
