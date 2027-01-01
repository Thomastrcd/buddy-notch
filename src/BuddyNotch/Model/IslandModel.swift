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

enum IslandMode: Equatable { case closed, compact, echo, recap, arrival, notice, noticeFull, level, expanded, prompter, drop, permission, dictation }

struct Notice: Equatable {
    let title: String
    let body: String
    var app: String = ""            // app display name
    var bundle: String? = nil       // to show its icon and open it on click
    var subtitle: String = ""
}

final class IslandModel: ObservableObject {
    @Published var notchW: CGFloat
    @Published var notchH: CGFloat
    /// false on a screen without a notch: the island hangs under the menu bar as a capsule.
    @Published var hasNotch = true
    /// The island always hangs from the top edge, over the menu bar on screens without a notch.
    var topInset: CGFloat { 0 }
    /// Settings store. Swapped for a throwaway suite while the docs demo renders (never touches real pages).
    static var defaults = UserDefaults(suiteName: "local.buddy-notch") ?? .standard
    @Published var openMode: OpenMode = OpenMode(rawValue: defaults.string(forKey: "openMode") ?? "") ?? .instant {
        didSet { Self.defaults.set(openMode.rawValue, forKey: "openMode") }
    }
    @Published private(set) var recap: Recap?
    @Published private(set) var arrival: Arrival?
    /// The island is closing (hover just ended): softer resize and fade, see IslandRoot.
    @Published var closing = false
    /// Just closed: the open island's buddies stay drawn a moment, over the closed row fading in under them.
    @Published var walkersTail = false
    /// "Arranger le décor": the open island's props can be dragged (ends when the island closes).
    @Published var arrangingScenery = false
    /// Sub-agents at work (Claude's Agent tool): each one is a mini buddy next to its parent.
    @Published private(set) var subagents: [SubAgent] = []
    func subagentEvent(_ e: SubAgentEvent) {
        switch e.phase {
        case .start:
            guard !subagents.contains(where: { $0.id == e.id && !e.id.isEmpty }) else { return }
            subagents.append(SubAgent(id: e.id.isEmpty ? UUID().uuidString : e.id, session: e.session, agent: e.agent,
                                      title: e.title, kind: e.kind, background: e.background, since: Date()))
        case .toolDone:
            // A background one only returns its launch here: it ends at SubagentStop.
            subagents.removeAll { $0.id == e.id && !$0.background }
        case .stop:
            // Which one stopped, when the hook says; else the oldest background one of that session.
            if let i = subagents.firstIndex(where: { $0.id == e.id }) { subagents.remove(at: i) }
            else if let i = subagents.firstIndex(where: { $0.session == e.session && $0.background }) { subagents.remove(at: i) }
        }
    }
    /// The parent stopped (its foreground sub-agents with it) or left (all of them); ghosts after 30 min.
    func subagentsParent(_ session: String, state: String) {
        let stale = Date().addingTimeInterval(-1800)
        subagents.removeAll { $0.since < stale || ($0.session == session && (state == "end" || (state == "done" && !$0.background))) }
    }
    /// The scenery inventory (home tab): what is out, what is put away, and a preview of each action.
    @Published var showInventory = false
    @Published var sceneryVersion = 0          // bumped when the scenery changes: the inventory redraws
    private var previewUntil = Date.distantPast

    func setFurniture(_ id: String, out: Bool) {
        if out && !BuddyXP.unlocked(id) { return }     // locked: earn more XP first
        var p = LumiHost.placed
        if out { if !p.contains(id) { p.append(id) } } else {
            p.removeAll { $0 == id }
            var saved = LumiHost.savedScenery; saved[id] = nil; LumiHost.savedScenery = saved   // next time: a free spot
        }
        LumiHost.placed = p
        sceneryVersion += 1
    }
    func resetScenery() { LumiHost.resetScenery(); sceneryVersion += 1 }

