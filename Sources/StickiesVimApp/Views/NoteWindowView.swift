import SwiftUI
import Combine

struct NoteWindowView: View {
    @Bindable var note: Note
    @State private var modeLabel: String = "NORMAL"
    @State private var statusMessage: String = "Connecting…"
    @State private var editorError: String?
    @State private var isActive: Bool = true
    @State private var showHUD: Bool = false
    @State private var isPaletteHovered: Bool = false
    private let palette = StickiesPaletteColor.defaultPalette

    var body: some View {
        let baseColor = Color(hex: note.backgroundHex)
        let paperHighlight = baseColor.lightened(by: 0.06)
        let paperShade = baseColor.darkened(by: 0.04)
        let cardCornerRadius: CGFloat = 18
        ZStack(alignment: .bottomLeading) {
            Color.clear.ignoresSafeArea()
            VStack(spacing: 0) {
                NeovimNoteEditor(
                    note: note,
                    onModeChange: { modeLabel = $0 },
                    onStatusChange: { message in
                        statusMessage = message
                        showHUD = true
                        DispatchQueue.main.asyncAfter(deadline: .now() + 1.4) { showHUD = false }
                        if !message.lowercased().contains("error") {
                            editorError = nil
                        }
                    },
                    onError: { error in
                        editorError = error
                        statusMessage = "Error"
                        showHUD = true
                        DispatchQueue.main.asyncAfter(deadline: .now() + 1.6) { showHUD = false }
                    },
                    fontSize: CGFloat(note.fontSize)
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding(.horizontal, 18)
                .padding(.bottom, 20)
            }
            .background(
                RoundedRectangle(cornerRadius: cardCornerRadius, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [
                                paperHighlight,
                                paperShade
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: cardCornerRadius, style: .continuous)
                            .stroke(baseColor.darkened(by: 0.1).opacity(0.35), lineWidth: 1)
                    )
                    .shadow(color: Color.black.opacity(isActive ? 0.18 : 0.1), radius: 18, x: 0, y: 14)
                    .shadow(color: Color.white.opacity(0.18), radius: 0.5, x: 0, y: 0)
            )
            .overlay {
                if let editorError {
                    VStack(spacing: 12) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .font(.largeTitle)
                        Text(editorError)
                            .multilineTextAlignment(.center)
                            .font(.callout)
                    }
                    .padding(24)
                    .frame(maxWidth: .infinity)
                    .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .padding()
                }
            }
            .overlay(alignment: .bottomLeading) {
                statusHUD(baseColor: baseColor)
                    .opacity(0.32)
            }
            .overlay(alignment: .topTrailing) {
                paletteMenu(baseColor: baseColor)
                    .padding(.trailing, 6)
                    .padding(.top, 6)
            }
            .contextMenu { noteContextMenu(baseColor: baseColor) }
            .animation(.easeOut(duration: 0.2), value: showHUD)
        }
        .background(
            WindowConfiguratorView(note: note)
                .frame(width: 0, height: 0)
                .allowsHitTesting(false)
        )
        .focusedSceneValue(\.editorFontSize, $note.fontSize)
        // Remove the default window toolbar to avoid the titlebar UI.
        .onChange(of: note.title) { _, _ in note.updateTimestamp() }
        .onChange(of: note.backgroundHex) { _, _ in note.updateTimestamp() }
        .onChange(of: note.isFloating) { _, _ in note.updateTimestamp() }
        .onChange(of: note.fontSize) { _, newValue in
            let clamped = min(Note.maxFontSize, max(Note.minFontSize, newValue))
            if clamped != newValue {
                note.fontSize = clamped
            }
            note.updateTimestamp()
        }
        .onReceive(NotificationCenter.default.publisher(for: .stickiesWindowFocusChanged)) { output in
            guard let info = (output as Notification).userInfo,
                  let uuid = info["uuid"] as? String,
                  let active = info["active"] as? Bool,
                  uuid == note.uuid.uuidString else { return }
            withAnimation(.easeInOut(duration: 0.15)) { isActive = active }
        }
        .onDisappear {
            note.updateTimestamp()
        }
    }

