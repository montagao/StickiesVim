import SwiftUI
import AppKit
import Foundation
import Combine
import MessagePack
import NvimView
import NvimApi
import SwiftData

struct NeovimNoteEditor: NSViewRepresentable {
    var note: Note
    var onModeChange: (String) -> Void
    var onStatusChange: (String) -> Void
    var onError: (String) -> Void
    var fontSize: CGFloat

    func makeCoordinator() -> Coordinator {
        Coordinator(parent: self, note: note)
    }

    func makeNSView(context: Context) -> NSView {
        context.coordinator.makeView()
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        context.coordinator.update(parent: self, note: note)
    }
}

@MainActor
final class Coordinator: NSObject, NvimViewDelegate {
    private var parent: NeovimNoteEditor
    private var note: Note
    private var nvimView: NvimView?
    private var currentBuffer: NvimApi.Buffer?
    private var lastSyncedText: String
    private var lastBufferName: String?
    private var didReportMissingBinary = false
    private var lastAppliedBackgroundHex: String?
    private var pendingPersistTask: Task<Void, Never>?
    private let persistDelayNs: UInt64 = 150_000_000 // 150ms debounce
    private var autosaveLoopTask: Task<Void, Never>?
    private var isBufferDirty: Bool = false
    private var focusObserver: NSObjectProtocol?
    private var lastAppliedFontSignature: String?
    private var preferenceCancellables: Set<AnyCancellable> = []

    init(parent: NeovimNoteEditor, note: Note) {
        self.parent = parent
        self.note = note
        self.lastSyncedText = note.text
        super.init()
        observePreferences()
    }

    private func registerFocusObserverIfNeeded() {
        guard focusObserver == nil else { return }
        debug("registerFocusObserverIfNeeded for note=\(note.uuid)")
        focusObserver = NotificationCenter.default.addObserver(
            forName: .stickiesWindowFocusChanged,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            guard let info = notification.userInfo,
                  let uuid = info["uuid"] as? String,
                  let active = info["active"] as? Bool else { return }
            Task { @MainActor [weak self] in
                guard let self, uuid == self.note.uuid.uuidString else { return }
                self.debug("focus event for note=\(self.note.uuid) active=\(active)")
                await self.applyCursorBlink(isActive: active)
            }
        }
    }

    private func debug(_ message: String) {
        parent.onStatusChange("Debug: \(message)")
        print("[StickiesVim][Debug] \(message)")
    }

    private func observePreferences() {
        let prefs = AppPreferences.shared
        prefs.$fontName
            .dropFirst()
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                guard let self else { return }
                self.applyFontPreferences(force: true)
            }
            .store(in: &preferenceCancellables)

        prefs.$autoSaveEnabled
            .dropFirst()
            .receive(on: RunLoop.main)
            .sink { [weak self] enabled in
                guard let self else { return }
                if enabled {
                    if self.isBufferDirty {
                        self.schedulePersist()
                        self.startAutosaveLoopIfNeeded(forceRestart: true)
                    }
                } else {
                    self.pendingPersistTask?.cancel()
                    self.pendingPersistTask = nil
                    self.stopAutosaveLoop()
                }
            }
            .store(in: &preferenceCancellables)

