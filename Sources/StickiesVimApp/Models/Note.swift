import Foundation
import SwiftData

@Model
final class Note {
    @Attribute(.unique) var uuid: UUID
    @Attribute(.externalStorage) var text: String
    var createdAt: Date
    var updatedAt: Date
    var windowX: Double
    var windowY: Double
    var windowWidth: Double
    var windowHeight: Double
    var backgroundHex: String
    var isFloating: Bool
    var title: String
    var fontSize: Double

    init(
        uuid: UUID = UUID(),
        text: String = Note.defaultText(),
        createdAt: Date = .now,
        updatedAt: Date = .now,
        windowX: Double = 120,
        windowY: Double = 120,
        windowWidth: Double = 260,
        windowHeight: Double = 240,
        backgroundHex: String = "#FFF59D",
        isFloating: Bool = false,
        title: String = "Untitled",
        fontSize: Double = Note.defaultFontSize
    ) {
        self.uuid = uuid
        self.text = text
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.windowX = windowX
        self.windowY = windowY
        self.windowWidth = windowWidth
        self.windowHeight = windowHeight
        self.backgroundHex = backgroundHex
        self.isFloating = isFloating
        self.title = title
        self.fontSize = fontSize
    }

    func updateTimestamp() {
        updatedAt = .now
    }
}

extension Note {
    static func defaultText() -> String {
        "New note"
    }

    static let defaultFontSize: Double = 15
    static let minFontSize: Double = 10
    static let maxFontSize: Double = 32
}
