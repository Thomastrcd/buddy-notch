import AppKit
import SwiftUI

/// Screenshots for the README and docs, rendered from fictional demo data (never the user's own).
/// Trigger: `echo '{}' | python3 ~/.buddy-notch/buddy-send.py docshots` → ~/.buddy-notch/run/docshots/*.png
@MainActor enum DocShots {
    static func render(notchW: CGFloat, notchH: CGFloat) {
        let real = IslandModel.defaults
        IslandModel.defaults = UserDefaults(suiteName: "local.buddy-notch.docs") ?? .standard
        IslandModel.defaults.removePersistentDomain(forName: "local.buddy-notch.docs")
        let saved = Stores.save()
        let dir = kRunDir + "/docshots"
        try? FileManager.default.removeItem(atPath: dir)
        try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
        Stores.fillDemo()
        let m = demoModel(notchW: notchW, notchH: notchH)
        // The permission buttons unlock after a short delay (anti mis-click): ask first, shoot later.
        m.begin(PermissionRequest(cmd: "npm run build", cwd: "/Users/demo/projects/website", agent: "claude",
                                  title: "Claude veut lancer une commande", session: "demo-1")) { _ in }
        m.sessions = demoSessions()            // the home shots show agents at work, not waiting
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
            shoot(m, dir)
            Stores.restore(saved)
            IslandModel.defaults.removePersistentDomain(forName: "local.buddy-notch.docs")
            IslandModel.defaults = real
            notchLog("docshots written to \(dir)")
        }
    }

    private static func shoot(_ m: IslandModel, _ dir: String) {
        let request = m.request

        _ = request
        // Home pages on a few themes
        let pages: [(String, ThemeID, [String])] = [
            ("home-aurora", .aurora, ["agents", "music", "weather", "agenda"]),
            ("home-ocean", .ocean, ["clock", "system.wide", "devices"]),
            ("home-ember", .ember, ["yazio.wide", "hevy", "pomodoro.ring"]),
            ("home-opal", .opal, ["github", "stocks.wide", "countdown.small"]),
        ]
        for (name, theme, widgets) in pages {
            m.pages = [HomePage(name: "Accueil", symbol: "house.fill", widgets: widgets)]
            m.pageIndex = 0; m.theme = theme; m.tab = .home; m.detail = nil
            let w = widgets.compactMap { HomeWidget(id: $0)?.width }.reduce(0, +) + CGFloat(widgets.count - 1) * 10 + 28 + 16
            save(island(m, width: max(560, w)) { ExpandedView(m: m) }, dir, name)
        }
        // Detail pages
        m.theme = .graphite
        m.music.volume = 60
        for (name, card) in [("detail-weather", HomeCard.weather), ("detail-system", .system), ("detail-agenda", .agenda), ("detail-music", .music)] {
            m.detail = card
            save(island(m, height: 320) { ExpandedView(m: m) }, dir, name)
        }
        m.detail = nil
        // Every widget in every look
        // Mirror (camera) and Note (text editor) can't be drawn offscreen.
        for spec in WidgetRegistry.all where spec.card != .mirror && spec.card != .note {
            let row = HStack(alignment: .top, spacing: 10) { ForEach(spec.looks, id: \.style) { spec.view(m, $0.style) } }
                .padding(14).background(Color(white: 0.07))
            save(row, dir, "widget-" + spec.card.rawValue, theme: .graphite)
        }
        // Compact island states
        m.theme = .night
        m.hovering = false
        m.lightStyle = .off
        save(compact(m), dir, "state-permission")

        // Agent launch animation: a fresh model (no pending permission), frames at a few moments.
        let a = demoModel(notchW: m.notchW, notchH: m.notchH)
        a.lightStyle = .off
        for (name, t) in [("state-arrival", 1.3), ("arrival-1", 0.4), ("arrival-2", 0.85), ("arrival-3", 1.9), ("arrival-4", 2.55), ("arrival-5", 2.79)] {
            a.showArrival(Arrival(agent: "claude", name: "Claude", project: "website", at: Date().addingTimeInterval(-t)))
            save(compact(a), name.hasPrefix("state") ? dir : kRunDir, name)
        }
    }

    // MARK: Views

    private static func island<V: View>(_ m: IslandModel, width: CGFloat = 640, height: CGFloat = 0, @ViewBuilder _ content: () -> V) -> some View {
        let w = width, h = height > 0 ? height : m.notchH + 168
        return ZStack(alignment: .top) {
            Color.black
            HomeBackdrop(m: m)
            content().padding(.top, m.notchH + 8).padding(.horizontal, 8)
        }
        .frame(width: w, height: h)
        .clipShape(UnevenRoundedRectangle(bottomLeadingRadius: 28, bottomTrailingRadius: 28, style: .continuous))
        .padding(.horizontal, 24).padding(.bottom, 24)
        .background(desk)
    }
    private static func compact(_ m: IslandModel) -> some View {
        let size = m.size(m.mode)
        return IslandRoot(m: m).frame(width: 760, height: size.height + 40, alignment: .top)
            // Only the island itself (its menu-bar shoulders render as placeholders offscreen).
            .mask(VStack { UnevenRoundedRectangle(bottomLeadingRadius: 28, bottomTrailingRadius: 28, style: .continuous)
                .frame(width: size.width, height: size.height); Spacer(minLength: 0) })
            .background(desk)
    }
    /// Neutral wallpaper behind the island.
    private static var desk: some View {
        LinearGradient(colors: [Color(red: 0.32, green: 0.36, blue: 0.62), Color(red: 0.75, green: 0.5, blue: 0.62)],
                       startPoint: .topLeading, endPoint: .bottomTrailing)
    }

    private static func save<V: View>(_ v: V, _ dir: String, _ name: String, theme: ThemeID? = nil) {
        let view = v.environment(\.colorScheme, .dark).environment(\.docRender, true)
            .environment(\.notchTheme, (theme ?? .graphite).tokens)
        let r = ImageRenderer(content: view)
        r.scale = 2
        guard let img = r.nsImage, let tiff = img.tiffRepresentation, let rep = NSBitmapImageRep(data: tiff),
              let png = rep.representation(using: .png, properties: [:]) else { notchLog("docshots: \(name) failed"); return }
        FileManager.default.createFile(atPath: "\(dir)/\(name).png", contents: png, attributes: [.posixPermissions: 0o644])
    }

    // MARK: Demo data

    static func demoModel(notchW: CGFloat, notchH: CGFloat) -> IslandModel {
        let m = IslandModel(notchW: notchW, notchH: notchH)
        let now = Date(), cal = Calendar.current
        func at(_ h: Int, _ min: Int = 0, day: Int = 0) -> Date {
            cal.date(bySettingHour: h, minute: min, second: 0, of: cal.date(byAdding: .day, value: day, to: now)!)!
        }
        m.sessions = demoSessions()
        var music = MusicInfo()
        music.title = "Midnight Drive"; music.artist = "Neon Coast"; music.album = "Night Roads"
        music.playing = true; music.app = "Spotify"; music.duration = 214; music.position = 83; music.at = now
        music.artwork = artwork()
        m.music = music
        var w = WeatherDetail()
        w.place = "Lisbonne"; w.desc = "Ensoleillé"; w.temp = "22°"; w.feels = "23°"; w.humidity = "48 %"; w.wind = "12 km/h"
        w.min = "16°"; w.max = "24°"
        w.hours = [("Maint.", "22°", "sun.max.fill"), ("15h", "23°", "sun.max.fill"), ("18h", "21°", "cloud.sun.fill"),
                   ("21h", "18°", "moon.stars.fill"), ("00h", "16°", "moon.fill")].map { WeatherHour(id: $0.0, label: $0.0, temp: $0.1, symbol: $0.2) }
        w.days = [("Sam.", "15°", "24°", "sun.max.fill"), ("Dim.", "16°", "25°", "cloud.sun.fill"), ("Lun.", "14°", "21°", "cloud.rain.fill")]
            .map { WeatherDay(id: $0.0, label: $0.0, min: $0.1, max: $0.2, symbol: $0.3) }
        m.weather = w; m.temperature = "22°"; m.weatherSymbol = "sun.max.fill"
        m.events = [
            CalEvent(id: "e1", title: "Stand-up", start: at(9, 30), end: at(9, 45), allDay: false, location: "Zoom", color: .blue),
            CalEvent(id: "e2", title: "Design review", start: at(14), end: at(15), allDay: false, location: "Salle 3", color: .purple),
            CalEvent(id: "e3", title: "Sport", start: at(18, 30), end: at(19, 30), allDay: false, location: "", color: .green),
            CalEvent(id: "e4", title: "Anniversaire de Léa", start: at(0, day: 1), end: at(23, day: 1), allDay: true, location: "", color: .orange),
        ]
        m.nextEvent = NextEvent(time: "14:00", title: "Design review")
        m.reminders = [ReminderItem(id: "r1", title: "Envoyer la facture", due: at(17)),
                       ReminderItem(id: "r2", title: "Acheter du café", due: nil),
                       ReminderItem(id: "r3", title: "Appeler le garage", due: at(11, day: 1))]
        m.note = "Idées : mode sombre auto, raccourci ⌥1, widget PR"
        var y = YazioDay()
        y.kcal = 1340; y.kcalGoal = 2200; y.protein = 92; y.proteinGoal = 140; y.carb = 150; y.carbGoal = 240
        y.fat = 44; y.fatGoal = 75; y.water = 1500; y.waterGoal = 2500; y.steps = 7420; y.stepsGoal = 10000; y.activity = 310
        m.yazio = y; m.yazioState = .ok
        let ex = [HevyExercise(id: 1, title: "Bench Press", sets: 4, best: "80 kg × 6"), HevyExercise(id: 2, title: "Pull Up", sets: 4, best: "× 10")]
        m.hevy = HevyData(recent: [
            HevyWorkout(id: "w1", title: "Push", start: now.addingTimeInterval(-86_400), duration: 3_900, volume: 9_800, sets: 18, routineID: "a", exercises: ex),
            HevyWorkout(id: "w2", title: "Legs", start: now.addingTimeInterval(-3 * 86_400), duration: 4_200, volume: 12_400, sets: 20, routineID: "b", exercises: ex),
        ], total: 128, routines: [(id: "a", title: "Push"), (id: "b", title: "Legs"), (id: "c", title: "Pull")])
        m.hevyState = .ok
        m.ghRepos = [
            GHRepo(id: "demo/website", url: "", stars: 128, prs: 3, issues: 5, ci: "SUCCESS", message: "Fix header", pushed: now),
            GHRepo(id: "demo/api", url: "", stars: 42, prs: 1, issues: 2, ci: "PENDING", message: "Add auth", pushed: now),
            GHRepo(id: "demo/mobile-app", url: "", stars: 17, prs: 0, issues: 1, ci: "FAILURE", message: "Bump deps", pushed: now),
        ]
        m.ghReviews = 2; m.ghMine = 4
        m.clips = [ClipItem(kind: .text("https://buddynotch.app"), key: "1"), ClipItem(kind: .text("npm run build"), key: "2")]
        return m
    }

    static func demoSessions() -> [AgentSession] {
        let now = Date()
        return [
            AgentSession(id: "demo-1", agent: "claude", project: "website", state: .working, message: "Refactoring the header",
                         since: now.addingTimeInterval(-252), updated: now, turnStart: now.addingTimeInterval(-252), cwd: "/Users/demo/website", tools: 14),
            AgentSession(id: "demo-2", agent: "codex", project: "api", state: .done, message: "Tests pass",
                         since: now.addingTimeInterval(-90), updated: now, cwd: "/Users/demo/api"),
        ]
    }

    /// Fictional album art: a gradient with a sun.
    private static func artwork() -> NSImage {
        let img = NSImage(size: NSSize(width: 200, height: 200))
        img.lockFocus()
        NSGradient(colors: [NSColor(red: 0.98, green: 0.45, blue: 0.4, alpha: 1), NSColor(red: 0.35, green: 0.2, blue: 0.6, alpha: 1)])!
            .draw(in: NSRect(x: 0, y: 0, width: 200, height: 200), angle: -90)
        NSColor(red: 1, green: 0.85, blue: 0.4, alpha: 1).setFill()
        NSBezierPath(ovalIn: NSRect(x: 60, y: 70, width: 80, height: 80)).fill()
        NSColor(white: 0.08, alpha: 1).setFill()
        NSBezierPath(rect: NSRect(x: 0, y: 0, width: 200, height: 70)).fill()
        img.unlockFocus()
        return img
    }

    /// Shared stores: swapped for demo values during the render, then put back.
    private enum Stores {
        struct Saved { let devices: [DeviceBattery]; let quotes: [String: Quote]; let symbols: [String]; let countdowns: [Countdown]
            let cpu: Double; let mem: Double; let cpuH: [Double]; let netH: [Double]; let netIn: Double; let netOut: Double
            let cpuTemp: Double?; let fans: [SMC.Fan] }
        static func save() -> Saved {
            let s = SystemStats.shared
            return Saved(devices: DevicesStore.shared.devices, quotes: StocksStore.shared.quotes, symbols: StocksStore.shared.symbols,
                         countdowns: CountdownStore.shared.items, cpu: s.cpu, mem: s.memUsed, cpuH: s.cpuHistory, netH: s.netHistory,
                         netIn: s.netIn, netOut: s.netOut, cpuTemp: s.cpuTemp, fans: s.fans)
        }
        static func restore(_ v: Saved) {
            DevicesStore.shared.devices = v.devices
            StocksStore.shared.quotes = v.quotes
            CountdownStore.shared.items = v.countdowns
            let s = SystemStats.shared
            s.cpu = v.cpu; s.memUsed = v.mem; s.cpuHistory = v.cpuH; s.netHistory = v.netH; s.netIn = v.netIn; s.netOut = v.netOut
            s.cpuTemp = v.cpuTemp; s.fans = v.fans
            // Keep the real list: re-save the symbols last (their didSet writes the real defaults once swapped back).
            if StocksStore.shared.symbols != v.symbols { DispatchQueue.main.async { StocksStore.shared.symbols = v.symbols } }
        }
        static func fillDemo() {
            DevicesStore.shared.devices = [DeviceBattery(name: "MacBook Pro", kind: .mac, level: 76, charging: true),
                                           DeviceBattery(name: "AirPods Pro", kind: .headphones, level: 90, detail: "G 90 % · D 95 % · Boîtier 60 %"),
                                           DeviceBattery(name: "Magic Mouse", kind: .mouse, level: 34)]
            func q(_ s: String, _ n: String, _ c: String, _ p: Double, _ prev: Double) -> Quote {
                let pts = (0..<26).map { i in prev + (p - prev) * Double(i) / 25 + sin(Double(i) * 0.9) * abs(p - prev) * 0.35 }
                return Quote(symbol: s, name: n, currency: c, price: p, previous: prev, points: pts)
            }
            StocksStore.shared.symbols = ["AAPL", "NVDA", "BTC-EUR"]
            StocksStore.shared.quotes = ["AAPL": q("AAPL", "Apple", "USD", 231.4, 228.1), "NVDA": q("NVDA", "NVIDIA", "USD", 142.8, 145.2),
                                         "BTC-EUR": q("BTC-EUR", "Bitcoin", "EUR", 61_250, 60_100)]
            CountdownStore.shared.items = [Countdown(title: "Vacances", date: Date().addingTimeInterval(12 * 86_400), symbol: "airplane")]
            let s = SystemStats.shared
            s.cpu = 0.23; s.memUsed = s.memTotal * 0.58; s.netIn = 1_200_000; s.netOut = 240_000; s.cpuTemp = 54
            s.cpuHistory = (0..<60).map { 0.12 + 0.1 * abs(sin(Double($0) / 6)) }
            s.netHistory = (0..<60).map { 600_000 + 500_000 * abs(sin(Double($0) / 4)) }
        }
    }
}