        prefs.$autoSaveInterval
            .dropFirst()
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                guard let self else { return }
                if self.isBufferDirty {
                    self.startAutosaveLoopIfNeeded(forceRestart: true)
                }
            }
            .store(in: &preferenceCancellables)
    }

    func makeView() -> NSView {
        guard let config = Self.makeConfig() else {
            if !didReportMissingBinary {
                didReportMissingBinary = true
                parent.onError(Self.missingNeovimMessage())
            }
            let label = NSTextView(frame: .zero)
            label.string = Self.missingNeovimMessage()
            label.font = .monospacedSystemFont(ofSize: 13, weight: .regular)
            label.isEditable = false
            label.drawsBackground = false
            return label
        }

        let initialFrame = NSRect(origin: .zero, size: NSSize(width: 400, height: 400))
        let nvimView = NvimView(frame: initialFrame, config: config)
        nvimView.translatesAutoresizingMaskIntoConstraints = false
        nvimView.delegate = self
        nvimView.usesLigatures = true
        nvimView.isLeftOptionMeta = true
        nvimView.isRightOptionMeta = true
        self.nvimView = nvimView
        applyFontPreferences(force: true)
        registerFocusObserverIfNeeded()
        debug("NvimView created for note=\(note.uuid) textLen=\(note.text.count)")
        return nvimView
    }

    func update(parent: NeovimNoteEditor, note: Note) {
        self.parent = parent
        self.note = note
        if note.text != lastSyncedText {
            Task { @MainActor [weak self] in
                await self?.pushTextToBuffer(note.text)
            }
        }
        if note.title != lastBufferName {
            Task { @MainActor [weak self] in
                await self?.setBufferName(note.title)
            }
        }
        if note.backgroundHex != lastAppliedBackgroundHex {
            Task { @MainActor [weak self] in
                await self?.applyNoteColors(hex: note.backgroundHex)
            }
        }
        applyFontPreferences()
    }

    // MARK: NvimViewDelegate

    func isMenuItemKeyEquivalent(_ event: NSEvent) -> Bool {
        false
    }

    func nextEvent(_ event: NvimView.Event) async {
        switch event {
        case .nvimReady:
            debug("nvimReady")
            await handleReady()
        case .bufferWritten(let buffer):
            await persist(buffer: buffer.apiBuffer)
            parent.onStatusChange(Self.savedStatus())
        case .newCurrentBuffer(let buffer):
            debug("newCurrentBuffer handle=\(buffer.apiBuffer.handle)")
            currentBuffer = buffer.apiBuffer
            await setBufferName(note.title)
        case .setDirtyStatus(let isDirty):
            debug("setDirtyStatus=\(isDirty)")
            isBufferDirty = isDirty
            if isDirty {
                schedulePersist()
                startAutosaveLoopIfNeeded()
            } else {
                stopAutosaveLoop()
            }
            parent.onStatusChange(isDirty ? "Modified" : Self.savedStatus())
        case .cursor:
            publishMode()
        case .rpcEvent(let params):
            if let first = params.first?.stringValue {
                debug("rpcEvent=\(first)")
            } else {
                debug("rpcEvent=<unknown>")
            }
            handleRpcEvent(params)
        case .ipcBecameInvalid(let message):
            parent.onError("Neovim IPC became invalid: \(message)")
        case .neoVimStopped:
            parent.onStatusChange("Neovim stopped")
            stopAutosaveLoop()
        default:
            break
        }
    }

    // MARK: Private helpers

    private func handleReady() async {
        guard let nvimView else { return }
        parent.onStatusChange("Neovim ready")
        publishMode()

        let bufferResult = await nvimView.api.nvimGetCurrentBuf()
        switch bufferResult {
        case .success(let buffer):
            currentBuffer = buffer
            await configureBuffer(buffer)
            debug("configured buffer; pushing textLen=\(note.text.count)")
            await pushTextToBuffer(note.text)
            await setBufferName(note.title)
            await applyNoteColors(hex: note.backgroundHex)
            let isKey = nvimView.window?.isKeyWindow ?? true
            debug("apply initial cursor blink; isKey=\(isKey)")
            await applyCursorBlink(isActive: isKey)
            // Ensure the editor has keyboard focus so the user can type immediately.
            DispatchQueue.main.async { [weak nvimView] in
                nvimView?.beFirstResponder()
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.30) { [weak nvimView] in
                nvimView?.beFirstResponder()
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.80) { [weak nvimView] in
                nvimView?.beFirstResponder()
            }
        case .failure(let error):
            parent.onError("Failed to acquire buffer: \(error)")
        }
    }

    private func configureBuffer(_ buffer: NvimApi.Buffer) async {
        guard let nvimView else { return }
        _ = await nvimView.api.nvimCommand(command: "setlocal nobackup nowritebackup noswapfile noundofile")
        _ = await nvimView.api.nvimCommand(command: "setlocal bufhidden=hide")
        _ = await nvimView.api.nvimCommand(command: "set termguicolors")
        _ = await nvimView.api.nvimCommand(command: "set updatetime=200")
        _ = await nvimView.api.nvimCommand(command: "set laststatus=0 noruler noshowmode noshowcmd cmdheight=0 showtabline=0 winbar=")
        // Keep Neovim at its default line spacing to avoid extra top/baseline padding.
        _ = await nvimView.api.nvimCommand(command: "set linespace=0")

        // Autocommands to keep SwiftData in sync.
        // Install line-by-line to avoid multi-line :command parsing issues.
        _ = await nvimView.api.nvimCommand(command: "augroup StickiesVimSync")
        _ = await nvimView.api.nvimCommand(command: "autocmd!")
        _ = await nvimView.api.nvimCommand(command: "autocmd TextChanged,TextChangedI,TextChangedP <buffer> call rpcnotify(0, 'stickies_sync')")
        _ = await nvimView.api.nvimCommand(command: "augroup END")
        debug("installed autocmds for TextChanged* (no InsertCharPre)")

        let toggleResult = await nvimView.api.nvimExec2(
            src: Self.markdownToggleLuaScript(),
            opts: [:],
            errWhenBlocked: false
        )
        switch toggleResult {
        case .success:
            parent.onStatusChange("Debug: Markdown TODO shortcuts loaded")
            print("[StickiesVim] Markdown TODO shortcuts injected")
        case .failure(let error):
            parent.onError("Failed to install markdown shortcuts: \(error)")
            print("[StickiesVim][Error] Failed to install markdown shortcuts: \(error)")
        }
    }

    private func applyCursorBlink(isActive: Bool) async {
        guard let nvimView else { return }
        let cmd: String
        if isActive {
            cmd = "set guicursor=a:block-blinkwait300-blinkon300-blinkoff300-VimrDefaultCursor,i:ver25-blinkwait300-blinkon300-blinkoff300-VimrInsertCursor"
        } else {
            cmd = "set guicursor=a:block-VimrDefaultCursor,i:ver25-VimrInsertCursor"
        }
        debug("applyCursorBlink active=\(isActive) sending: \(cmd)")
        let res = await nvimView.api.nvimCommand(command: cmd)
        switch res {
        case .success:
            debug("applyCursorBlink OK")
        case .failure(let err):
            debug("applyCursorBlink error: \(err)")
        }
    }

    private func applyFontPreferences(force: Bool = false) {
        guard let nvimView else { return }
        let desired = parent.fontSize
        let font = AppPreferences.shared.editorFont(ofSize: desired)
        let signature = "\(font.fontName)#\(String(format: "%.4f", font.pointSize))"
        guard force || signature != lastAppliedFontSignature else { return }
        lastAppliedFontSignature = signature
        nvimView.font = font
    }

    private func pushTextToBuffer(_ text: String) async {
        guard let nvimView, let buffer = currentBuffer else { return }
        lastSyncedText = text
        let lines = Self.lines(for: text)
        debug("pushTextToBuffer lines=\(lines.count) len=\(text.count)")
        let result = await nvimView.api.nvimBufSetLines(
            buffer: buffer,
            start: 0,
            end: -1,
            strict_indexing: false,
            replacement: lines
        )
        if case let .failure(error) = result {
            parent.onError("Failed to send text to Neovim: \(error)")
        } else {
            lastSyncedText = text
            _ = await nvimView.api.nvimCommand(command: "set nomodified")
        }
    }

    private func persist(buffer: NvimApi.Buffer) async {
        guard let nvimView else { return }
        let linesResult = await nvimView.api.nvimBufGetLines(
            buffer: buffer,
            start: 0,
            end: -1,
            strict_indexing: false,
            errWhenBlocked: false
        )
        switch linesResult {
        case .success(let lines):
            let text = Self.text(from: lines)
            guard text != lastSyncedText else { return }
            lastSyncedText = text
            debug("persist fetched lines=\(lines.count) len=\(text.count)")
            note.text = text
            note.updateTimestamp()
            AppPreferences.shared.writeBackupIfNeeded(for: note, contents: text)
            if let context = note.modelContext {
                do { try context.save(); debug("context.save() OK") } catch {
                    parent.onError("Failed to save note: \(error)")
                }
            } else {
                debug("note.modelContext == nil (not inserted?)")
            }
            parent.onStatusChange(Self.savedStatus())
        case .failure(let error):
            parent.onError("Failed to read from Neovim: \(error)")
        }
    }

    private func publishMode() {
        guard let mode = nvimView?.mode else { return }
        parent.onModeChange(Self.displayMode(for: mode))
    }

    private func schedulePersist() {
        guard AppPreferences.shared.autoSaveEnabled else { return }
        pendingPersistTask?.cancel()
        pendingPersistTask = Task { @MainActor [weak self] in
            guard let self else { return }
            try? await Task.sleep(nanoseconds: persistDelayNs)
            if Task.isCancelled { return }
            if let buffer = self.currentBuffer {
                await self.persist(buffer: buffer)
            }
        }
    }

    private func startAutosaveLoopIfNeeded(forceRestart: Bool = false) {
        guard AppPreferences.shared.autoSaveEnabled else { return }
        if forceRestart {
            autosaveLoopTask?.cancel()
            autosaveLoopTask = nil
        }
        guard autosaveLoopTask == nil else { return }
        let interval = AppPreferences.shared.autoSaveIntervalNanoseconds
        debug("autosave loop start (interval=\(Double(interval) / 1_000_000_000))")
        autosaveLoopTask = Task { @MainActor [weak self] in
            while let self, self.isBufferDirty, AppPreferences.shared.autoSaveEnabled {
                if let buffer = self.currentBuffer {
                    await self.persist(buffer: buffer)
                }
                try? await Task.sleep(nanoseconds: interval)
            }
            await MainActor.run { [weak self] in self?.autosaveLoopTask = nil }
            self?.debug("autosave loop stop")
        }
    }

    private func stopAutosaveLoop() {
        autosaveLoopTask?.cancel()
        autosaveLoopTask = nil
    }

    private func applyNoteColors(hex: String) async {
        guard let nvimView, currentBuffer != nil else { return }
        guard let normalizedHex = Self.normalizedHex(from: hex) else { return }
        guard normalizedHex != lastAppliedBackgroundHex else { return }

        let foregroundHex = Self.preferredForegroundHex(forBackground: normalizedHex)
        let commands = [
            "highlight Normal guibg=\(normalizedHex) guifg=\(foregroundHex)",
            "highlight NormalFloat guibg=\(normalizedHex) guifg=\(foregroundHex)",
            "highlight NonText guifg=\(normalizedHex)",
            "highlight EndOfBuffer guifg=\(normalizedHex)",
            "highlight LineNr guibg=\(normalizedHex) guifg=\(foregroundHex)"
        ]

        for command in commands {
            _ = await nvimView.api.nvimCommand(command: command)
        }

        lastAppliedBackgroundHex = normalizedHex
    }

    private func setBufferName(_ title: String) async {
        guard let nvimView, let buffer = currentBuffer else { return }
        let name = "stickies://note/\(note.uuid.uuidString)"
        if lastBufferName == name { return }
        let result = await nvimView.api.nvimBufSetName(buffer: buffer, name: name)
        if case let .failure(error) = result {
            parent.onError("Failed to set buffer name: \(error)")
        } else {
            lastBufferName = name
        }
    }

    private static func makeConfig() -> NvimView.Config? {
        guard let binary = locateNeovimBinary() else {
            return nil
        }

        let bootstrapContext = NeovimBootstrap.prepare()

        return NvimView.Config(
            usesCustomTabBar: false,
            useInteractiveZsh: false,
            cwd: FileManager.default.homeDirectoryForCurrentUser,
            nvimBinary: binary,
            nvimArgs: ["-u", "NONE", "--noplugin"],
            additionalEnvs: bootstrapContext?.environment ?? [:],
            sourceFiles: bootstrapContext?.sourceFiles ?? []
        )
    }

    private static func locateNeovimBinary() -> String? {
        let env = ProcessInfo.processInfo.environment
        if let override = env["NVIM_BIN"], FileManager.default.isExecutableFile(atPath: override) {
            return override
        }

        let candidates = [
            "/opt/homebrew/bin/nvim",
            "/usr/local/bin/nvim",
            "/usr/bin/nvim"
        ]
        for path in candidates {
            if FileManager.default.isExecutableFile(atPath: path) {
                return path
            }
        }

        if let resolved = try? resolveBinary("nvim"),
           FileManager.default.isExecutableFile(atPath: resolved) {
            return resolved
        }

        return nil
    }

    private static func resolveBinary(_ command: String) throws -> String {
        let task = Process()
        task.launchPath = "/usr/bin/env"
        task.arguments = ["which", command]
        let pipe = Pipe()
        task.standardOutput = pipe
        try task.run()
        task.waitUntilExit()
        guard task.terminationStatus == 0 else {
            throw NSError(domain: NSPOSIXErrorDomain, code: Int(task.terminationStatus))
        }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        let path = String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        return path
    }

    private static func lines(for text: String) -> [String] {
        let normalized = text.replacingOccurrences(of: "\r\n", with: "\n")
        let components = normalized.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        if components.isEmpty {
            return [""]
        }
        return components
    }

    private static func text(from lines: [String]) -> String {
        lines.joined(separator: "\n")
    }

    private static func displayMode(for mode: CursorModeShape) -> String {
        switch mode {
        case .normal: return "NORMAL"
        case .insert: return "INSERT"
        case .visual, .visualExclusive: return "VISUAL"
        case .replace: return "REPLACE"
        case .operatorPending: return "OPERATOR"
        case .cmdlineNormal, .cmdlineInsert, .cmdlineReplace: return "COMMAND"
        case .terminalMode: return "TERMINAL"
        default: return mode.rawValue.uppercased()
        }
    }

    private static func savedStatus() -> String {
        let formatter = DateFormatter()
        formatter.timeStyle = .short
        return "Saved \(formatter.string(from: Date()))"
    }

    private static func missingNeovimMessage() -> String {
        "Neovim binary could not be located.\nInstall Neovim (e.g. `brew install neovim`) or set NVIM_BIN to the executable path."
    }

    private static func normalizedHex(from raw: String) -> String? {
        var hex = raw.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        if hex.hasPrefix("#") {
            hex.removeFirst()
        }
        guard hex.count == 6, Int(hex, radix: 16) != nil else { return nil }
        return "#\(hex)"
    }

    private static func preferredForegroundHex(forBackground hex: String) -> String {
        guard let rgb = rgbComponents(from: hex) else { return "#202020" }
        let luminance = 0.2126 * rgb.r + 0.7152 * rgb.g + 0.0722 * rgb.b
        return luminance > 0.6 ? "#202020" : "#F8F8F8"
    }

    private static func rgbComponents(from hex: String) -> (r: Double, g: Double, b: Double)? {
        var hexString = hex
        if hexString.hasPrefix("#") {
            hexString.removeFirst()
        }
        guard hexString.count == 6, let value = Int(hexString, radix: 16) else { return nil }
        let r = Double((value >> 16) & 0xFF) / 255.0
        let g = Double((value >> 8) & 0xFF) / 255.0
        let b = Double(value & 0xFF) / 255.0
        return (r, g, b)
    }

    private static func markdownToggleLuaScript() -> String {
        return #"""
lua <<EOF
if not _G.stickies_toggle_markdown_todo then
  local rpc = vim.rpcnotify

  local function emit_debug(message)
    vim.api.nvim_out_write('[Stickies] ' .. message .. '\n')
    rpc(0, 'stickies_debug', message)
  end

  local labels = {
    bullet = '-',
    unchecked = '- [ ]',
    checked = '- [x]',
  }

  local function analyse(line)
    local indent = line:match("^(%s*)") or ""
    local remainder = line:sub(#indent + 1)

    local had_bullet = false
    local bullet, rest = remainder:match("^([-*+])%s+(.*)$")
    if bullet then
      had_bullet = true
    else
      local maybe_bullet, maybe_rest = remainder:match("^([-*+])%s*(.*)$")
      if maybe_bullet and (maybe_rest == '' or maybe_rest:match("^%[[^%]]%]")) then
        bullet = maybe_bullet
        rest = maybe_rest
        had_bullet = true
      end
    end

    if not bullet then
      bullet = '-'
      rest = remainder
    end

    rest = rest or ''
    local box = rest:match("^%[.%]")
    local state
    local text = rest

    if box then
      local box_char = box:sub(2, 2)
      text = rest:sub(#box + 1)
      text = text:gsub("^%s+", '')
      if box_char:lower() == 'x' then
        state = 'checked'
      else
        state = 'unchecked'
      end
    elseif had_bullet then
      state = 'bullet'
      text = text:gsub("^%s+", '')
    else
      state = 'none'
      text = text:gsub("^%s+", '')
    end

    return {
      indent = indent,
      bullet = bullet,
      text = text,
      state = state,
    }
  end

  local function rebuild(info, target)
    local text = info.text or ''
    local line = info.indent .. (info.bullet ~= '' and info.bullet or '-')

    if target == 'unchecked' then
      line = line .. ' [ ]'
    elseif target == 'checked' then
      line = line .. ' [x]'
    end

    if text ~= '' then
      line = line .. ' ' .. text
    end

    return line
  end

  local function next_state(state)
    if state == 'none' then
      return 'bullet'
    elseif state == 'bullet' then
      return 'unchecked'
    elseif state == 'unchecked' then
      return 'checked'
    else
      return 'bullet'
    end
  end

  _G.stickies_toggle_markdown_todo = function(mode)
    local start_row, end_row

    if mode == 'v' then
      start_row = vim.fn.getpos("'<")[2]
      end_row = vim.fn.getpos("'>")[2]
    else
      local pos = vim.api.nvim_win_get_cursor(0)
      start_row = pos[1]
      end_row = pos[1]
    end

    if start_row > end_row then
      start_row, end_row = end_row, start_row
    end

    local buf = vim.api.nvim_get_current_buf()
    local lines = vim.api.nvim_buf_get_lines(buf, start_row - 1, end_row, false)
    local changed = false
    local counts = {bullet = 0, unchecked = 0, checked = 0}
    local changed_rows = {}

    for idx, line in ipairs(lines) do
      local info = analyse(line)
      local target = next_state(info.state)
      local new_line = rebuild(info, target)
      if new_line ~= line then
        lines[idx] = new_line
        changed = true
        counts[target] = counts[target] + 1
        table.insert(changed_rows, {row = start_row + idx - 1, state = target})
      end
    end

    if changed then
      vim.api.nvim_buf_set_lines(buf, start_row - 1, end_row, false, lines)
      local message
      if #changed_rows == 1 then
        local entry = changed_rows[1]
        message = string.format('TODO toggle line %d → %s', entry.row, labels[entry.state])
      else
        local order = {'bullet', 'unchecked', 'checked'}
        local parts = {}
        for _, key in ipairs(order) do
          local count = counts[key]
          if count and count > 0 then
            table.insert(parts, string.format('%d→%s', count, labels[key]))
          end
        end
        local summary = table.concat(parts, ', ')
        if summary == '' then
          summary = 'changes applied'
        end
        local first_row = changed_rows[1].row
        local last_row = changed_rows[#changed_rows].row
        local range_desc
        if first_row == last_row then
          range_desc = string.format('line %d', first_row)
        else
          range_desc = string.format('lines %d-%d', first_row, last_row)
        end
        message = string.format('TODO toggle %s on %s', summary, range_desc)
      end
      emit_debug(message)
    else
      emit_debug('TODO toggle: no changes')
    end
  end

  _G.stickies_emit_todo_debug = emit_debug
end

local emit_debug = _G.stickies_emit_todo_debug
  or function(message)
    vim.api.nvim_out_write('[Stickies] ' .. message .. '\n')
    vim.rpcnotify(0, 'stickies_debug', message)
  end

local map_opts = {buffer = true, noremap = true, silent = true}
local keys = {'<C-Space>', '<C-@>', '<Nul>'}

local function map_key(lhs)
  vim.keymap.set({'n'}, lhs, function()
    _G.stickies_toggle_markdown_todo('n')
  end, map_opts)

  vim.keymap.set({'v'}, lhs, function()
    _G.stickies_toggle_markdown_todo('v')
    vim.cmd('normal! gv')
  end, map_opts)

  vim.keymap.set({'i'}, lhs, function()
    local pos = vim.api.nvim_win_get_cursor(0)
    local before = vim.api.nvim_get_current_line()
    _G.stickies_toggle_markdown_todo('i')
    local after = vim.api.nvim_get_current_line()
    local delta = #after - #before
    local new_col = pos[2] + delta
    if new_col < 0 then
      new_col = 0
    elseif new_col > #after then
      new_col = #after
    end
    vim.api.nvim_win_set_cursor(0, {pos[1], new_col})
    vim.schedule(function()
      vim.cmd('startinsert')
    end)
  end, map_opts)
end

for _, lhs in ipairs(keys) do
  pcall(map_key, lhs)
end

emit_debug('TODO mappings ready for ' .. table.concat(keys, ', '))
EOF

"""#
    }

    private func handleRpcEvent(_ params: [MessagePackValue]) {
        guard let first = params.first?.stringValue else { return }
        switch first {
        case "stickies_sync":
            debug("RPC stickies_sync")
            schedulePersist()
            parent.onStatusChange("Modified")
        case "stickies_debug":
            let messageValue = params.count > 1 ? params[1] : params.first
            if let message = messageValue?.stringValue {
                parent.onStatusChange("Debug: \(message)")
                print("[StickiesVim][Debug] \(message)")
            }
        default:
            break
        }
    }
}
