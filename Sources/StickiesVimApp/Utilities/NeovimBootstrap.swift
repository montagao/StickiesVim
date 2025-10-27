import Foundation

@MainActor
enum NeovimBootstrap {
    struct PreparedContext {
        let environment: [String: String]
        let sourceFiles: [URL]
    }

    private static var cachedContext: PreparedContext?
    private static let scriptFileName = "stickies-render-markdown-bootstrap.vim"
    private static let forceRewriteKey = "StickiesForceBootstrap"

    static func prepare() -> PreparedContext? {
        if let cachedContext {
            return cachedContext
        }

        guard let bundleRoot = Bundle.module.url(forResource: "Neovim", withExtension: nil) else {
            print("[StickiesVim][Error] Failed to locate Neovim resources bundle directory")
            return nil
        }

        let pluginURL = bundleRoot
            .appendingPathComponent("pack")
            .appendingPathComponent("stickies")
            .appendingPathComponent("start")
            .appendingPathComponent("render-markdown.nvim")

        guard FileManager.default.fileExists(atPath: pluginURL.path) else {
            print("[StickiesVim][Error] Missing render-markdown.nvim plugin at \(pluginURL.path)")
            return nil
        }

        do {
            let scriptURL = try ensureBootstrapScriptExists()
            let context = PreparedContext(
                environment: [
                    "STICKIES_RENDER_MARKDOWN_PLUGIN": pluginURL.path
                ],
                sourceFiles: [scriptURL]
            )
            cachedContext = context
            return context
        } catch {
            print("[StickiesVim][Error] Failed to prepare render-markdown bootstrap: \(error)")
            return nil
        }
    }

    private static func ensureBootstrapScriptExists() throws -> URL {
        let cachesDirectory = try FileManager.default.url(
            for: .cachesDirectory,
            in: .userDomainMask,
            appropriateFor: nil,
            create: true
        )
        let scriptURL = cachesDirectory.appendingPathComponent(scriptFileName, isDirectory: false)
        let shouldRewrite = UserDefaults.standard.bool(forKey: forceRewriteKey)

        if FileManager.default.fileExists(atPath: scriptURL.path) {
            if shouldRewrite {
                try? FileManager.default.removeItem(at: scriptURL)
            } else {
                return scriptURL
            }
        }

        try NeovimBootstrapScript.contents.write(to: scriptURL, atomically: true, encoding: .utf8)
        if shouldRewrite {
            UserDefaults.standard.removeObject(forKey: forceRewriteKey)
        }
        return scriptURL
    }
}

private enum NeovimBootstrapScript {
    static let contents = """
lua <<STICKIES_RENDER_BOOTSTRAP
local plugin_path = vim.env.STICKIES_RENDER_MARKDOWN_PLUGIN
if not plugin_path or plugin_path == '' then
  vim.api.nvim_err_writeln('[StickiesVim] Missing render-markdown plugin path')
  return
end

local ok, err = pcall(function()
  local uv = vim.loop
  if uv.fs_stat(plugin_path) == nil then
    error('Plugin path not found: ' .. plugin_path)
  end

  local contains_plugin = false
  for path in string.gmatch(vim.o.runtimepath, '([^,]+)') do
    if path == plugin_path then
      contains_plugin = true
      break
    end
  end

  if not contains_plugin then
    vim.opt.runtimepath:prepend(plugin_path)
    local after_path = plugin_path .. '/after'
    if uv.fs_stat(after_path) then
      vim.opt.runtimepath:append(after_path)
    end
  end

  local ok_runtime, runtime_err = pcall(vim.cmd, 'runtime plugin/render-markdown.lua')
  if not ok_runtime then
    error(runtime_err)
  end
end)

if not ok then
  vim.api.nvim_err_writeln('[StickiesVim] render-markdown bootstrap failed: ' .. err)
end
STICKIES_RENDER_BOOTSTRAP
"""
}
