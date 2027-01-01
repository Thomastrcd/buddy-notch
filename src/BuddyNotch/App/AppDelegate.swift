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

final class AppDelegate: NSObject, NSApplicationDelegate {
    var model: IslandModel!
    var controller: NotchController!
    var server: SocketServer!
    var services: [NotchService] = []
    var settingsWindow: SettingsWindow?

    func applicationDidFinishLaunching(_: Notification) {
        // Single-instance lock
        let lk = open(kRunDir + "/buddy-notch.lock", O_CREAT | O_RDWR | O_NOFOLLOW, mode_t(0o600))
        guard lk >= 0, flock(lk, LOCK_EX | LOCK_NB) == 0 else { exit(0) }
        // Writing to an agent's hook that has already gone (it gave up, the user answered in the terminal) must
        // fail with EPIPE, not kill the app.
        signal(SIGPIPE, SIG_IGN)
        AppInstall.syncScripts()
        AppInstall.firstLaunch()
        // Agents connected earlier get the current hooks (security fixes, new events).
        let updated = HookInstaller.updateConnected()
        if !updated.isEmpty { notchLog("hooks: updated \(updated.joined(separator: ", "))") }

        let mt = NotchController.metrics(notchedScreen())
        model = IslandModel(notchW: mt.w, notchH: mt.h)
        model.hasNotch = mt.notch
        controller = NotchController(model: model)
        controller.setup()

        services = ServiceRegistry.startAll(model)

        let settings = SettingsWindow(model: model)
        settingsWindow = settings
        model.openSettings = { [weak settings] in settings?.show() }
        model.share = { [weak self] urls in self?.controller.share(urls) }

        server = SocketServer()
        server.onAsk = { [weak self] req, respond in
            guard let self else { return }
            // Turned off in settings: the agent asks in its own UI.
            if !self.model.on(req.questions == nil ? .permissions : .questions) { respond([:]); return }
            // Trusted: only what autoApprovable allows (no web, no MCP, file edits inside the project only).
            if self.model.on(.autoApprove) && self.model.trusted.contains(req.session)
                && autoApprovable(title: req.title, what: req.cmd, cwd: req.cwd, question: req.questions != nil) {
                // Trusted session: risky commands never get here (filtered before), so allow now.
                notchLog("auto-approve \(req.agent) session=\(req.session) \(req.cmd.prefix(80))")
                respond(["behavior": "allow"])
                self.model.showLevel(LevelHUD(kind: .auto, value: 1, muted: false,
                                              label: String(req.cmd.prefix(16))), duration: 1.5)
                return
            }
            notchLog("ask \(req.agent) session=\(req.session) \(req.title)")
            self.controller.showPermission(req, respond: respond)
        }
        server.onShow = { [weak self] msg in
            notchLog("show copilot msg=\(msg.prefix(80))")
            self?.model.agentEvent(agent: "copilot", state: "attention", session: "copilot", cwd: "", message: msg)
        }
        server.onDocShots = { [weak self] in
            guard let m = self?.model else { return }
            MainActor.assumeIsolated { DocShots.render(notchW: m.notchW, notchH: m.notchH) }
        }
        server.onCloseShots = { [weak self] in self?.controller.debugCloseCapture() }
        server.onTogetherDemo = { [weak self] in self?.controller.togetherDemo() }
        server.onSnapshot = { [weak self] in
            if let m = self?.model { MainActor.assumeIsolated { notchSnapshot(m) } }
            self?.controller.debugCapture()
        }
        server.onStatus = { [weak self] agent, state, session, cwd, message, event in
            guard let m = self?.model else { return }
            notchLog("status \(agent) \(state) session=\(session) cwd=\(cwd) msg=\(message.prefix(80))")
            // No session id (e.g. a hook fired outside a real session): it would never get its "done"
            // and keep a ghost "working" buddy and timer forever. Copilot is the only one without ids.
            if agent != "copilot" && session == agent && state != "end" && state != "done" { return }
            // Copilot moved on: a pending notch question was answered elsewhere.
            if agent == "copilot" && state != "attention" { m.cancelPending { $0.agent == "copilot" } }
            // Claude stopped / was interrupted: its pending question is gone.
            if agent == "claude" && (state == "done" || state == "end") { m.cancelPending { $0.session == session } }
            if state == "end" { m.trusted.remove(session) }
            if state == "done" || state == "end" { m.subagentsParent(session, state: state) }
            // Copilot has no session ids: its trust ends with its task, so it never carries over to another one.
            if agent == "copilot" && (state == "done" || state == "end") { m.trusted = m.trusted.filter { !$0.hasPrefix("copilot:") } }
            // One Copilot line: `show` (notification) carries no session id.
            m.agentEvent(agent: agent, state: state, session: agent == "copilot" ? "copilot" : session,
                         cwd: cwd, message: message, event: event)
        }
        server.onSubagent = { [weak self] e in self?.model.subagentEvent(e) }
        // close hook (postToolUse / agentStop): the request was settled elsewhere.
        server.onClose = { [weak self] in self?.model.cancelPending() }
        server.start()
    }
}
