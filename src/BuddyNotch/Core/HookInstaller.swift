import Foundation

/// Connects the AI agents to the notch: merges our hook entries into each agent's own config,
/// leaving every other hook untouched. Idempotent; backs the original up once (*.buddy-backup).
enum HookInstaller {
    struct Agent {
        let name: String
        let dir: String        // present when the agent is installed
        let file: String       // config file we merge into
        let template: String   // hooks/<template> in the resources
        var detect: [String] = []  // other paths that mean "installed" (besides dir)
    }
    static let marker = ".buddy-notch/hook.sh"
    private static let h = NSHomeDirectory()
    static let agents: [Agent] = [
        Agent(name: "Claude Code", dir: h + "/.claude", file: h + "/.claude/settings.json", template: "claude-settings.json"),
        Agent(name: "Codex", dir: h + "/.codex", file: h + "/.codex/hooks.json", template: "codex.json"),
        Agent(name: "Cursor", dir: h + "/.cursor", file: h + "/.cursor/hooks.json", template: "cursor.json"),
        Agent(name: "Copilot CLI", dir: h + "/.copilot", file: h + "/.copilot/hooks/notch.json", template: "copilot.json"),
        // ~/.gemini/config exists for other Google tools too: Antigravity counts only when its app or data is there.
        Agent(name: "Antigravity", dir: "/Applications/Antigravity.app", file: h + "/.gemini/config/hooks.json", template: "antigravity.json",
              detect: [h + "/.gemini/antigravity", h + "/.gemini/antigravity-cli", h + "/.gemini/antigravity-ide"]),
    ]
    static var present: [Agent] {
        agents.filter { a in ([a.dir] + a.detect).contains { FileManager.default.fileExists(atPath: $0) } }
    }

    static func isConnected(_ a: Agent) -> Bool {
        guard let d = FileManager.default.contents(atPath: a.file), let s = String(data: d, encoding: .utf8) else { return false }
        return s.contains(marker)
    }
    /// Connected with the current template (every entry of ours, as it is now).
    static func isUpToDate(_ a: Agent) -> Bool {
        guard isConnected(a), let template = template(a), let d = FileManager.default.contents(atPath: a.file),
              let config = (try? JSONSerialization.jsonObject(with: d)) as? [String: Any] else { return false }
        return same(merge(config, template), config)
    }
    /// Not connected, or connected with an older template.
    static var missing: [Agent] { present.filter { !isUpToDate($0) } }

    /// Connects every installed agent that isn't yet (or brings ours up to date). Returns the names connected.
    @discardableResult
    static func connectAll() -> [String] {
        missing.compactMap { connect($0) ? $0.name : nil }
    }
    /// At launch: agents the user already connected get the current hooks (fixes, new events), the others are left alone.
    @discardableResult
    static func updateConnected() -> [String] {
        present.filter { isConnected($0) && !isUpToDate($0) }.compactMap { connect($0) ? $0.name : nil }
    }

    static func template(_ a: Agent) -> [String: Any]? {
        guard let td = FileManager.default.contents(atPath: AppInstall.resource("hooks/" + a.template)) else { return nil }
        return (try? JSONSerialization.jsonObject(with: td)) as? [String: Any]
    }
    static func json(_ v: Any) -> String {
        guard JSONSerialization.isValidJSONObject(v) else { return "\(v)" }      // a plain value ("version": 1)
        return (try? JSONSerialization.data(withJSONObject: v, options: [.sortedKeys])).flatMap { String(data: $0, encoding: .utf8) }?
            .replacingOccurrences(of: "\\/", with: "/") ?? ""
    }
    static func same(_ x: Any, _ y: Any) -> Bool { json(x) == json(y) }
    static func ours(_ v: Any) -> Bool { json(v).contains(marker) }

