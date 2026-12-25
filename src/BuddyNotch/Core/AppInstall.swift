import AppKit
import Foundation
import ServiceManagement

/// Where the app runs from: the shareable `Buddy Notch.app`, or the dev build in ~/.buddy-notch
/// (started by its LaunchAgent). Resources come from the bundle when there is one.
enum AppInstall {
    static let home = NSHomeDirectory() + "/.buddy-notch"
    static var isBundle: Bool { Bundle.main.bundleURL.pathExtension == "app" }
    /// The thing to show in Finder when a macOS privacy list asks for "+": the app or the binary.
    static var appURL: URL { isBundle ? Bundle.main.bundleURL : URL(fileURLWithPath: home + "/buddy-notch") }

    static func resource(_ name: String) -> String {
        if isBundle, let r = Bundle.main.resourceURL?.appendingPathComponent(name).path,
           FileManager.default.fileExists(atPath: r) { return r }
        return home + "/" + name
    }

    /// Agent hooks call "$HOME/.buddy-notch/hook.sh": keep that stable path filled from the bundle.
    static func syncScripts() {
        guard isBundle, let res = Bundle.main.resourceURL else { return }
        let fm = FileManager.default
        try? fm.createDirectory(atPath: home + "/icons", withIntermediateDirectories: true)
        chmod(home, 0o700)
        for (src, dst, exec) in [("hook.sh", "hook.sh", true), ("buddy-send.py", "buddy-send.py", true),
                                 ("icons/copilot.svg", "icons/copilot.svg", false)] {
            let s = res.appendingPathComponent(src).path, d = home + "/" + dst
            guard let data = fm.contents(atPath: s), fm.contents(atPath: d) != data else { continue }
            let tmp = d + ".new"
            fm.createFile(atPath: tmp, contents: data, attributes: [.posixPermissions: exec ? 0o755 : 0o644])
            _ = try? fm.replaceItemAt(URL(fileURLWithPath: d), withItemAt: URL(fileURLWithPath: tmp))
            if !fm.fileExists(atPath: d) { try? fm.moveItem(atPath: tmp, toPath: d) }
        }
        notchLog("install: scripts synced from the app")
    }

    // MARK: Login item (bundle only; the dev build has its LaunchAgent)

    static var loginItemOn: Bool { !isBundle || SMAppService.mainApp.status == .enabled }
    static func setLoginItem(_ on: Bool) {
        guard isBundle else { return }
        do { if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() } }
        catch { notchLog("login item: \(error.localizedDescription)") }
    }
    /// First launch of the app: start at login by default (the user can turn it off in setup).
    static func firstLaunch() {
        guard isBundle else { return }
        let key = "loginItemAsked"
        if !IslandModel.defaults.bool(forKey: key) {
            IslandModel.defaults.set(true, forKey: key)
            setLoginItem(true)
        }
    }
}
