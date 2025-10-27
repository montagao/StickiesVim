import AppKit
import SwiftUI

extension Color {
    init(hex: String) {
        let cleaned = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        var int: UInt64 = 0
        Scanner(string: cleaned).scanHexInt64(&int)
        let r, g, b, a: UInt64
        switch cleaned.count {
        case 3: // RGB (12-bit)
            (r, g, b, a) = (
                (int >> 8) * 17,
                ((int >> 4) & 0xF) * 17,
                (int & 0xF) * 17,
                255
            )
        case 6: // RGB (24-bit)
            (r, g, b, a) = (
                int >> 16,
                (int >> 8) & 0xFF,
                int & 0xFF,
                255
            )
        case 8: // ARGB (32-bit)
            (r, g, b, a) = (
                (int >> 16) & 0xFF,
                (int >> 8) & 0xFF,
                int & 0xFF,
                int >> 24
            )
        default:
            (r, g, b, a) = (255, 255, 255, 255)
        }
        self.init(
            .sRGB,
            red: Double(r) / 255,
            green: Double(g) / 255,
            blue: Double(b) / 255,
            opacity: Double(a) / 255
        )
    }

    func hexString(includeAlpha: Bool = false) -> String {
        let nsColor = NSColor(self)
        guard let rgb = nsColor.usingColorSpace(.sRGB) else { return "#FFFFFF" }
        let r = UInt64(rgb.redComponent * 255)
        let g = UInt64(rgb.greenComponent * 255)
        let b = UInt64(rgb.blueComponent * 255)
        if includeAlpha {
            let a = UInt64(rgb.alphaComponent * 255)
            return String(format: "#%02lX%02lX%02lX%02lX", a, r, g, b)
        }
        return String(format: "#%02lX%02lX%02lX", r, g, b)
    }
}

extension Color {
    /// Returns a complementary color for a given background hex string.
    /// Uses HSB hue rotation by 180° while preserving saturation/brightness.
    static func complementary(forHex hex: String) -> Color {
        let base = NSColor(Color(hex: hex))
        guard let rgb = base.usingColorSpace(.sRGB) else { return Color.white }
        var hue: CGFloat = 0
        var sat: CGFloat = 0
        var bri: CGFloat = 0
        var alpha: CGFloat = 0
        rgb.getHue(&hue, saturation: &sat, brightness: &bri, alpha: &alpha)
        let compHue = fmod(hue + 0.5, 1.0)
        return Color(hue: Double(compHue), saturation: Double(max(0.15, sat)), brightness: Double(min(1.0, max(0.35, bri))), opacity: Double(alpha))
    }
}

extension Color {
    /// Accent color tuned for outlines/glows on this background.
    /// Starts from the complementary hue and warms it slightly to feel natural.
    static func accentForHex(_ hex: String) -> Color {
        let base = NSColor(Color(hex: hex))
        guard let rgb = base.usingColorSpace(.sRGB) else { return Color.accentColor }
        var h: CGFloat = 0, s: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        rgb.getHue(&h, saturation: &s, brightness: &b, alpha: &a)
        // Complementary with a small warm bias (-0.03 turn ≈ -11°)
        let compHue = fmod(h + 0.5 - 0.03 + 1.0, 1.0)
        // Ensure enough saturation/brightness to read as a ring
        let sat = max(0.35, min(0.9, s * 0.9 + 0.25))
        let bri = max(0.55, min(1.0, b * 0.85 + 0.35))
        return Color(hue: Double(compHue), saturation: Double(sat), brightness: Double(bri), opacity: 1.0)
    }

    /// Linearly interpolates between `self` and `other` in sRGB space.
    func mixing(with other: Color, amount: Double) -> Color {
        let clamped = max(0, min(1, amount))
        guard
            let base = NSColor(self).usingColorSpace(.sRGB),
            let blended = NSColor(other).usingColorSpace(.sRGB)
        else {
            return self
        }
        let w = CGFloat(clamped)
        let r = base.redComponent * (1 - w) + blended.redComponent * w
        let g = base.greenComponent * (1 - w) + blended.greenComponent * w
        let b = base.blueComponent * (1 - w) + blended.blueComponent * w
        let a = base.alphaComponent * (1 - w) + blended.alphaComponent * w
        return Color(.sRGB, red: Double(r), green: Double(g), blue: Double(b), opacity: Double(a))
    }

    func lightened(by amount: Double) -> Color {
        mixing(with: .white, amount: amount)
    }

    func darkened(by amount: Double) -> Color {
        mixing(with: .black, amount: amount)
    }
}
