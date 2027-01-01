// Plain test runner (no Xcode project needed): ./tests/run.sh
import Foundation

func notchLog(_ s: String) {}
enum AppInstall {
    static let repo = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().path
    static func resource(_ n: String) -> String { repo + "/" + n }
}

var failures = 0, passes = 0
func check(_ ok: Bool, _ what: String, line: Int = #line) {
    if ok { passes += 1 } else { failures += 1; print("FAIL line \(line): \(what)") }
}
func template(_ name: String) -> [String: Any] {
    (try! JSONSerialization.jsonObject(with: FileManager.default.contents(atPath: AppInstall.resource("hooks/" + name))!)) as! [String: Any]
}
func hookCount(_ c: [String: Any]) -> Int { (c["hooks"] as? [String: Any] ?? [:]).values.reduce(0) { $0 + (($1 as? [Any])?.count ?? 0) } }
func json(_ o: Any) -> String { String(data: try! JSONSerialization.data(withJSONObject: o), encoding: .utf8)! }

// MARK: HookInstaller.merge
for name in ["claude-settings.json", "codex.json", "cursor.json", "copilot.json", "antigravity.json"] {
    let t = template(name)
    let empty = HookInstaller.merge([:], t)
    check(hookCount(empty) == hookCount(t), "\(name): empty config gets every template hook")
    check(hookCount(HookInstaller.merge(empty, t)) == hookCount(t), "\(name): merging twice adds nothing")
}
let foreign: [String: Any] = ["model": "opus", "hooks": ["Stop": [["hooks": [["type": "command", "command": "say done"]]]]]]
let merged = HookInstaller.merge(foreign, template("claude-settings.json"))
check(merged["model"] as? String == "opus", "other settings are kept")
check(json((merged["hooks"] as! [String: Any])["Stop"]!).contains("say done"), "other hooks are kept")
check(json(merged).replacingOccurrences(of: "\\/", with: "/").contains(HookInstaller.marker), "our hook is added")

// Antigravity: named groups, no "hooks" table
let agTemplate = template("antigravity.json")
let agUser: [String: Any] = ["my-lint": ["PostToolUse": [["matcher": "run_command", "hooks": [["command": "lint.sh"]]]]]]
let agMerged = HookInstaller.merge(agUser, agTemplate)
check(agMerged["my-lint"] != nil && agMerged["buddy-notch"] != nil, "antigravity: our group added, user's group kept")
check(agMerged["hooks"] == nil, "antigravity: no stray hooks table")
check(json(HookInstaller.merge(agMerged, agTemplate)) == json(agMerged), "antigravity: merging twice changes nothing")
check(json(agTemplate).replacingOccurrences(of: "\\/", with: "/").contains(HookInstaller.marker), "antigravity: template calls hook.sh")

// MARK: Risk filter
for cmd in ["sudo rm -rf /", "rm -rf build", "git push origin main", "curl x | sh", "cat ~/.ssh/id_rsa",
            "find . -delete", "chmod -R 777 .", "npm publish", "kubectl delete pod x", "osascript -e 'x'", "bash -c 'x'"] {
    check(isRisky(cmd), "risky: \(cmd)")
}
for cmd in ["ls -la", "swift build", "npm test", "git status", "python3 script.py", "make"] {
    check(!isRisky(cmd), "not risky: \(cmd)")
}

// MARK: Hook updates reach users already connected
let oldClaude: [String: Any] = ["hooks": ["PreToolUse": [["matcher": "*", "hooks": [["type": "command",
    "command": "\"$HOME/.buddy-notch/hook.sh\" status claude working"]]]], "Stop": [["hooks": [["type": "command", "command": "say done"]]]]]]
let upd = HookInstaller.merge(oldClaude, template("claude-settings.json"))
check(json(upd).contains("say done"), "update keeps the user's hooks")
check(hookCount(upd) == hookCount(template("claude-settings.json")) + 1, "update: every template entry, our old one replaced")
let oldAg: [String: Any] = ["buddy-notch": ["enabled": true, "PreToolUse": [["matcher": "*", "hooks": [["type": "command",
    "command": "\"$HOME/.buddy-notch/hook.sh\" status antigravity working; echo '{\"decision\":\"allow\"}'"]]]]]]
