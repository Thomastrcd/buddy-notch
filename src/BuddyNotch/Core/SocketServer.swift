import AppKit
import SwiftUI
import CoreAudio
import AudioToolbox
import IOKit.ps
import IOKit.pwr_mgt
import CoreMediaIO
import UniformTypeIdentifiers
import ApplicationServices
import Security
import EventKit
import Foundation
import SQLite3
import QuickLookThumbnailing

final class SocketServer {
    var onAsk:   ((PermissionRequest, @escaping RespondFn) -> Void)?
    var onShow:  ((String) -> Void)?
    var onClose: (() -> Void)?
    var onSnapshot: (() -> Void)?
    var onCloseShots: (() -> Void)?
    var onTogetherDemo: (() -> Void)?
    var onDocShots: (() -> Void)?
    var onStatus: ((_ agent: String, _ state: String, _ session: String, _ cwd: String, _ message: String, _ event: String) -> Void)?
    var onSubagent: ((SubAgentEvent) -> Void)?

    private var serverFD: Int32 = -1
    private var source: DispatchSourceRead?

    func start() {
        unlink(kSocket)
        serverFD = socket(AF_UNIX, SOCK_STREAM, 0)
        guard serverFD >= 0 else { return }

        var addr = sockaddr_un()
        addr.sun_family = sa_family_t(AF_UNIX)
        _ = withUnsafeMutablePointer(to: &addr.sun_path.0) { ptr in
            kSocket.withCString { strncpy(ptr, $0, 103) }
        }
        let size = socklen_t(MemoryLayout<sockaddr_un>.size)
        let bound = withUnsafePointer(to: &addr) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { bind(serverFD, $0, size) }
        }
        guard bound == 0, listen(serverFD, 8) == 0 else { return }
        chmod(kSocket, 0o600)

