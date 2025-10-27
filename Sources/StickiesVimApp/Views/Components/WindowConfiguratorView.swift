import SwiftUI
import AppKit
import SwiftData
import Foundation

extension Notification.Name {
    static let stickiesWindowFocusChanged = Notification.Name("StickiesWindowFocusChanged")
}

struct WindowConfiguratorView: NSViewRepresentable {
    @Bindable var note: Note

    func makeCoordinator() -> Coordinator {
        Coordinator(note: note)
    }

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        DispatchQueue.main.async {
            context.coordinator.attach(to: view)
        }
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        context.coordinator.update(note: note)
    }

    @MainActor
    final class Coordinator: NSObject, NSWindowDelegate {
        private var note: Note
        private weak var window: NSWindow?
        private var isApplyingFrame = false
        private var didApplyInitialFrame = false

        init(note: Note) {
            self.note = note
        }

        func attach(to view: NSView) {
            guard let window = view.window else {
                DispatchQueue.main.async { [weak self, weak view] in
                    if let view, let self {
                        self.attach(to: view)
                    }
                }
                return
            }
            self.window = window
            window.delegate = self
            applyConfiguration(to: window)
            window.makeKeyAndOrderFront(nil)
        }

        func update(note: Note) {
            self.note = note
            guard let window else { return }
            applyConfiguration(to: window)
        }

        private func applyConfiguration(to window: NSWindow) {
            let targetRect = NSRect(
                x: note.windowX,
                y: note.windowY,
                width: note.windowWidth,
                height: note.windowHeight
            )
            if !didApplyInitialFrame {
                isApplyingFrame = true
                window.setFrame(targetRect, display: true)
                isApplyingFrame = false
                didApplyInitialFrame = true
            }
            // Hide the standard titlebar/toolbar visual chrome completely
            window.titleVisibility = .hidden
            window.titlebarAppearsTransparent = true
            window.toolbar = nil
            window.styleMask.insert(.fullSizeContentView)
            window.isMovableByWindowBackground = true
            window.standardWindowButton(.closeButton)?.isHidden = true
            window.standardWindowButton(.miniaturizeButton)?.isHidden = true
            window.standardWindowButton(.zoomButton)?.isHidden = true
            window.titlebarSeparatorStyle = .none
            if let titlebar = window.standardWindowButton(.closeButton)?.superview {
                titlebar.isHidden = true
                titlebar.alphaValue = 0
            }
            window.level = note.isFloating ? .floating : .normal
            if note.isFloating {
                window.collectionBehavior.insert(.canJoinAllSpaces)
            } else {
                window.collectionBehavior.remove(.canJoinAllSpaces)
            }
            window.title = note.title
        }

        func windowDidMove(_ notification: Notification) {
            updateNoteFrame()
        }

        func windowDidEndLiveResize(_ notification: Notification) {
            updateNoteFrame()
        }

        func windowDidResize(_ notification: Notification) {
            updateNoteFrame()
        }

        func windowDidBecomeKey(_ notification: Notification) {
            print("[StickiesVim][Debug] windowDidBecomeKey uuid=\(note.uuid)")
            NotificationCenter.default.post(
                name: .stickiesWindowFocusChanged,
                object: nil,
                userInfo: ["uuid": note.uuid.uuidString, "active": true]
            )
        }

        func windowDidResignKey(_ notification: Notification) {
            print("[StickiesVim][Debug] windowDidResignKey uuid=\(note.uuid)")
            NotificationCenter.default.post(
                name: .stickiesWindowFocusChanged,
                object: nil,
                userInfo: ["uuid": note.uuid.uuidString, "active": false]
            )
        }

        func windowWillClose(_ notification: Notification) {
            if AppDelegate.isTerminating { return }
            deleteNote()
        }

        private func updateNoteFrame() {
            guard !isApplyingFrame, let window else { return }
            let frame = window.frame
            note.windowX = frame.origin.x
            note.windowY = frame.origin.y
            note.windowWidth = frame.size.width
            note.windowHeight = frame.size.height
            note.updateTimestamp()
        }

        private func deleteNote() {
            guard let context = note.modelContext else { return }
            context.delete(note)
            do {
                try context.save()
            } catch {
                assertionFailure("Failed to delete note on close: \(error)")
            }
        }
    }
}