    /// A buddy shows the action now: the piece is put out if needed, and if no (or not enough) buddy is at work,
    /// stand-ins come along for a little while.
    func previewFurniture(_ actionID: String) {
        guard let (f, act) = LumiHost.action(actionID), BuddyXP.unlocked(f) else { return }
        var wait = 0.0
        if !LumiHost.placed.contains(f.id) { setFurniture(f.id, out: true); wait = 0.4 }
        let need = act.duo != nil ? 2 : 1
        var count = Set(sessions.filter { $0.state == .working }.map(\.agent)).count
        let now = Date()
        for agent in ["claude", "codex", "cursor", "copilot", "antigravity"] where count < need && !sessions.contains(where: { $0.agent == agent }) {
            sessions.append(AgentSession(id: "demo-preview-" + agent, agent: agent, project: "aperçu", state: .working,
                                         message: "", since: now, updated: now))
            count += 1; wait = 1.2
        }
        if sessions.contains(where: { $0.id.hasPrefix("demo-preview-") }) {
            previewUntil = now.addingTimeInterval(40)
            DispatchQueue.main.asyncAfter(deadline: .now() + 40.5) { [weak self] in
                guard let self, Date() >= self.previewUntil else { return }
                self.sessions.removeAll { $0.id.hasPrefix("demo-preview-") }
            }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + wait) {
            NotificationCenter.default.post(name: LumiHost.previewNote, object: actionID)
        }
    }
    /// The launch animation just ended: the island closes with a softer, slower handover.
    @Published var afterArrival = false
    private var arrivalTimer: Timer?
    /// Plays the launch animation for a session that just appeared.
    func showArrival(_ a: Arrival) {
        guard request == nil, !hovering, !quiet, on(.arrival) else { return }
        arrival = a
        arrivalTimer?.invalidate()
        arrivalTimer = Timer.scheduledTimer(withTimeInterval: 2.8, repeats: false) { [weak self] _ in
            guard let self else { return }
            // Hand over softly to the closed island (slower resize, plain crossfade: see IslandRoot).
            self.afterArrival = true
            self.arrival = nil
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) { self.afterArrival = false }
        }
    }

    // Auto-approve: sessions the user trusted ("Toujours"); cleared when the session ends.
    @Published var trusted: Set<String> = []
    /// Copilot sends no session id: its trust is per project folder, and lasts until it stops (see onStatus).
    static func copilotTrustKey(_ cwd: String) -> String { "copilot:" + cwd }
    func trustKey(_ s: AgentSession) -> String { s.agent == "copilot" ? Self.copilotTrustKey(s.cwd) : s.id }
    // Meeting mode: camera or microphone in use → quiet island.
    @Published var meetingAuto: Bool = defaults.object(forKey: "meetingAuto") as? Bool ?? true {
        didSet { Self.defaults.set(meetingAuto, forKey: "meetingAuto") }
    }
    @Published var inMeeting = false

    // Settings (batch E), persisted.
    @Published private(set) var features: [String: Bool] =
        defaults.dictionary(forKey: "features") as? [String: Bool] ?? [:]
    func on(_ f: Feature) -> Bool { features[f.rawValue] ?? true }
    func set(_ f: Feature, _ v: Bool) {
        features[f.rawValue] = v
        Self.defaults.set(features, forKey: "features")
        if f == .clipboard && !v { clips.removeAll() }
        if f == .screenshots && !v { shots.removeAll() }
        if f == .keepAwake { onSessionsChange?(sessions) }
        if f == .instantShots { ScreenshotService.applyInstant(v) }
        onFeaturesChange?()
    }
    @Published var lightStyle = LightStyle(rawValue: defaults.string(forKey: "lightStyle") ?? "") ?? .bar {
        didSet { Self.defaults.set(lightStyle.rawValue, forKey: "lightStyle") }
    }
    @Published var lightTheme = LightTheme(rawValue: defaults.string(forKey: "lightTheme") ?? "") ?? .amber {
        didSet { Self.defaults.set(lightTheme.rawValue, forKey: "lightTheme") }
    }
    /// Levels keep their own colour (green battery, red timer…) instead of the theme.
    @Published var levelOwnColors: Bool = defaults.object(forKey: "levelOwnColors") as? Bool ?? true {
        didSet { Self.defaults.set(levelOwnColors, forKey: "levelOwnColors") }
    }
    @Published var lightIntensity: Double = defaults.object(forKey: "lightIntensity") as? Double ?? 1 {
        didSet { Self.defaults.set(lightIntensity, forKey: "lightIntensity") }
    }
    @Published var lightPreview = false   // settings "Tester" button
    func previewLight() {
        lightPreview = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) { [weak self] in self?.lightPreview = false }
    }
    var openSettings: (() -> Void)?

    // Mirrored app notification banner.
    @Published private(set) var notice: Notice?
    private var noticeTimer: Timer?
    func showNotice(_ n: Notice) {
        guard request == nil, !hovering, !quiet, on(.appNotices) else { return }
        notice = n
        noticeTimer?.invalidate()
        endNotice(after: 6)
    }
    /// Hides the banner after a delay, but never while the pointer is reading it.
    private func endNotice(after t: TimeInterval) {
        noticeTimer = Timer.scheduledTimer(withTimeInterval: t, repeats: false) { [weak self] _ in
            guard let self else { return }
            if self.hovering { self.endNotice(after: 1) } else { self.notice = nil }
        }
    }
    func dismissNotice() { noticeTimer?.invalidate(); notice = nil }
    /// Setup checklist shown in the island.
    @Published var showSetup = false
    /// Notification database unreadable: Full Disk Access is needed.
    @Published var noticeNeedsAccess = false
    var onFeaturesChange: (() -> Void)?
    var quiet: Bool { meetingAuto && inMeeting }
    private var recapTimer: Timer?
    var onSessionsChange: (([AgentSession]) -> Void)?
    static let ear: CGFloat = 70
    static let echoEar: CGFloat = 110

    // MARK: batch B state (persisted in `defaults`)
    @Published var toolTab: ToolTab = .calculator
    @Published var pages: [HomePage] = IslandModel.loadPages() {
        didSet {
            if let d = try? JSONEncoder().encode(pages) { Self.defaults.set(d, forKey: "homePages") }
            if pageIndex >= pages.count { pageIndex = max(0, pages.count - 1) }
        }
    }
    @Published var pageIndex: Int = defaults.integer(forKey: "pageIndex") {
        didSet {
            Self.defaults.set(pageIndex, forKey: "pageIndex"); detail = nil; applyPageTheme()
            if pageIndex != oldValue {
                rowOffset = 0; rowX = 0
                rowScroll = ScrollPosition(edge: .leading)
                // A page becoming current shows its start (unless a back swipe says otherwise).
                rowAtStart = true; rowAtEnd = rowOverflow(pageIndex, visible: size(.expanded).width - 28) <= 1
            }
        }
    }
    @Published var renamingPage: String?
    /// Page whose icon grid is open in the editor.
    @Published var iconPickerFor: String?
    @Published var pageActionsFor: String?
    /// Page being dragged in the editor's page list.
    var dragPage: String?
    @Published var newPageOpen = false
    /// Live horizontal offset while swiping between pages with two fingers.
    @Published var pageDrag: CGFloat = 0
    /// The pointer is over the page dots: a swipe or the wheel turns the page there.
    var overDots = false
    /// Horizontal scroll inside the current page (widgets wider than the island).
    @Published var rowOffset: CGFloat = 0
    /// Scroll position of the current page's row (set by mouse drags) and its live x offset.
    @Published var rowScroll = ScrollPosition(edge: .leading)
    var rowX: CGFloat = 0
    /// A mouse drag just scrolled: the click that ends it must not open a card.
    var dragScrolled = false
    /// Native scroll position of the current page's row: at its start / end (page swipes take over there).
    @Published var rowAtStart = true
    @Published var rowAtEnd = true
    /// How far the current page's row can scroll for a given visible width.
    func rowOverflow(_ index: Int, visible: CGFloat) -> CGFloat {
        guard pages.indices.contains(index) else { return 0 }
        let cards = pages[index].widgets.compactMap { HomeWidget(id: $0) }
        let total = cards.reduce(0) { $0 + $1.width } + CGFloat(max(0, cards.count - 1)) * 10
        return max(0, total - visible)
    }
    private static func loadPages() -> [HomePage] {
        if let d = defaults.data(forKey: "homePages"), var p = try? JSONDecoder().decode([HomePage].self, from: d), !p.isEmpty {
            // Repair names where a page drag's payload got pasted into the rename field.
            for i in p.indices {
                p[i].name = p[i].name.replacingOccurrences(of: "page:[0-9A-Fa-f-]{36}", with: "", options: .regularExpression)
                if p[i].name.trimmingCharacters(in: .whitespaces).isEmpty { p[i].name = "Page \(i + 1)" }
                p[i].widgets = Self.migrateWidgets(p[i].widgets)
            }
            return p
        }
        // First run with pages: the old single home becomes "Accueil", plus Santé and Dev.
        let old = migrateWidgets(defaults.stringArray(forKey: "homeCards") ?? ["agents", "music", "weather", "agenda"])
        return [HomePage(name: "Accueil", symbol: "house.fill", widgets: old)] + HomePage.templates[1...2].map {
            var p = $0; p.id = UUID().uuidString; return p
        }
    }
    /// Renamed widget ids: the combined "Météo & agenda" card became two widgets.
    static func migrateWidgets(_ ids: [String]) -> [String] {
        ids.flatMap { id -> [String] in
            switch id {
            case "info": return ["weather.small", "agenda.small"]
            case "info.weather": return ["weather"]
            case "info.agenda": return ["agenda"]
            default: return [id]
            }
        }
    }
    /// Widgets of the current page (all editing code goes through this).
    var homeCards: [HomeWidget] {
        get { pages.indices.contains(pageIndex) ? pages[pageIndex].widgets.compactMap { HomeWidget(id: $0) } : [] }
        set { if pages.indices.contains(pageIndex) { pages[pageIndex].widgets = newValue.map(\.id) } }
    }
    func addPage(_ template: HomePage) {
        var p = template; p.id = UUID().uuidString
        if pages.contains(where: { $0.name == p.name }) { p.name += " \(pages.count + 1)" }
        pages.append(p); pageIndex = pages.count - 1
    }
    /// Each page can have its own theme; the default one applies otherwise.
    func applyPageTheme() {
        guard pages.indices.contains(pageIndex) else { return }
        let t = pages[pageIndex].theme.flatMap(ThemeID.init(rawValue:))
            ?? ThemeID(rawValue: Self.defaults.string(forKey: "theme") ?? "") ?? .night
        if theme != t { theme = t }
    }
    func deletePage(_ id: String) {
        guard pages.count > 1 else { return }
        pages.removeAll { $0.id == id }
    }
    @Published var theme: ThemeID = ThemeID(rawValue: defaults.string(forKey: "theme") ?? "") ?? {
        // Migration from the old "Fond" setting.
        switch defaults.string(forKey: "homeBackground") ?? "" {
        case "aurora": return .aurora
        case "ocean": return .ocean
        case "ember": return .ember
        case "graphite": return .graphite
        case "photo": return .photo
        default: return .night
        }
    }() {
        didSet {
            guard pages.indices.contains(pageIndex) else { Self.defaults.set(theme.rawValue, forKey: "theme"); return }
            if pages[pageIndex].theme != theme.rawValue { pages[pageIndex].theme = theme.rawValue }
        }
    }
    enum EditorPage { case widgets, themes }
    @Published var editorPage: EditorPage = .widgets
    @Published var editorType: HomeCard = .agents
    @Published var editHover: HomeWidget?
    @Published var homePhoto: NSImage? = defaults.string(forKey: "homePhoto").flatMap { NSImage(contentsOfFile: $0) }
    @Published var editingHome = false
    /// iPhone-like edit mode: long press on a widget → widgets wiggle, "−" removes, "+" adds, drag reorders.
    @Published var jiggle = false {
        // Edit mode swaps the row for another scroll view: carry the scroll position over.
        didSet { if jiggle != oldValue { rowScroll = ScrollPosition(x: rowX) } }
    }
    @Published var note: String = defaults.string(forKey: "note") ?? "" {
        didSet { Self.defaults.set(note, forKey: "note") }
    }
    @Published var reminders: [ReminderItem] = []
    var completeReminder: ((String) -> Void)?
    @Published var calcInput = ""

    // Pomodoro
    @Published private(set) var pomoPhase: PomoPhase = .focus
    @Published private(set) var pomoRunning = false
    @Published private(set) var pomoRemaining: TimeInterval = {
        let m = (defaults.array(forKey: "pomoMinutes") as? [Int]) ?? [25]
        return TimeInterval((m.first ?? 25) * 60)
    }()
    @Published private(set) var pomoDone = 0           // focus sessions finished
    private var pomoEnd: Date?
    private var pomoTimer: Timer?
    func pomoDuration(_ p: PomoPhase) -> TimeInterval {
        switch p {
        case .focus: return TimeInterval(pomoMinutes[0] * 60)
        case .shortBreak: return TimeInterval(pomoMinutes[1] * 60)
        case .longBreak: return TimeInterval(pomoMinutes[2] * 60)
        }
    }
    func pomoToggle() {
        if pomoRunning {
            pomoRemaining = max(0, pomoEnd?.timeIntervalSinceNow ?? pomoRemaining)
            pomoRunning = false; pomoEnd = nil
        } else {
            pomoEnd = Date().addingTimeInterval(pomoRemaining)
            pomoRunning = true
            pomoTimer?.invalidate()
            pomoTimer = Repeating.every(0.5) { [weak self] in self?.pomoTick() }
        }
    }
    func pomoReset() {
        pomoRunning = false; pomoEnd = nil; pomoTimer?.invalidate()
        pomoPhase = .focus; pomoDone = 0; pomoRemaining = pomoDuration(.focus)
    }
    func pomoSkip() { pomoAdvance(notify: false) }
    var pomoLeft: TimeInterval { pomoRunning ? max(0, pomoEnd?.timeIntervalSinceNow ?? 0) : pomoRemaining }
    private func pomoTick() {
        guard pomoRunning, let end = pomoEnd else { return }
        if end.timeIntervalSinceNow <= 0 { pomoAdvance(notify: true) }
    }
    private func pomoAdvance(notify: Bool) {
        let wasRunning = pomoRunning
        if pomoPhase == .focus { pomoDone += 1 }
        pomoPhase = pomoPhase == .focus ? (pomoDone % 4 == 0 ? .longBreak : .shortBreak) : .focus
        pomoRemaining = pomoDuration(pomoPhase)
        pomoEnd = wasRunning ? Date().addingTimeInterval(pomoRemaining) : nil
        if notify {
            if !quiet && on(.sounds) { NSSound(named: "Hero")?.play() }
            showLevel(LevelHUD(kind: .timer, value: 1, muted: false,
                               label: pomoPhase == .focus ? "Au travail !" : "\(pomoPhase.title) !"), duration: 3)
        }
    }

    // Shelf (file references, persisted) and drop zone
    @Published var shelf: [URL] = (defaults.stringArray(forKey: "shelf") ?? [])
        .map { URL(fileURLWithPath: $0) }.filter { FileManager.default.fileExists(atPath: $0.path) } {
        didSet { Self.defaults.set(shelf.map(\.path), forKey: "shelf") }
    }
    @Published var dropReady = false
    /// Mirror widget: camera on (until the island closes) and the ring light of its detail page.
    @Published var mirrorOn = false
    @Published var mirrorRing = false
    /// Zone under the dragged file in the drop tray (highlighted).
    @Published var dropTarget: DropTarget?
    /// A file is being dragged out of the shelf: don't open the drop tray for it.
    var draggingFromShelf = false
    /// Share sheet (Messages, Mail, Notes…) anchored on the island; set by the controller.
    var share: (([URL]) -> Void)?
    func addToShelf(_ urls: [URL]) {
        let new = urls.filter { u in !shelf.contains(u) }
        guard !new.isEmpty else { return }
        shelf.append(contentsOf: new)
        dropReady = false
        showLevel(LevelHUD(kind: .shelf, value: 1, muted: false,
                           label: new.count == 1 ? "Sur l'étagère" : "\(new.count) fichiers"), duration: 1.5)
    }
    func airDrop(_ urls: [URL]) {
        guard !urls.isEmpty, let svc = NSSharingService(named: .sendViaAirDrop) else { return }
        NSApp.activate(ignoringOtherApps: true)
        svc.perform(withItems: urls)
    }

    // Screenshot cord
    @Published var shots: [Shot] = []
    @Published var cordOpen = false
    /// Hidden with right-click; touching the screen edge brings it back.
    @Published var cordHidden = false
    private var cordTimer: Timer?
    func addShot(_ shot: Shot) {
        cordHidden = false
        shots.insert(shot, at: 0)
        if shots.count > 5 { shots.removeLast(shots.count - 5) }
        cordOpen = true
        cordTimer?.invalidate()
        cordTimer = Timer.scheduledTimer(withTimeInterval: 6, repeats: false) { [weak self] _ in self?.cordOpen = false }
    }
    func holdCord(_ open: Bool) {
        cordTimer?.invalidate()
        if open { cordOpen = true }
        else { cordTimer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: false) { [weak self] _ in self?.cordOpen = false } }
    }

    // Teleprompter
    @Published var prompterText: String = defaults.string(forKey: "prompterText") ?? "" {
        didSet { Self.defaults.set(prompterText, forKey: "prompterText") }
    }
    @Published var prompterSpeed: Double = { let v = defaults.double(forKey: "prompterSpeed"); return v > 0 ? v : 20 }() {
        didSet { Self.defaults.set(prompterSpeed, forKey: "prompterSpeed") }
    }
    /// Index in `prompterColors`.
    @Published var prompterColor: Int = defaults.integer(forKey: "prompterColor") {
        didSet { Self.defaults.set(prompterColor, forKey: "prompterColor") }
    }
    static let prompterColors: [Color] = [.white, Color(red: 1, green: 0.86, blue: 0.3), Color(red: 0.45, green: 0.95, blue: 0.6),
                                          Color(red: 0.45, green: 0.85, blue: 1), Color(red: 1, green: 0.62, blue: 0.35), Color(red: 1, green: 0.55, blue: 0.8)]
    /// Pause before the text starts moving, to settle the eyes on the first line.
    static let prompterLeadIn = 1.5
    @Published private(set) var prompterPlaying = false
    private(set) var prompterStart = Date()
    private(set) var prompterOffset: Double = 0
    func prompterToggle() {
        if prompterPlaying {
            prompterOffset += max(0, Date().timeIntervalSince(prompterStart) - (prompterOffset == 0 ? Self.prompterLeadIn : 0)) * prompterSpeed
            prompterPlaying = false
        } else {
            guard !prompterText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
            prompterStart = Date(); prompterPlaying = true; hovering = false
        }
    }
    func prompterRewind() { prompterOffset = 0; prompterStart = Date() }

    @Published var hovering = false {
        didSet {
            if !hovering && oldValue {
                // Stop what must stop now; reset what is on screen only once the closing animation is over,
                // so the content doesn't change while it fades out.
                arrangingScenery = false
                mirrorOn = false; mirrorRing = false; scrub = nil; dragCard = nil; editHover = nil; pageDrag = 0; overDots = false
                closing = true
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.55) { [weak self] in
                    guard let self else { return }
                    self.closing = false
                    guard !self.hovering else { return }
                    self.walkersTail = true
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak self] in self?.walkersTail = false }
                    self.tab = .home; self.clipQuery = ""; self.detail = nil; self.editingHome = false; self.jiggle = false
                    self.renamingPage = nil; self.showSetup = false; self.showInventory = false; self.iconPickerFor = nil; self.pageActionsFor = nil
                    self.newPageOpen = false
                }
            }
            else if hovering != oldValue { applyPageTheme(); musicRefresh?(); yazioRefresh?(); ghRefresh?(); hevyRefresh?() }   // fresh data when the island opens
        }
    }
    var musicRefresh: (() -> Void)?
    var musicVolume: ((Double) -> Void)?
    // YAZIO (unofficial API, tokens in the Keychain)
    @Published var yazio = YazioDay()
    @Published var yazioState: YazioState = .disconnected
    @Published var yazioEmail = ""
    @Published var yazioPassword = ""
    var yazioLogin: (() -> Void)?
    var yazioImport: (() -> Void)?
    /// The YAZIO MCP of Claude Desktop already has credentials (`yazio-local` env).
    var yazioCanImport: Bool { YazioService.desktopCredentials() != nil }
    var yazioLogout: (() -> Void)?
    var yazioRefresh: (() -> Void)?

    // Hevy (official API, key from Claude Desktop's hevy MCP or pasted once)
    @Published var hevy = HevyData()
    @Published var hevyState: YazioState = .disconnected
    @Published var hevyKeyInput = ""
    var hevySaveKey: (() -> Void)?
    var hevyRefresh: (() -> Void)?

    // GitHub (through the gh CLI)
    @Published var ghPinned: [String] = defaults.stringArray(forKey: "ghPinned") ?? [] {
        didSet { Self.defaults.set(ghPinned, forKey: "ghPinned"); ghRefresh?() }
    }
    @Published var ghRepos: [GHRepo] = []
    @Published var ghReviews = 0
    @Published var ghMine = 0
    @Published var ghRecent: [String] = []
    @Published var ghError = ""
    @Published var ghQuery = ""
    var ghRefresh: (() -> Void)?

    /// Home card opened as a detail page (click on a card).
    @Published var detail: HomeCard?
    /// Dictation (hold right ⌥): the pill is shown while `dictating`; live text and waveform live apart.
    @Published var dictating = false
    let dictationState = DictationState()
    /// Weather place: a city name, or "" = the Mac's location (Location Services), else the IP guess.
    @Published var weatherCity = defaults.string(forKey: "weatherCity") ?? "" {
        didSet { Self.defaults.set(weatherCity, forKey: "weatherCity") }
    }
    var weatherReload: (() -> Void)?
    /// Dictation language (locale id); "" = the Mac's language.
    @Published var dictationLocale = defaults.string(forKey: "dictationLocale") ?? "" {
        didSet { Self.defaults.set(dictationLocale, forKey: "dictationLocale") }
    }
    var dictationPasting = false          // our own ⌘V: no shortcut echo
    @Published var dragCard: HomeWidget?   // widget being dragged in the home editor
    @Published var events: [CalEvent] = []
    @Published var weather = WeatherDetail()
    @Published var newReminder = ""
    var addReminder: ((String) -> Void)?
    @Published var pomoMinutes: [Int] = (defaults.array(forKey: "pomoMinutes") as? [Int]).flatMap { $0.count == 3 ? $0 : nil } ?? [25, 5, 15] {
        didSet {
            Self.defaults.set(pomoMinutes, forKey: "pomoMinutes")
            if !pomoRunning { pomoRemaining = pomoDuration(pomoPhase) }
        }
    }
    var musicSeek: ((Double) -> Void)?
    @Published var scrub: Double?          // 0…1 while dragging the music timeline
    @Published var clipQuery = ""
    @Published var sessions: [AgentSession] = IslandModel.loadSessions() {
        didSet { onSessionsChange?(sessions); saveSessions() }
    }

    /// Sessions survive a daemon restart (rebuild, crash), so the turn clock keeps counting.
    private struct SavedSession: Codable {
        let id, agent, project, cwd, state, message: String
        let since, updated: Date
        let turnStart: Date?
        let tools: Int
    }
    private static let sessionsKey = "sessions"
    private func saveSessions() {
        let saved = sessions.map {
            SavedSession(id: $0.id, agent: $0.agent, project: $0.project, cwd: $0.cwd,
                         state: $0.state == .done ? "done" : $0.state == .attention ? "attention" : "working",
                         message: $0.message, since: $0.since, updated: $0.updated, turnStart: $0.turnStart, tools: $0.tools)
        }
        if let data = try? JSONEncoder().encode(saved) { Self.defaults.set(data, forKey: Self.sessionsKey) }
    }
    private static func loadSessions() -> [AgentSession] {
        guard let data = defaults.data(forKey: sessionsKey),
              let saved = try? JSONDecoder().decode([SavedSession].self, from: data) else { return [] }
        let now = Date()
        return saved.compactMap { v in
            let st: AgentState = v.state == "done" ? .done : v.state == "attention" ? .attention : .working
            guard st != .done, now.timeIntervalSince(v.updated) < 900 else { return nil }
            return AgentSession(id: v.id, agent: v.agent, project: v.project, state: st, message: v.message,
                                since: v.since, updated: v.updated, turnStart: v.turnStart, cwd: v.cwd, tools: v.tools)
        }
    }
    @Published private(set) var level: LevelHUD?
    private var levelTimer: Timer?

    var filteredClips: [ClipItem] {
        let q = clipQuery.trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty else { return clips }
        return clips.filter { $0.preview.range(of: q, options: [.caseInsensitive, .diacriticInsensitive]) != nil }
    }

    /// Agent status from hooks. Main thread.
    func agentEvent(agent: String, state: String, session: String, cwd: String, message: String, event: String = "") {
        let now = Date()
        let st: AgentState = state == "done" || state == "end" ? .done : state == "attention" ? .attention : .working
        let project = URL(fileURLWithPath: cwd).lastPathComponent
        let isTool = event == "tool" || event == "PostToolUse"
        let i: Int
        if let found = sessions.firstIndex(where: { $0.id == session }) {
            i = found
            if sessions[i].state != st { sessions[i].since = now }
            sessions[i].state = st
            sessions[i].updated = now
            if !message.isEmpty { sessions[i].message = message }
            if !project.isEmpty && project != "/" { sessions[i].project = project }
            if !cwd.isEmpty && cwd != "/" { sessions[i].cwd = cwd }
        } else {
            sessions.insert(AgentSession(id: session, agent: agent, project: project == "/" ? "" : project,
                                         state: st, message: message, since: now, updated: now,
                                         cwd: cwd == "/" ? "" : cwd), at: 0)
            i = 0
            if st != .done {
                showArrival(Arrival(agent: agent, name: sessions[0].name, project: sessions[0].project, at: now))
            }
        }
        // Turn stats for the recap card.
        if st != .done && sessions[i].turnStart == nil { sessions[i].turnStart = now; sessions[i].tools = 0 }
        if isTool { sessions[i].tools += 1 }
        if st == .done, let start = sessions[i].turnStart {
            let sess = sessions[i]
            sessions[i].turnStart = nil
            awardXP(agent: sess.agent, duration: now.timeIntervalSince(start), tools: sess.tools)
            recordTurn(start: start, end: now, tools: sess.tools, cwd: sess.cwd)
            if now.timeIntervalSince(start) >= 30 {
                showRecap(Recap(agent: sess.agent, name: sess.name, project: sess.project,
                                duration: now.timeIntervalSince(start), tools: sess.tools))
            }
        }
    }

    func showRecap(_ r: Recap) {
        guard request == nil, !hovering, !quiet, on(.recap) else { return }
        recap = r
        recapTimer?.invalidate()
        recapTimer = Timer.scheduledTimer(withTimeInterval: 4, repeats: false) { [weak self] _ in self?.recap = nil }
    }

    /// Drops finished (after 6 s) and stale (15 min) sessions.
    func pruneSessions() {
        let now = Date()
        let kept = sessions.filter {
            if $0.agent != "copilot" && $0.id == $0.agent { return false }   // ghost without a session id
            return true
        }.filter {
            switch $0.state {
            case .done: return now.timeIntervalSince($0.updated) < 6
            case .working: return now.timeIntervalSince($0.updated) < 900
            case .attention: return now.timeIntervalSince($0.updated) < 1_800
            }
        }
        if kept != sessions { sessions = kept }
    }

    func showLevel(_ hud: LevelHUD, duration: TimeInterval = 1.5) {
        guard request == nil, !hovering, !quiet else { return }
        switch hud.kind {
        case .volume, .brightness: guard on(.volumeHUD) else { return }
        case .battery: guard on(.battery) else { return }
        case .capsLock: guard on(.capsLock) else { return }
        default: break
        }
        level = hud
        levelTimer?.invalidate()
        levelTimer = Timer.scheduledTimer(withTimeInterval: duration, repeats: false) { [weak self] _ in
            self?.level = nil
        }
    }
    @Published var tab: IslandTab = .home
    @Published var clips: [ClipItem] = []
    @Published private(set) var echo: ClipItem?
    @Published private(set) var copiedID: UUID?
    private(set) var echoStart = Date()
    private var echoTimer: Timer?
    private var copiedTimer: Timer?
    var clipRestore: ((ClipItem) -> Void)?
    var clipDelete: ((ClipItem) -> Void)?
    var clipClear: (() -> Void)?

    /// Short "copied" animation in the notch; skipped when the island is busy.
    func showEcho(_ item: ClipItem) {
        guard request == nil, !hovering, !quiet else { return }
        echoStart = Date()
        echo = item
        echoTimer?.invalidate()
        echoTimer = Timer.scheduledTimer(withTimeInterval: 1.6, repeats: false) { [weak self] _ in
            self?.echo = nil
        }
    }

    func flashCopied(_ id: UUID) {
        copiedID = id
        copiedTimer?.invalidate()
        copiedTimer = Timer.scheduledTimer(withTimeInterval: 1.2, repeats: false) { [weak self] _ in
            self?.copiedID = nil
        }
    }

    @Published var agent: AgentStatus = .idle
    @Published private(set) var request: PermissionRequest?
    @Published private(set) var buttonsEnabled = false
    @Published var music = MusicInfo()
    @Published var temperature = "–"
    @Published var weatherSymbol = "cloud"
    @Published var nextEvent: NextEvent?
    /// Refreshed every 20 s so time-based things (meeting soon) update.
    @Published var clock = Date()
    // Daily recap ("Ma journée", see DayRecapService): today's counters, persisted per day.
    @Published var dayRecap = DayRecap.today { didSet { dayRecap.save() } }
    @Published var dayRecapReady = false     // evening recap not opened yet: the card glows
    /// Timed event starting within 15 min, or started less than 5 min ago.
    var meetingSoon: CalEvent? {
        guard on(.meetingSoon) else { return nil }
        let now = clock
        return events.first { !$0.allDay && $0.start.timeIntervalSince(now) <= 15 * 60 && now.timeIntervalSince($0.start) < 5 * 60 }
    }

    var onFinished: (() -> Void)?
    var musicAction: ((String) -> Void)?

    private var respond: RespondFn?
    private var askTimer: Timer?
    private var enableTimer: Timer?
    private var flashTimer: Timer?

    init(notchW: CGFloat, notchH: CGFloat) { self.notchW = notchW; self.notchH = notchH }

    var mode: IslandMode {
        if request != nil { return .permission }
        if dictating { return .dictation }
        if dropReady { return .drop }
        if prompterPlaying { return .prompter }
        if hovering && notice != nil { return .noticeFull }   // hovering a banner opens it in full
        if hovering { return .expanded }
        if level != nil { return .level }
        if notice != nil { return .notice }
        if arrival != nil { return .arrival }
        if recap != nil { return .recap }
        if echo != nil { return .echo }
        if quiet { return .closed }   // meeting: nothing but permissions and hover
        if agent != .idle || !sessions.isEmpty || music.playing || pomoRunning || meetingSoon != nil { return .compact }
        return .closed
    }

    func size(_ m: IslandMode) -> CGSize {
        switch m {
        case .closed:     return CGSize(width: notchW, height: notchH)
        case .compact:    return CGSize(width: notchW + 2 * Self.ear, height: notchH)
        case .echo, .level: return CGSize(width: notchW + 2 * Self.echoEar, height: notchH)
        case .recap:      return CGSize(width: max(400, notchW + 2 * Self.echoEar), height: notchH + 60)
        case .arrival:    return CGSize(width: max(440, notchW + 2 * Self.echoEar), height: notchH + 66)
        case .notice:     return CGSize(width: max(560, notchW + 2 * Self.echoEar), height: notchH + 76)
        case .noticeFull: return CGSize(width: max(620, notchW + 2 * Self.echoEar), height: notchH + 200)
        case .dictation:  return CGSize(width: max(460, notchW + 2 * Self.echoEar), height: notchH + 46)
        case .expanded:
            if tab == .home && editingHome { return CGSize(width: 790, height: notchH + 280) }
            if tab == .home && (detail != nil || showSetup || showInventory) { return CGSize(width: 600, height: notchH + 280) }
            return CGSize(width: 560, height: notchH + 168)
        case .prompter:   return CGSize(width: 580, height: notchH + 150)
        case .drop:       return CGSize(width: 440, height: notchH + 118)
        case .permission:
            if let qs = request?.questions {
                return CGSize(width: 600, height: notchH + 96 + CGFloat(qs.count) * 74)
            }
            return CGSize(width: 580, height: notchH + 168)
        }
    }
    func shoulder(_ m: IslandMode) -> CGFloat { m == .closed ? 0 : 8 }
    func bottomRadius(_ m: IslandMode) -> CGFloat {
        switch m {
        case .closed: return 9
        case .compact, .echo, .level: return 13
        case .recap, .arrival, .prompter, .drop, .notice, .noticeFull, .dictation: return 22
        case .expanded, .permission: return 28
        }
    }

    // Permission lifecycle — main thread only.

    /// Requests waiting their turn (another session's request is on screen). Answered in order.
    private var waiting: [(req: PermissionRequest, respond: RespondFn)] = []
    @Published private(set) var waitingCount = 0
    /// The agents' hooks give up after 120 s: a request older than this goes back to the terminal unshown.
    static let requestLife: TimeInterval = 110

    /// Registers a new request. Another session's request on screen: it waits its turn. The same session asking
    /// again: it moved on, so its previous request goes back to the terminal.
    func begin(_ req: PermissionRequest, respond: @escaping RespondFn) {
        if let i = waiting.firstIndex(where: { $0.req.session == req.session }) {
            waiting[i].respond([:]); waiting[i] = (req, respond)
            agentEvent(agent: req.agent, state: "attention", session: req.session, cwd: req.cwd, message: req.title)
            return
        }
        // Waits behind the one on screen, or behind those queued (between two: the answer's flash).
        if (request.map { $0.session != req.session } ?? !waiting.isEmpty) {
            waiting.append((req, respond)); waitingCount = waiting.count
            agentEvent(agent: req.agent, state: "attention", session: req.session, cwd: req.cwd, message: req.title)
            return
        }
        show(req, respond)
    }

    private func show(_ req: PermissionRequest, _ respond: @escaping RespondFn) {
        self.respond?([:])
        self.respond = respond
        flashTimer?.invalidate()
        agent = .idle
        buttonsEnabled = false
        request = req
        picks = [:]
        agentEvent(agent: req.agent, state: "attention", session: req.session, cwd: req.cwd, message: req.title)
        enableTimer?.invalidate()
        enableTimer = Timer.scheduledTimer(withTimeInterval: 0.8, repeats: false) { [weak self] _ in
            self?.buttonsEnabled = true
        }
        askTimer?.invalidate()
        // 90 s on screen, and never past the hook's own limit (it may have waited in the queue).
        let left = min(90, Self.requestLife - Date().timeIntervalSince(req.started))
        askTimer = Timer.scheduledTimer(withTimeInterval: max(1, left), repeats: false) { [weak self] _ in
            self?.finish([:], flash: nil)
        }
    }

    /// The next request in line, if its hook still waits.
    private func showNext() {
        guard request == nil else { return }
        while !waiting.isEmpty {
            let (req, respond) = waiting.removeFirst()
            waitingCount = waiting.count
            if Date().timeIntervalSince(req.started) < Self.requestLife - 5 { show(req, respond); return }
            respond([:])                                  // too late: its agent asks in the terminal
        }
    }

    func allow() { finish(["behavior": "allow"], flash: .approved) }
    /// Allow and trust the session: its next (non-risky) requests pass without asking.
    func allowAlways() {
        if let r = request { trusted.insert(r.session) }
        allow()
    }
    // AI agents usage ("Conso IA" widget), fed by AIUsageService.
    @Published var aiUsage = AIUsageSummary()

    @Published var picks: [Int: [String]] = [:]
    func togglePick(_ q: Int, _ label: String, multi: Bool) {
        var cur = picks[q] ?? []
        if multi { if let i = cur.firstIndex(of: label) { cur.remove(at: i) } else { cur.append(label) } }
        else { cur = [label] }
        picks[q] = cur
    }
    var canSend: Bool {
        guard let qs = request?.questions else { return false }
        return qs.indices.allSatisfy { !(picks[$0] ?? []).isEmpty }
    }
    /// Answers keyed by the full question text; multi-select joined with ", ".
    func sendAnswers() {
        guard let qs = request?.questions, canSend else { return }
        var answers: [String: String] = [:]
        for (i, q) in qs.enumerated() { answers[q.question] = (picks[i] ?? []).joined(separator: ", ") }
        finish(["answers": answers], flash: .approved)
    }

    func deny() {
        finish(["behavior": "deny",
                "message": "L'utilisateur a refusé cette commande depuis l'encoche."], flash: .denied)
    }
    func terminal() {
        finish([:], flash: nil)
        if let id = ProcessInfo.processInfo.environment["__CFBundleIdentifier"],
           let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) {
            let cfg = NSWorkspace.OpenConfiguration(); cfg.activates = true
            NSWorkspace.shared.openApplication(at: url, configuration: cfg) { _, _ in }
        }
    }

    /// Request settled elsewhere (terminal, close hook): release it.
    func cancelPending() {
        if request != nil || respond != nil { finish([:], flash: nil) }
    }
    /// The requests of a session (or agent) that moved on or stopped: on screen or waiting, released.
    func cancelPending(where gone: (PermissionRequest) -> Bool) {
        waiting.removeAll { if gone($0.req) { $0.respond([:]); return true }; return false }
        waitingCount = waiting.count
        if let r = request, gone(r) { finish([:], flash: nil) }
    }

    /// Answers the pending request exactly once, then resets.
    private func finish(_ response: [String: Any], flash: AgentStatus?) {
        askTimer?.invalidate(); askTimer = nil
        enableTimer?.invalidate(); enableTimer = nil
        respond?(response); respond = nil
        request = nil
        buttonsEnabled = false
        if let flash {
            agent = flash
            flashTimer?.invalidate()
            flashTimer = Timer.scheduledTimer(withTimeInterval: 1.5, repeats: false) { [weak self] _ in
                if self?.agent == flash { self?.agent = .idle }
            }
        } else {
            agent = .idle
        }
        if waiting.isEmpty { onFinished?() }
        // The flash shows the answer a moment, then the next one comes.
        else { DispatchQueue.main.asyncAfter(deadline: .now() + (flash == nil ? 0.1 : 0.6)) { [weak self] in self?.showNext() } }
    }

    // CI & PR widget (CIService, through gh)
    @Published var ci = CIState()
    var ciRefresh: (() -> Void)?
    // Water & breaks widget: live break tracking (water log lives in HydrationStore).
    @Published var breaks = BreakState()
    // Local dev servers (DevServersService): newest first; stop is checked and done by the service.
    @Published var devServers: [DevServer] = []
    var devServerStop: ((DevServer) -> Void)?
}
