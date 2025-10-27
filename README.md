# Stickies Vim

A SwiftUI + AppKit macOS sticky notes app that floats like Apple Stickies and now embeds a full Neovim instance for editing.

## Features

- Multiple note windows via `WindowGroup`, each persisted with SwiftData
- Optional floating level (`NSWindow.Level.floating`) and `canJoinAllSpaces` collection behavior
- Full Neovim editing via the embedded VimR `NvimView`
- Status surface that mirrors Neovim mode and save state
- SwiftData persistence with preview seed data and CloudKit-ready container configuration

## Project Layout

- `Sources/StickiesVimApp/Models/Note.swift` – `@Model` backing each sticky, storing window metrics, floating flag, color, plain-text payload, and title
- `Sources/StickiesVimApp/Persistence/PersistenceController.swift` – sets up the SwiftData `ModelContainer` (shared + preview)
- `Sources/StickiesVimApp/Scenes/NoteWindowScene.swift` – declares window scenes and app commands
- `Sources/StickiesVimApp/Views/NoteWindowView.swift` – main sticky UI (title, Neovim editor, status bar, toolbar)
- `Sources/StickiesVimApp/Views/NoteLibraryView.swift` – list of notes with shortcuts to open/duplicate/delete
- `Sources/StickiesVimApp/Views/Components/` – reusable AppKit bridges (`NeovimNoteEditor`, `WindowConfiguratorView`)
- `Vendor/VimR/` – vendored VimR modules (`Commons`, `NvimApi`, `NvimView`, `Tabs`)
- `Tests/StickiesVimAppTests/` – lightweight SwiftData sanity checks

## Running

1. Install Neovim (`brew install neovim`) or provide the path to an existing executable via the `NVIM_BIN` environment variable.
2. `open Package.swift` in Xcode 15 (or newer) and let it generate an app target.
3. Ensure the deployment target is macOS 14 or higher.
4. Enable the SwiftData capability (and optionally iCloud with CloudKit).
5. Run the `StickiesVimApp` scheme.

If you prefer a pure SPM workflow:

```bash
swift build
NVIM_BIN=/path/to/nvim swift run StickiesVimApp   # launches the app bundle produced by swift build
```

> Tip: `swift run` handles launching the `.app` bundle for executable SwiftUI packages on macOS.

When integrating into an existing Xcode project:

1. Create a new macOS App project (SwiftUI, macOS 14+) or add these sources to a workspace.
2. Add the SwiftData capability (requires macOS 14). Enable iCloud + CloudKit if you want sync.
3. Add the `Vendor/VimR` directory and its Swift packages to your workspace, then link the `NvimView` product to your app target.
4. Ensure Neovim is available on the target machine (`NVIM_BIN` or one of the standard Homebrew paths).

## Testing

```bash
swift test
```

Note: SwiftData requires macOS 14 and Swift 5.9+. Ensure your toolchain matches.

## Next Steps

1. Bundle a signed Neovim runtime (populate `Vendor/VimR/NvimView/Sources/NvimView/Resources/{runtime,NvimServer}`).
2. Surface buffer-specific commands (split windows, diagnostics) in the toolbar or menu bar.
3. Persist window Z-order and add quick color presets.
4. Integrate CloudKit sync once app entitlements are configured.
5. Add snapshot/UI tests when the project is imported into Xcode.
# StickiesVim