    static func connect(_ a: Agent) -> Bool {
        let fm = FileManager.default
        guard let template = template(a) else {
            notchLog("hooks: template missing for \(a.name)"); return false
        }
        var config: [String: Any] = [:]
        if let d = fm.contents(atPath: a.file), !d.isEmpty {
            guard let c = (try? JSONSerialization.jsonObject(with: d)) as? [String: Any] else {
                notchLog("hooks: \(a.file) is not valid JSON, left alone"); return false
            }
            config = c
            let backup = a.file + ".buddy-backup"
            if !fm.fileExists(atPath: backup) { fm.createFile(atPath: backup, contents: d, attributes: [.posixPermissions: 0o600]) }
        }
        let merged = merge(config, template)
        guard let out = try? JSONSerialization.data(withJSONObject: merged, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]) else { return false }
        try? fm.createDirectory(atPath: (a.file as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
        guard fm.createFile(atPath: a.file, contents: out) else { return false }
        if a.template == "codex.json" { enableCodexHooks() }
        notchLog("hooks: connected \(a.name)")
        return true
    }

    /// Puts the template's entries in the config: ours are replaced by the current ones (so an update reaches
    /// users already connected), everything else stays as it is.
    static func merge(_ config: [String: Any], _ template: [String: Any]) -> [String: Any] {
        var out = config
        for (k, v) in template where k != "hooks" { if out[k] == nil || ours(out[k]!) { out[k] = v } }
        // Files organised by named groups (Antigravity) have no "hooks" table: don't invent one.
        guard template["hooks"] != nil else { return out }
        var hooks = config["hooks"] as? [String: Any] ?? [:]
        for (event, entries) in template["hooks"] as? [String: Any] ?? [:] {
            let list = (hooks[event] as? [Any] ?? []).filter { !ours($0) } + (entries as? [Any] ?? [])
            hooks[event] = list
        }
        out["hooks"] = hooks
        return out
    }

    /// Codex runs hooks only with `[features] hooks = true` in config.toml. TOML refuses a table defined twice,
    /// so the features table is found however it is written: `[features]` (maybe with a comment), dotted
    /// `features.x = …` keys, or an inline `features = { … }` (left alone: the user's).
    static func enableCodexHooks() {
        let path = h + "/.codex/config.toml"
        let text = (try? String(contentsOfFile: path, encoding: .utf8)) ?? ""
        if let out = codexHooksEnabled(text) { try? out.write(toFile: path, atomically: true, encoding: .utf8) }
    }
    /// `text` with hooks turned on, or nil to leave the file as it is.
    static func codexHooksEnabled(_ text: String) -> String? {
        var text = text
        let lines = text.components(separatedBy: "\n")
        func matches(_ line: String, _ pattern: String) -> Bool { line.range(of: pattern, options: .regularExpression) != nil }
        let header = #"^\s*\[\s*features\s*\]\s*(#.*)?$"#
        // Root-table keys: before the first table header.
        let root = lines.prefix { !matches($0, #"^\s*\["#) }
        if root.contains(where: { matches($0, #"^\s*features\s*\.\s*hooks\s*="#) || matches($0, #"^\s*features\s*="#) }) { return nil }
        if let last = root.lastIndex(where: { matches($0, #"^\s*features\s*\."#) }) {
            var l = lines; l.insert("features.hooks = true", at: last + 1)
            return l.joined(separator: "\n")
        }
        guard let i = lines.firstIndex(where: { matches($0, header) }) else {
            text += (text.isEmpty || text.hasSuffix("\n") ? "" : "\n") + "\n[features]\nhooks = true\n"
            return text
        }
        // Inside the [features] table, up to the next table header.
        var j = i + 1
        while j < lines.count, !lines[j].trimmingCharacters(in: .whitespaces).hasPrefix("[") {
            if matches(lines[j], #"^\s*hooks\s*="#) { return nil }   // user's choice stays
            j += 1
        }
        var l = lines; l.insert("hooks = true", at: i + 1)
        return l.joined(separator: "\n")
    }
}