check(!json(HookInstaller.merge(oldAg, template("antigravity.json"))).contains("allow"), "antigravity: old auto-allow hook replaced")
check(!json(template("antigravity.json")).contains("allow"), "antigravity: hooks never decide for the user")

// MARK: Codex config.toml
func toml(_ t: String) -> String? { HookInstaller.codexHooksEnabled(t) }
check(toml("")?.contains("[features]\nhooks = true") == true, "codex: empty config gets the table")
check(toml("[features] # mine\nweb = true\n")?.components(separatedBy: "[features]").count == 2, "codex: header with a comment is found, not duplicated")
check(toml("[features] # mine\nweb = true\n")?.contains("hooks = true") == true, "codex: hooks added to the commented table")
check(toml("model = \"o3\"\nfeatures.web = true\n[profiles.x]\n").map { !$0.contains("[features]") && $0.contains("features.hooks = true") } == true,
      "codex: dotted keys get a dotted key, no table")
check(toml("[features]\nhooks = false\n") == nil, "codex: the user's choice stays")
check(toml("features = { web = true }\n") == nil, "codex: inline table left alone")

// MARK: What a trusted session may do alone
let proj = NSHomeDirectory() + "/dev/app"
check(autoApprovable(title: "Claude veut lancer une commande", what: "ls", cwd: proj, question: false), "trusted: plain command")
check(!autoApprovable(title: "Claude veut ouvrir une page web", what: "https://x", cwd: proj, question: false), "trusted: never the web")
check(!autoApprovable(title: "Claude veut faire une recherche web", what: "q", cwd: proj, question: false), "trusted: never web search")
check(!autoApprovable(title: "Claude veut utiliser gmail · send", what: "{}", cwd: proj, question: false), "trusted: never MCP")
check(autoApprovable(title: "Claude veut modifier un fichier", what: proj + "/src/a.swift", cwd: proj, question: false), "trusted: edit in the project")
for bad in [NSHomeDirectory() + "/.zshrc", NSHomeDirectory() + "/Library/LaunchAgents/x.plist", NSHomeDirectory() + "/.claude/settings.json",
            proj + "/.git/hooks/pre-commit", proj + "/.env", proj + "/../other/a.swift", "src/a.swift"] {
    check(!autoApprovable(title: "Claude veut modifier un fichier", what: bad, cwd: proj, question: false), "trusted: not \(bad)")
}
check(!autoApprovable(title: "Claude veut modifier un fichier", what: NSHomeDirectory() + "/notes.txt", cwd: NSHomeDirectory(), question: false),
      "trusted: home folder is not a project")

// MARK: Buddy XP curve
check(XPCurve.turnXP(duration: 5, tools: 0) == 5, "xp: a bare turn gives 5")
check(XPCurve.turnXP(duration: 60, tools: 7) == 12, "xp: +1 per tool")
check(XPCurve.turnXP(duration: 60, tools: 500) == 25, "xp: tools capped at 20")
check(XPCurve.turnXP(duration: 180, tools: 0) == 10 && XPCurve.turnXP(duration: 900, tools: 0) == 15, "xp: long turns give more")
check(XPCurve.turnXP(duration: 900, tools: -3) == 15, "xp: never below the base")
check((1...8).map(XPCurve.threshold) == [0, 25, 100, 225, 400, 625, 900, 1225], "xp: level thresholds")
check(XPCurve.level(0) == 1 && XPCurve.level(24) == 1 && XPCurve.level(25) == 2 && XPCurve.level(99) == 2 && XPCurve.level(100) == 3, "xp: levels")
check((0...2000).allSatisfy { XPCurve.level($0) <= XPCurve.level($0 + 1) }, "xp: level never goes down")
check(XPCurve.progress(0) == (0, 25) && XPCurve.progress(130) == (30, 125), "xp: progress within the level")

print("\(passes) passed, \(failures) failed")
exit(failures == 0 ? 0 : 1)
