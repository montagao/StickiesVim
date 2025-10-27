import SwiftData
import XCTest
@testable import StickiesVimApp

@MainActor
final class NoteTests: XCTestCase {
    func testNoteDefaults() {
        let note = Note()
        XCTAssertEqual(note.title, "Untitled")
        XCTAssertEqual(note.text, "New note")
        XCTAssertTrue(note.isFloating)
        XCTAssertGreaterThan(note.windowWidth, 0)
        XCTAssertGreaterThan(note.windowHeight, 0)
    }

    func testCustomInitialization() {
        let custom = Note(
            text: "Hello, world!",
            backgroundHex: "#FFFFFF",
            isFloating: false,
            title: "Custom"
        )
        XCTAssertEqual(custom.text, "Hello, world!")
        XCTAssertEqual(custom.backgroundHex, "#FFFFFF")
        XCTAssertFalse(custom.isFloating)
        XCTAssertEqual(custom.title, "Custom")
    }
}
