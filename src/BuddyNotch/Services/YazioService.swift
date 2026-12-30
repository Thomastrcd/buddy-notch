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

/// YAZIO through its unofficial app API (same as the yazio npm package). The password is only used
/// to get a token and is never stored; the refresh token lives in the Keychain.
final class YazioService: NotchService {
    private let model: IslandModel
    private static let api = "https://yzapi.yazio.com/v15"
    // YAZIO's own app client (the same one as the community `yazio` npm package). Not committed:
    // stored in ~/.buddy-notch/secrets.json as "yazio.clientId" / "yazio.clientSecret".
    private static var clientID: String { Keychain.get("yazio.clientId") ?? "" }
    private static var clientSecret: String { Keychain.get("yazio.clientSecret") ?? "" }
    private var access: String?
    private var expires = Date.distantPast
    /// A refresh in flight: the fetches that wait for it (a refresh token works once, so never two at a time).
    private var waiting: [(String?) -> Void]?
    private var last = Date.distantPast
    init(model: IslandModel) { self.model = model }

    func start() {
        model.yazioLogin = { [weak self] in self?.login() }
        model.yazioLogout = { [weak self] in self?.logout() }
        model.yazioImport = { [weak self] in self?.importDesktop() }
        model.yazioRefresh = { [weak self] in
            guard let self, Date().timeIntervalSince(self.last) > 60 else { return }
            self.fetch()
        }
        if Keychain.get("yazio.refresh") != nil { model.yazioState = .loading; fetch() }
        else if !IslandModel.defaults.bool(forKey: "yazioLoggedOut") && Self.desktopCredentials() != nil { importDesktop() }
        Repeating.every(600) { [weak self] in self?.fetch() }
    }

    /// Credentials of the `yazio-local` MCP server in Claude Desktop's config (read, never displayed).
    static func desktopCredentials() -> (String, String)? {
        let path = NSHomeDirectory() + "/Library/Application Support/Claude/claude_desktop_config.json"
        guard let data = FileManager.default.contents(atPath: path),
              let j = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let servers = j["mcpServers"] as? [String: Any] else { return nil }
        for (_, v) in servers {
            guard let env = (v as? [String: Any])?["env"] as? [String: Any],
                  let u = env["YAZIO_USERNAME"] as? String, let p = env["YAZIO_PASSWORD"] as? String,
                  !u.isEmpty, !p.isEmpty else { continue }
            return (u, p)
        }
        return nil
    }

    private func importDesktop() {
        guard let (u, p) = Self.desktopCredentials() else { model.yazioState = .error("Identifiants introuvables dans Claude Desktop"); return }
        model.yazioEmail = u
        model.yazioState = .loading
        token(["username": u, "password": p, "grant_type": "password"]) { [weak self] ok in
            if ok { self?.fetch() } else { self?.model.yazioState = .error("YAZIO refuse aussi les identifiants de Claude Desktop") }
        }
    }

    private func login() {
        let email = model.yazioEmail.trimmingCharacters(in: .whitespaces), pw = model.yazioPassword
        guard !email.isEmpty, !pw.isEmpty else { return }
        model.yazioState = .loading
        token(["username": email, "password": pw, "grant_type": "password"]) { [weak self] ok in
            self?.model.yazioPassword = ""
            if ok { self?.fetch() } else { self?.model.yazioState = .error("Identifiants refusés par YAZIO") }
        }
    }

    private func logout() {
        Keychain.set("yazio.refresh", nil); access = nil; expires = .distantPast
        IslandModel.defaults.set(true, forKey: "yazioLoggedOut")
        model.yazioState = .disconnected; model.yazio = YazioDay()
    }

