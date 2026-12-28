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
    static var missing: [Agent] { present.filter { !isConnected($0) } }

    /// Connects every installed agent that isn't yet. Returns the names connected.
    @discardableResult
    static func connectAll() -> [String] {
        missing.compactMap { connect($0) ? $0.name : nil }
    }

    static func connect(_ a: Agent) -> Bool {
        let fm = FileManager.default
        guard let td = fm.contents(atPath: AppInstall.resource("hooks/" + a.template)),
              let template = (try? JSONSerialization.jsonObject(with: td)) as? [String: Any] else {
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

    /// Adds each template event's entries to the config's, unless ours are already there.
    static func merge(_ config: [String: Any], _ template: [String: Any]) -> [String: Any] {
        var out = config
        for (k, v) in template where k != "hooks" { if out[k] == nil { out[k] = v } }
        // Files organised by named groups (Antigravity) have no "hooks" table: don't invent one.
        guard template["hooks"] != nil else { return out }
        var hooks = config["hooks"] as? [String: Any] ?? [:]
        for (event, entries) in template["hooks"] as? [String: Any] ?? [:] {
            var list = hooks[event] as? [Any] ?? []
            let ours = list.contains { entry in
                (try? JSONSerialization.data(withJSONObject: entry)).flatMap { String(data: $0, encoding: .utf8) }?
                    .replacingOccurrences(of: "\\/", with: "/").contains(marker) == true
            }
            if !ours { list += entries as? [Any] ?? [] }
            hooks[event] = list
        }
        out["hooks"] = hooks
        return out
    }

    /// Codex runs hooks only with `[features] hooks = true` in config.toml.
    static func enableCodexHooks() {
        let path = h + "/.codex/config.toml"
        var text = (try? String(contentsOfFile: path, encoding: .utf8)) ?? ""
        let lines = text.components(separatedBy: "\n")
        guard let i = lines.firstIndex(where: { $0.trimmingCharacters(in: .whitespaces) == "[features]" }) else {
            text += (text.isEmpty || text.hasSuffix("\n") ? "" : "\n") + "\n[features]\nhooks = true\n"
            try? text.write(toFile: path, atomically: true, encoding: .utf8); return
        }
        // Inside the [features] table, up to the next table header.
        var j = i + 1
        while j < lines.count, !lines[j].trimmingCharacters(in: .whitespaces).hasPrefix("[") {
            if lines[j].replacingOccurrences(of: " ", with: "").hasPrefix("hooks=") { return }   // user's choice stays
            j += 1
        }
        var l = lines; l.insert("hooks = true", at: i + 1)
        try? l.joined(separator: "\n").write(toFile: path, atomically: true, encoding: .utf8)
    }
}