        source = DispatchSource.makeReadSource(fileDescriptor: serverFD, queue: .global())
        source?.setEventHandler { [weak self] in
            let fd = accept(self?.serverFD ?? -1, nil, nil)
            guard fd >= 0 else { return }
            var on: Int32 = 1                       // a reply to a hook that has gone: EPIPE, no signal
            setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &on, socklen_t(MemoryLayout<Int32>.size))
            // Only processes of this user may talk to the notch (answers permissions!).
            var uid: uid_t = 0, gid: gid_t = 0
            guard getpeereid(fd, &uid, &gid) == 0, uid == getuid() else { close(fd); return }
            DispatchQueue.global().async { self?.handle(fd) }
        }
        source?.resume()
    }

    private func handle(_ fd: Int32) {
        var data = Data()
        var buf = [UInt8](repeating: 0, count: 65_536)
        while true {
            let n = read(fd, &buf, buf.count)
            if n <= 0 { break }
            data.append(contentsOf: buf[..<n])
        }
        guard !data.isEmpty,
              let payload = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
        else { close(fd); return }

        let mode = payload["mode"] as? String ?? "show"
        switch mode {
        case "ask":
            let cwd = payload["cwd"] as? String ?? ""
            let req: PermissionRequest
            if (payload["agent"] as? String) == "claude-question" {
                guard let r = Self.claudeQuestion(payload, cwd: cwd) else { close(fd); return }
                req = r
            } else if (payload["agent"] as? String) == "claude" {
                guard let r = Self.claudeRequest(payload, cwd: cwd) else { close(fd); return }
                req = r
            } else {
                let cmds = findCommands(payload)
                guard cmds.count == 1, let cmd = cmds.first,
                      !cmd.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                      cmd.count <= 1_500,
                      !containsBypass(payload), !isRisky(cmd),
                      cmd.range(of: simpleReadPattern, options: .regularExpression) == nil
                else { close(fd); return }
                req = PermissionRequest(cmd: revealHidden(cmd), cwd: cwd, agent: "copilot",
                                        title: "Copilot veut lancer une commande",
                                        session: IslandModel.copilotTrustKey(cwd))   // no session id: trust is per folder
            }

            DispatchQueue.main.async { [weak self] in
                self?.onAsk?(req) { response in
                    // Empty response = write nothing: Copilot asks in the terminal.
                    if !response.isEmpty, let d = try? JSONSerialization.data(withJSONObject: response) {
                        _ = d.withUnsafeBytes { write(fd, $0.baseAddress!, d.count) }
                    }
                    close(fd)
                }
            }

        case "close":
            DispatchQueue.main.async { [weak self] in self?.onClose?() }
            close(fd)

        case "snapshot":   // debug: render the home of each page to ~/.buddy-notch/run/notch-snap-N.png
            DispatchQueue.main.async { [weak self] in self?.onSnapshot?() }
            close(fd)

        case "closeshots":   // debug: open the island, close it, capture the closing (notch-close-N.png)
            DispatchQueue.main.async { [weak self] in self?.onCloseShots?() }
            close(fd)

        case "closedshots":   // debug: 10 captures of the island as it is (closed), notch-closed-N.png
            DispatchQueue.main.async {
                for n in 0..<10 {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.7 * Double(n)) {
                        guard let v = NSApp.windows.first(where: { $0 is NSPanel && $0.isVisible })?.contentView,
                              let rep = v.bitmapImageRepForCachingDisplay(in: v.bounds) else { return }
                        v.cacheDisplay(in: v.bounds, to: rep)
                        if let png = rep.representation(using: .png, properties: [:]) { writeDebugPNG(png, "notch-closed-\(n).png") }
                    }
                }
            }
            close(fd)

        case "togetherdemo":   // debug: demo buddies join for a minute and play every interaction in turn
            DispatchQueue.main.async { [weak self] in self?.onTogetherDemo?() }
            close(fd)

        case "buddydemo":  // debug: every buddy plays each behaviour in turn, named under it
            DispatchQueue.main.async {
                LumiHost.demoStart = Date(); LumiHost.demoUntil = Date().addingTimeInterval(180)
                NotificationCenter.default.post(name: LumiHost.demoNote, object: nil)
            }
            close(fd)

        case "docshots":   // docs: demo-data screenshots to ~/.buddy-notch/run/docshots
            DispatchQueue.main.async { [weak self] in self?.onDocShots?() }
            close(fd)

        case "status":
            let agent = (payload["agent"] as? String ?? "agent").lowercased()
            let state = payload["state"] as? String ?? "working"
            let session = payload["session_id"] as? String ?? payload["sessionId"] as? String ?? agent
            let cwd = payload["cwd"] as? String ?? ""
            let message = payload["message"] as? String ?? ""
            let event = payload["event"] as? String ?? payload["hook_event_name"] as? String ?? ""
            // Sub-agents (Claude's Agent / Task tool): one starts at its PreToolUse, a foreground one ends at its
            // PostToolUse, a background one at SubagentStop.
            let hook = payload["hook_event_name"] as? String ?? ""
            let tool = payload["tool_name"] as? String ?? ""
            if tool == "Agent" || tool == "Task" || hook == "SubagentStop" {
                let input = payload["tool_input"] as? [String: Any] ?? [:]
                let sub = SubAgentEvent(
                    session: session, agent: agent,
                    id: payload["tool_use_id"] as? String ?? payload["agent_id"] as? String ?? "",
                    title: input["description"] as? String ?? "", kind: input["subagent_type"] as? String ?? "",
                    background: input["run_in_background"] as? Bool ?? false,
                    phase: hook == "SubagentStop" ? .stop : hook == "PostToolUse" ? .toolDone : .start)
                DispatchQueue.main.async { [weak self] in self?.onSubagent?(sub) }
            }
            if hook == "SubagentStop" { close(fd); return }       // not the parent's own state
            DispatchQueue.main.async { [weak self] in self?.onStatus?(agent, state, session, cwd, message, event) }
            close(fd)

        default: // show
            let msg = payload["message"] as? String ?? "Copilot t'attend."
            DispatchQueue.main.async { [weak self] in self?.onShow?(msg) }
            close(fd)
        }
    }

    func stop() { source?.cancel(); close(serverFD); unlink(kSocket) }

    /// Claude Code PermissionRequest payload → what the island shows. nil = let Claude ask in its own UI.
    /// AskUserQuestion payload (PreToolUse) → question card. nil = Claude asks in its own UI.
    static func claudeQuestion(_ p: [String: Any], cwd: String) -> PermissionRequest? {
        guard (p["tool_name"] as? String) == "AskUserQuestion",
              let input = p["tool_input"] as? [String: Any],
              let qs = input["questions"] as? [[String: Any]], (1...4).contains(qs.count) else { return nil }
        var out: [AskQuestion] = []
        for q in qs {
            guard let text = q["question"] as? String,
                  let opts = q["options"] as? [[String: Any]], !opts.isEmpty else { return nil }
            let labels = opts.compactMap { $0["label"] as? String }
            guard labels.count == opts.count else { return nil }
            out.append(AskQuestion(question: revealHidden(text), header: q["header"] as? String ?? "",
                                   options: labels, details: opts.map { $0["description"] as? String ?? "" },
                                   multi: q["multiSelect"] as? Bool ?? false))
        }
        var r = PermissionRequest(cmd: out.map(\.question).joined(separator: "\n"), cwd: cwd, agent: "claude",
                                  title: out.count == 1 ? "Claude te pose une question" : "Claude te pose \(out.count) questions",
                                  session: p["session_id"] as? String ?? "claude")
        r.questions = out
        return r
    }

    static func claudeRequest(_ p: [String: Any], cwd: String) -> PermissionRequest? {
        let tool = p["tool_name"] as? String ?? ""
        let input = p["tool_input"] as? [String: Any] ?? [:]
        let session = p["session_id"] as? String ?? "claude"
        // Interactive tools need Claude's own UI (an allow without updatedInput is ignored).
        let interactive: Set<String> = ["AskUserQuestion", "ExitPlanMode", "EnterPlanMode"]
        guard !tool.isEmpty, !interactive.contains(tool),
              input["dangerouslyDisableSandbox"] as? Bool != true, !containsBypass(input) else { return nil }

        let text: String
        let title: String
        switch tool {
        case "Bash":
            guard let c = input["command"] as? String else { return nil }
            text = c; title = "Claude veut lancer une commande"
        case "Edit", "MultiEdit", "Write", "NotebookEdit":
            text = input["file_path"] as? String ?? input["notebook_path"] as? String ?? tool
            title = "Claude veut modifier un fichier"
        case "WebFetch":
            text = input["url"] as? String ?? tool; title = "Claude veut ouvrir une page web"
        case "WebSearch":
            text = input["query"] as? String ?? tool; title = "Claude veut faire une recherche web"
        default:
            // MCP and other tools: name + compact JSON of the arguments.
            let args = (try? JSONSerialization.data(withJSONObject: input, options: [.sortedKeys]))
                .flatMap { String(data: $0, encoding: .utf8) } ?? ""
            if isRisky(args) { return nil }          // check everything, not only the shown part
            let name = tool.hasPrefix("mcp__") ? tool.split(separator: "_").filter { !$0.isEmpty }.dropFirst().joined(separator: " · ") : tool
            text = args.count > 400 ? String(args.prefix(400)) + "…" : args
            title = "Claude veut utiliser \(name)"
        }
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty, t.count <= 1_500, !isRisky(t) else { return nil }
        return PermissionRequest(cmd: revealHidden(t), cwd: cwd, agent: "claude", title: title, session: session)
    }
}