    private func token(_ body: [String: String], done: @escaping (Bool) -> Void) { token(body) { ok, _ in done(ok) } }
    /// `done(ok, HTTP status)`; status 0: no answer (offline, timeout).
    private func token(_ body: [String: String], done: @escaping (Bool, Int) -> Void) {
        var req = URLRequest(url: URL(string: Self.api + "/oauth/token")!)
        req.httpMethod = "POST"
        req.setValue("text/plain;charset=UTF-8", forHTTPHeaderField: "Content-Type")   // as the yazio npm client sends it
        var b = body; b["client_id"] = Self.clientID; b["client_secret"] = Self.clientSecret
        req.httpBody = try? JSONSerialization.data(withJSONObject: b)
        URLSession.shared.dataTask(with: req) { [weak self] data, resp, _ in
            let j = data.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }
            let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
            let ok = code == 200 && j?["access_token"] is String
            if !ok {   // log YAZIO's error, never the credentials
                let msg = data.flatMap { String(data: $0, encoding: .utf8) }?.prefix(200) ?? ""
                notchLog("yazio token \(body["grant_type"] ?? "") failed: HTTP \(code) \(msg)")
            }
            DispatchQueue.main.async {
                guard let self else { return }
                if ok, let j {
                    self.access = j["access_token"] as? String
                    self.expires = Date().addingTimeInterval(((j["expires_in"] as? Double) ?? 3600) - 120)
                    if let r = j["refresh_token"] as? String { Keychain.set("yazio.refresh", r); IslandModel.defaults.set(false, forKey: "yazioLoggedOut") }
                }
                done(ok, code)
            }
        }.resume()
    }

    private func withToken(_ go: @escaping (String) -> Void) {
        if let a = access, expires > Date() { go(a); return }
        guard let r = Keychain.get("yazio.refresh") else { model.yazioState = .disconnected; return }
        if waiting != nil { waiting?.append { if let a = $0 { go(a) } }; return }
        waiting = [{ if let a = $0 { go(a) } }]
        token(["refresh_token": r, "grant_type": "refresh_token"]) { [weak self] (ok: Bool, code: Int) in
            guard let self else { return }
            let waiters = self.waiting ?? []
            self.waiting = nil
            if ok, let a = self.access { waiters.forEach { $0(a) }; return }
            waiters.forEach { $0(nil) }
            if code == 400 || code == 401 {
                // YAZIO refused the token (revoked, expired): log in again.
                Keychain.set("yazio.refresh", nil)
                self.model.yazioState = .error("Session expirée, reconnecte-toi")
            } else {
                // No network, timeout, server error: keep the token, the next refresh tries again.
                self.model.yazioState = .error("YAZIO injoignable, nouvel essai bientôt")
            }
        }
    }

    private func fetch() {
        last = Date()
        withToken { [weak self] tok in
            let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd"; f.locale = Locale(identifier: "en_US_POSIX")
            var req = URLRequest(url: URL(string: Self.api + "/user/widgets/daily-summary?date=\(f.string(from: Date()))")!)
            req.setValue("Bearer \(tok)", forHTTPHeaderField: "Authorization")
            URLSession.shared.dataTask(with: req) { data, resp, _ in
                guard (resp as? HTTPURLResponse)?.statusCode == 200, let data,
                      let j = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                    DispatchQueue.main.async { self?.model.yazioState = .error("YAZIO ne répond pas") }
                    return
                }
                let day = Self.parse(j)
                DispatchQueue.main.async { self?.model.yazio = day; self?.model.yazioState = .ok }
            }.resume()
        }
    }

    static func parse(_ j: [String: Any]) -> YazioDay {
        func num(_ o: Any?) -> Double { (o as? NSNumber)?.doubleValue ?? 0 }
        let goals = j["goals"] as? [String: Any] ?? [:]
        let meals = j["meals"] as? [String: Any] ?? [:]
        var d = YazioDay()
        let names = [("breakfast", "Petit-déj."), ("lunch", "Déjeuner"), ("dinner", "Dîner"), ("snack", "En-cas")]
        for (key, title) in names {
            guard let mm = meals[key] as? [String: Any] else { continue }
            let n = mm["nutrients"] as? [String: Any] ?? [:]
            let kcal = num(n["energy.energy"])
            d.kcal += kcal
            d.protein += num(n["nutrient.protein"]); d.carb += num(n["nutrient.carb"]); d.fat += num(n["nutrient.fat"])
            d.meals.append(YazioMeal(id: key, title: title, kcal: kcal, goal: num(mm["energy_goal"])))
        }
        d.kcalGoal = num(goals["energy.energy"])
        d.proteinGoal = num(goals["nutrient.protein"]); d.carbGoal = num(goals["nutrient.carb"]); d.fatGoal = num(goals["nutrient.fat"])
        d.water = num(j["water_intake"]); d.waterGoal = num(goals["water"])
        d.steps = num(j["steps"]); d.stepsGoal = num(goals["activity.step"])
        d.activity = num(j["activity_energy"])
        let u = j["user"] as? [String: Any] ?? [:]
        d.weight = num(u["current_weight"]); d.startWeight = num(u["start_weight"]); d.weightGoal = num(goals["bodyvalue.weight"])
        return d
    }
}
