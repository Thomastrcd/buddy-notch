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

print("\(passes) passed, \(failures) failed")
exit(failures == 0 ? 0 : 1)