    private func statusHUD(baseColor: Color) -> some View {
        let hudFill = baseColor.darkened(by: 0.08).opacity(0.08)
        let separator = baseColor.darkened(by: 0.32).opacity(0.16)
        return HStack(spacing: 6) {
            Text(modeLabel)
                .font(.system(size: 11, weight: .semibold, design: .rounded))
            Rectangle()
                .fill(separator)
                .frame(width: 1, height: 10)
                .opacity(0.45)
            Text(statusMessage)
                .font(.system(size: 11, weight: .medium, design: .rounded))
        }
        .foregroundStyle(Color.primary.opacity(0.48))
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background(
            Capsule()
                .fill(hudFill)
                .overlay(
                    Capsule()
                        .stroke(baseColor.darkened(by: 0.28).opacity(0.09), lineWidth: 0.5)
                )
        )
        .padding(.leading, 18)
        .padding(.bottom, 14)
    }

    @ViewBuilder
    private func paletteMenu(baseColor: Color) -> some View {
        let chipColors = Array(palette.prefix(3))
        Menu {
            noteContextMenu(baseColor: baseColor)
        } label: {
            RoundedRectangle(cornerRadius: 5, style: .continuous)
                .fill(Color(white: 0.92))
                .overlay(
                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                        .stroke(Color.black.opacity(0.08), lineWidth: 0.6)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                        .stroke(Color.white.opacity(0.35), lineWidth: 0.4)
                        .blendMode(.overlay)
                )
                .overlay(alignment: .center) {
                    HStack(spacing: 1) {
                        ForEach(0..<chipColors.count, id: \.self) { index in
                            RoundedRectangle(cornerRadius: 1.5, style: .continuous)
                                .fill(chipColors[index].color.opacity(index == 0 ? 0.9 : 0.78))
                                .frame(width: 4, height: 8)
                        }
                    }
                }
                .frame(width: 16, height: 16)
                .shadow(color: Color.black.opacity(0.22), radius: isPaletteHovered ? 2.3 : 1.2, x: 0, y: 1)
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .buttonStyle(.plain)
        .opacity(0.35)
    }

    @ViewBuilder
    private func noteContextMenu(baseColor: Color) -> some View {
        Button {
            #if DEBUG
            print("[StickiesVim][Debug] Toggle floating for note=\(note.uuid) -> \(!note.isFloating)")
            #endif
            note.isFloating.toggle()
            note.updateTimestamp()
        } label: {
            Label(
                note.isFloating ? "Disable Float on Top" : "Float on Top",
                systemImage: note.isFloating ? "pin.slash" : "pin"
            )
        }
        Divider()
        ForEach(palette) { swatch in
            Button {
                #if DEBUG
                print("[StickiesVim][Debug] Selecting palette color \(swatch.hex) (\(swatch.name)) for note=\(note.uuid)")
                #endif
                note.backgroundHex = swatch.hex
                note.updateTimestamp()
            } label: {
                HStack {
                    Circle()
                        .fill(swatch.color)
                        .frame(width: 12, height: 12)
                    Text(swatch.name)
                    Spacer()
                    if note.backgroundHex.caseInsensitiveCompare(swatch.hex) == .orderedSame {
                        Image(systemName: "checkmark")
                    }
                }
            }
        }
        Divider()
        ColorPicker(
            "Custom…",
            selection: Binding(
                        get: { Color(hex: note.backgroundHex) },
                        set: {
                            let newHex = $0.hexString()
                            note.backgroundHex = newHex
                            note.updateTimestamp()
                            #if DEBUG
                            print("[StickiesVim][Debug] Custom color picker set note=\(note.uuid) hex=\(newHex)")
                            #endif
                        }
                    )
        )
    }

}

private struct StickiesPaletteColor: Identifiable {
    let name: String
    let hex: String

    var id: String { hex.uppercased() }
    var color: Color { Color(hex: hex) }
}

private extension StickiesPaletteColor {
    static let defaultPalette: [StickiesPaletteColor] = [
        .init(name: "Yellow", hex: "#FFF59D"),
        .init(name: "Blue", hex: "#B3E5FC"),
        .init(name: "Green", hex: "#CFECC9"),
        .init(name: "Pink", hex: "#F8BBD0"),
        .init(name: "Purple", hex: "#D1C4E9"),
        .init(name: "Gray", hex: "#ECEFF1")
    ]
}
