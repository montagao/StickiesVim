import AppKit

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    static var isTerminating = false
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
    }

    func applicationDidBecomeActive(_ notification: Notification) {
        guard let keyWindow = NSApp.keyWindow ?? NSApp.mainWindow else {
            NSApp.windows.first?.makeKeyAndOrderFront(nil)
            return
        }
        keyWindow.makeKeyAndOrderFront(nil)
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        Self.isTerminating = true
        return .terminateNow
    }
}
