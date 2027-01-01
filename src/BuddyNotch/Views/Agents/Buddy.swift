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

/// SwiftUI firefly, used for offscreen renders (docs) where CALayer views can't be drawn. Lumi: a firefly per agent session. White and busy while working, orange when it needs you,
/// green and calm when done. Together they dance; the one waiting steps out of the line.
struct Firefly: View {
    let state: AgentState
    var size: CGFloat = 11
    let t: Double
    let phase: Double
    var color: Color {
        switch state {
        case .working: return Color(red: 1, green: 0.97, blue: 0.8)
        case .attention: return .orange
        case .done: return Color(red: 0.35, green: 0.95, blue: 0.5)
        }
    }
    var body: some View {
        let flicker = state == .done ? 0.9 : 0.72 + 0.28 * abs(sin(t * (state == .attention ? 5 : 8.5) + phase * 2.3))
        ZStack {
            // Halo as a radial gradient (no blur: cheap to redraw every frame).
            Circle().fill(RadialGradient(colors: [color.opacity(0.6), color.opacity(0)], center: .center,
                                         startRadius: 0, endRadius: size * 1.2))
                .frame(width: size * 2.4, height: size * 2.4).opacity(flicker)
            Circle().fill(RadialGradient(colors: [.white, color, color.opacity(0)], center: .center,
                                         startRadius: 0, endRadius: size * 0.6))
                .frame(width: size * 1.2, height: size * 1.2)
                .opacity(flicker)
            // Tiny wings while flying.
            if state != .done {
                HStack(spacing: size * 0.55) {
                    Ellipse().fill(Color.white.opacity(0.35)).frame(width: size * 0.45, height: size * 0.75)
                        .rotationEffect(.degrees(-25 + 18 * sin(t * 26 + phase)))
                    Ellipse().fill(Color.white.opacity(0.35)).frame(width: size * 0.45, height: size * 0.75)
                        .rotationEffect(.degrees(25 - 18 * sin(t * 26 + phase)))
                }
                .offset(y: -size * 0.45)
            }
        }
        .frame(width: size * 1.6, height: size * 1.6)
    }
}

struct LumiRow: View {
    @Environment(\.docRender) var doc
    let sessions: [AgentSession]
    var subagents: [SubAgent] = []
    var size: CGFloat = 11
    var showLogos = false
    var music = false
    var sneak: BuddySneak? = nil
    /// One buddy per AI in use (Claude, Copilot, Codex, Cursor…); its state is the most urgent of its sessions.
    /// Its sub-agents follow each buddy (three at most per buddy: the notch is small).
    static func buddies(_ sessions: [AgentSession], subagents: [SubAgent]) -> [Buddy] {
        buddies(sessions).flatMap { b in
            [b] + subagents.filter { $0.agent == b.agent }.prefix(3).map {
                Buddy(agent: b.agent + "#" + $0.id, state: .working, parent: b.agent,
                      title: [$0.kind, $0.title].filter { !$0.isEmpty }.joined(separator: " · "))
            }
        }
    }
    static func buddies(_ sessions: [AgentSession]) -> [Buddy] {
        var order: [String] = []
        var best: [String: AgentState] = [:]
        func rank(_ s: AgentState) -> Int { s == .attention ? 2 : s == .working ? 1 : 0 }
        for s in sessions {
            if best[s.agent] == nil { order.append(s.agent) }
            if rank(s.state) >= rank(best[s.agent] ?? .done) { best[s.agent] = s.state }
        }
        return order.map { Buddy(agent: $0, state: best[$0] ?? .done) }
    }
    var body: some View {
        let buddies = Self.buddies(sessions, subagents: subagents)
        VStack(spacing: 1) {
            Group {
                if doc {
                    HStack(spacing: size * 0.6) {
                        ForEach(Array(buddies.enumerated()), id: \.offset) { i, b in Firefly(state: b.state, size: size, t: 0.3, phase: Double(i)) }
                    }
                } else {
                    LumiLayers(buddies: buddies, size: size, music: music, sneak: sneak)
                }
            }
                .frame(width: max(size * 4.6, CGFloat(buddies.count) * size * 2.2), height: size * 2.2)
            if showLogos {
                HStack(spacing: size * 0.8) { ForEach(buddies.filter { $0.parent == nil }, id: \.agent) { b in AgentLogo(agent: b.agent, size: size * 0.9) } }
            }
        }
        .help((sessions.map { "\($0.name) · \($0.project)" } + subagents.map { "  ↳ " + ($0.kind.isEmpty ? "Sous-agent" : $0.kind) + ($0.title.isEmpty ? "" : " · " + $0.title) })
            .joined(separator: "\n"))
    }
}

/// Little walking buddies (one per agent) drawn with CALayers and repeating CAAnimations: no per-frame work in the app (≈ 0 % CPU).
/// `agent` is the key (a mini buddy's is "parent#id"); `parent`: set for a sub-agent's mini buddy.
struct Buddy: Equatable { let agent: String; let state: AgentState; var parent: String? = nil; var title = "" }

struct LumiLayers: NSViewRepresentable {
    let buddies: [Buddy]
    let size: CGFloat
    var music = false                     // they dance now and then while music plays (and wear headphones)
    var world: BuddyWorld? = nil          // open island: a shared little world with props
    var sneak: BuddySneak? = nil          // closed island: where the notch and the right ear are
    var closing = false                   // open island closing: the buddies are squeezed in with it
    var arranging = false                 // open island: the user is moving the scenery around
    var openInventory: (() -> Void)? = nil  // a click on a piece of furniture
    func makeNSView(context: Context) -> LumiHost { LumiHost() }
    func updateNSView(_ v: LumiHost, context: Context) {
        v.music = music; v.world = world; v.sneak = sneak; v.closing = closing; v.arranging = arranging; v.openInventory = openInventory; v.set(buddies, size)
    }
}

final class LumiHost: NSView {
    /// Buddy proportions, in units of its size: a big round body (room for a face and AirPods) on short legs.
    static let bodyW: CGFloat = 1.32, bodyH: CGFloat = 1.14, legL: CGFloat = 0.32
    var music = false { didSet { if music != oldValue { rebuild() } } }
    var world: BuddyWorld? { didSet { if world != oldValue { rebuild() } } }
    var sneak: BuddySneak? { didSet { if sneak != oldValue { rebuild() } } }
    var closing = false {
        didSet {
            if closing && !oldValue { pendingLayout?.cancel(); squeeze() }
            // Reopened before the closing was over: the island is still here, its buddies walk again.
            // (Closed for good, it has left the window by then and stays put.)
            if !closing && oldValue {
                DispatchQueue.main.async { [weak self] in
                    guard let self, self.world != nil, self.window != nil, !self.closing else { return }
                    self.rebuild()
                }
            }
        }
    }
    var buddyLayers: [String: CALayer] = [:]
    /// The closed island's row, read when the open island appears (one world: same spots).
    static weak var closedHost: LumiHost?
    /// The open island's world. While it is open (not closing) it owns the shared spots: the closed row,
    /// hidden but still alive, must not move them.
    static weak var openHost: LumiHost?
    static var openShown: Bool { openHost.map { $0.window != nil && !$0.closing } ?? false }

    /// Saves where each buddy actually is on screen right now (mid-walk, mid-tunnel…).
    func snapshot() {
        for (key, l) in buddyLayers where l.superlayer != nil {
            // Never drawn yet (rebuilt again at once): no presentation, and its model position may already be
            // where a walk is taking it. It is where it was built.
            let x = l.presentation()?.position.x ?? builtX[key] ?? l.position.x
            worldX[key] = x
            if let wd = world { Self.closedX[key] = x - wd.entry }
        }
    }
    // World mode state, kept across rebuilds (keyed by agent).
    // The closed island's row is recreated each time the island closes: its spots live on (shared), so the
    // buddies are where they were, and the open island's world starts from them.
    static var closedX: [String: CGFloat] = [:]
    static var closedLane: [String: Int] = [:]
    private var ownX: [String: CGFloat] = [:]
    private var ownLane: [String: Int] = [:]
    var worldX: [String: CGFloat] {
        get { sneak != nil ? Self.closedX : ownX }
        set { if sneak != nil { if !Self.openShown { Self.closedX = newValue } } else { ownX = newValue } }
    }
    var worldLane: [String: Int] {
        get { sneak != nil ? Self.closedLane : ownLane }
        set {
            if sneak != nil { if !Self.openShown { Self.closedLane = newValue } } else { ownLane = newValue }
            if world != nil { Self.closedLane = Self.closedLane.merging(newValue) { $1 } }
        }
    }
    var actors: [String: Actor] = [:]
    var props: [String: Prop] = [:]
    var ballX: CGFloat?
    var pendingLayout: DispatchWorkItem?
    /// The closing's pushes (and which way each buddy faces), so a rebuild while closing carries them on.
    var squeezes: [String: (push: CAKeyframeAnimation?, face: CGFloat)] = [:]
    var squeezeStart: CFTimeInterval = 0
    var builtSize = CGSize.zero              // bounds the buddies were last laid out in
    var builtX: [String: CGFloat] = [:]      // where each buddy was put when built
    /// Arranging the scenery (see BuddyScenery): props can be dragged; their outlines show.
    var arranging = false { didSet { if arranging != oldValue { showOutlines(); window?.invalidateCursorRects(for: self) } } }
    var outlines: [CALayer] = []
    var openInventory: (() -> Void)? { didSet { if (openInventory == nil) != (oldValue == nil) { window?.invalidateCursorRects(for: self) } } }
    var dragging: (name: String, grab: CGFloat)?
    var sceneryZones: [ClosedRange<CGFloat>] = []
    private var sceneryObserver: Any?
    private var placedObserver: Any?
    private var previewObserver: Any?
    /// Together (see BuddyTogether): when each buddy's current behaviour ends, and until when one is taken
    /// by another for something they do together.
    var busyUntil: [String: CFTimeInterval] = [:]
    var engagedUntil: [String: CFTimeInterval] = [:]
    var generation = 0
    /// Demo (debug command "buddydemo"): every behaviour in turn, each named under the buddy.
    static var demoUntil = Date.distantPast
    static var demoStart = Date.distantPast
    var demoSteps: [ObjectIdentifier: Int] = [:]
    static let demoNote = Notification.Name("buddyDemo")
    private var demoObserver: Any?
    var current: [Buddy] = []
    var size: CGFloat = 11
    override init(frame: NSRect) {
        super.init(frame: frame); wantsLayer = true; layer?.masksToBounds = false
        demoObserver = NotificationCenter.default.addObserver(forName: Self.demoNote, object: nil, queue: .main) { [weak self] _ in
            self?.demoSteps = [:]
        }
        sceneryObserver = NotificationCenter.default.addObserver(forName: Self.sceneryReset, object: nil, queue: .main) { [weak self] _ in
            guard let self, self.world != nil else { return }
            self.ballX = nil; self.rebuild()
        }
        // Put out or away from the inventory: drawn again (the buddies stay where they are).
        placedObserver = NotificationCenter.default.addObserver(forName: Self.sceneryChanged, object: nil, queue: .main) { [weak self] _ in
            guard let self, self.world != nil else { return }
            if !Self.placed.contains("ball") { self.ballX = nil }
            self.rebuild()
        }
        previewObserver = NotificationCenter.default.addObserver(forName: Self.previewNote, object: nil, queue: .main) { [weak self] n in
            guard let self, self.window != nil, let id = n.object as? String else { return }
            self.preview(id)
        }
    }
    required init?(coder: NSCoder) { nil }
    override var isFlipped: Bool { true }
    // The open island's world spans its whole top band: let clicks through (but the props, while arranging).
    override func hitTest(_ point: NSPoint) -> NSView? {
        guard world != nil else { return super.hitTest(point) }
        // A piece of furniture takes the click (to move it, or to open the inventory); the rest goes through.
        guard arranging || openInventory != nil else { return nil }
        return propAt(convert(point, from: superview)) != nil ? self : nil
    }

    func set(_ buddies: [Buddy], _ size: CGFloat) {
        guard buddies != current || size != self.size else { return }
        // Sub-agents done: a little sparkle where their mini buddy was.
        let gone = current.filter { $0.parent != nil && !buddies.contains($0) }.compactMap { b in
            buddyLayers[b.agent].map { ($0.presentation()?.position ?? $0.position, b.agent) }
        }
        current = buddies; self.size = size
        rebuild()
        for (p, key) in gone {
            float("✦", at: CGPoint(x: p.x, y: p.y - size * 0.3), color: NSColor(red: 1, green: 0.9, blue: 0.45, alpha: 1))
            worldX[key] = nil; Self.closedX[key] = nil
        }
    }
    override func layout() {
        super.layout()
        guard world != nil else { rebuild(); return }
        guard !closing else { return }        // closing: the squeeze has set where each buddy ends up, keep it
        // Just opened, nothing drawn yet: draw now (the closed row's buddies are already fading out).
        if buddyLayers.isEmpty, !current.isEmpty { pendingLayout?.cancel(); rebuild(); return }
        guard bounds.size != builtSize else { return }   // same world: a rebuild would only cut what they are doing
        // The open island is still resizing: rebuild the world once it settles, not on every frame.
        pendingLayout?.cancel()
        let w = DispatchWorkItem { [weak self] in self?.rebuild() }
        pendingLayout = w
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12, execute: w)
    }
    // Core Animation drops animations when the view leaves the window (island opened / closed): restart them.
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window == nil {
            // Gone (the island opened or closed): its buddies stop here. They must not walk on and move the
            // spots the other island's buddies start from.
            pendingLayout?.cancel(); generation += 1
            NotificationCenter.default.removeObserver(self)
            return
        }
        if world != nil, window != nil, ownX.isEmpty { Self.closedHost?.snapshot() }   // just opened
        if world != nil { Self.openHost = self }
        rebuild()
        NotificationCenter.default.removeObserver(self)
        if let w = window {
            NotificationCenter.default.addObserver(self, selector: #selector(occlusionChanged),
                                                   name: NSWindow.didChangeOcclusionStateNotification, object: w)
        }
    }
    @objc private func occlusionChanged() { if window?.occlusionState.contains(.visible) == true { rebuild() } }

    /// Each AI has its own colour; the state shows in how it moves and in a small badge.
    static func color(_ agent: String) -> NSColor {
        switch agent {
        case "claude": return NSColor(red: 0.85, green: 0.47, blue: 0.34, alpha: 1)   // terracotta
        case "copilot": return NSColor(red: 0.62, green: 0.5, blue: 1, alpha: 1)      // violet
        case "codex": return NSColor(red: 0.9, green: 0.92, blue: 0.95, alpha: 1)     // white
        case "cursor": return NSColor(red: 0.35, green: 0.7, blue: 1, alpha: 1)       // blue
        case "antigravity": return NSColor(red: 0.4, green: 0.85, blue: 0.75, alpha: 1)  // teal
        default: return NSColor(red: 1, green: 0.85, blue: 0.4, alpha: 1)
        }
    }

    func rebuild() {
        guard let root = layer else { return }
        // Not laid out yet: every spot would be clamped to the edge (and saved there). layout() rebuilds it.
        guard bounds.width >= 1 else { return }
        // Closing: the squeeze already saved where each buddy ends up; they just stand there.
        let frozen = world != nil && closing
        if !frozen { snapshot() }             // carry on from where they really are, not where they were heading
        if sneak != nil { Self.closedHost = self }
        root.sublayers?.forEach { $0.removeFromSuperlayer() }
        generation += 1                       // pending behaviours of the old layers stop
        if world != nil, bounds.width < 100 { return }     // not laid out yet: spots would be wrong
        actors = [:]; buddyLayers = [:]; builtSize = bounds.size
        busyUntil = [:]; engagedUntil = engagedUntil.filter { $0.key.hasPrefix("visit:") }   // old actors' plans are gone
        root.mask = nil
        outlines = []
        if world != nil { buildWorld(root); if arranging { showOutlines() }; window?.invalidateCursorRects(for: self) } else if let sn = sneak { root.mask = notchMask(sn.notch, from: -40, to: sn.ear.upperBound + 40) }
        let waiting = current.contains { $0.state == .attention }
        let slot = bounds.width / CGFloat(max(1, current.count))
        let now = CACurrentMediaTime()
        for (i, b) in current.enumerated() {
            let st = b.state
            let phase = Double(i) * 0.23
            let out = st == .attention
            let k: CGFloat = out ? 1.15 : (waiting ? 0.9 : 1)
            let mini: CGFloat = b.parent != nil ? 0.6 : 1      // a sub-agent: a small one
            let bw = size * Self.bodyW * k * mini, bh = size * Self.bodyH * k * mini, leg = size * Self.legL * k * mini
            let fw = size * Self.bodyW * k, fh = size * (Self.bodyH + Self.legL) * k
            let c = Self.color(b.parent ?? b.agent)

            // Little buddy: round body, two eyes, two legs. Flipped coordinates (y down).
            // A mini one keeps a full-size frame (same lanes and ground), drawn small at its bottom.
            let buddy = CALayer()
            buddy.bounds = CGRect(x: 0, y: 0, width: fw, height: fh)
            let fig = b.parent == nil ? buddy : CALayer()
            if fig !== buddy {
                fig.frame = CGRect(x: (fw - bw) / 2, y: fh - bh - leg, width: bw, height: bh + leg)
                buddy.addSublayer(fig)
            }
            let home = slot * (CGFloat(i) + 0.5)
            buddy.position = CGPoint(x: home, y: bounds.midY)
            buddy.opacity = waiting && !out ? 0.55 : 1
            // Two depth lanes (back: smaller, dimmer, behind): they pass in front of / behind each other.
            // A new buddy starts in front, where the launch animation lands.
            // A new mini buddy pops out of its parent (same spot, same lane).
            let born = b.parent != nil && worldX[b.agent] == nil
            if born, let p = b.parent, let px = builtX[p] { worldX[b.agent] = px; worldLane[b.agent] = worldLane[p] }
            let lane = worldLane[b.agent] ?? (world != nil ? Self.closedLane[b.agent] ?? 1 : 1)
            worldLane[b.agent] = lane
            let ls = laneScale(lane)
            buddy.transform = CATransform3DMakeScale(ls, ls, 1)
            buddy.zPosition = lane == 1 ? 2 : 0
            let range = max(0, slot - bw * 1.3) / 2
            let roam = (bw * 0.7)...max(bw * 0.7, bounds.width - bw * 0.7)
            var x: CGFloat
            if let wd = world {
                // One position, open or closed: opening moves nobody.
                _ = wd
                x = worldX[b.agent] ?? entrySpot(i)
            } else if let saved = worldX[b.agent] {
                // Past the row (under the notch, or pushed into the right ear as the island closed): stays there,
                // walks back later.
                // (Only a working one walks: a resting one is not left hidden under the notch.)
                if let sn = sneak, saved > roam.upperBound, st == .working || saved > sn.notch.upperBound { x = saved }
                else { x = min(max(saved, roam.lowerBound), roam.upperBound) }
            } else { x = home - range }
            buddy.position = CGPoint(x: x, y: laneY(lane))
            builtX[b.agent] = x
            if lane == 0 { buddy.opacity *= 0.85 }
            if frozen, let sq = squeezes[b.agent] {
                // Rebuilt mid-closing: same way it faced, and the push goes on from where it was (no jump to its end).
                buddy.transform = CATransform3DMakeScale(sq.face * ls, ls, 1)
                if let p = sq.push?.copy() as? CAKeyframeAnimation {
                    p.beginTime = squeezeStart; p.fillMode = .backwards
                    buddy.add(p, forKey: "squeeze")
                }
            }

            func legLayer(_ x: CGFloat) -> CALayer {
                let l = CALayer()
                l.backgroundColor = NSColor.white.cgColor          // bright legs: visible on the black notch
                l.cornerRadius = bw * 0.085
                l.anchorPoint = CGPoint(x: 0.5, y: 0)          // swing from the hip
                l.bounds = CGRect(x: 0, y: 0, width: bw * 0.17, height: leg + bw * 0.1)
                l.position = CGPoint(x: x, y: bh - bw * 0.1)
                return l
            }
            let left = legLayer(bw * 0.36), right = legLayer(bw * 0.64)
            fig.addSublayer(left); fig.addSublayer(right)

            let body = CALayer()
            body.anchorPoint = CGPoint(x: 0.5, y: 1)     // squash, stretch and tilt keep it standing on its legs
            body.frame = CGRect(x: 0, y: 0, width: bw, height: bh)
            body.backgroundColor = c.cgColor
            body.cornerRadius = bw * 0.46
            // Soft shading: lit from above, a little darker underneath (gives it volume).
            let shade = CAGradientLayer()
            shade.frame = CGRect(x: 0, y: 0, width: bw, height: bh)
            shade.cornerRadius = bw * 0.46
            shade.colors = [NSColor.white.withAlphaComponent(0.28), NSColor.white.withAlphaComponent(0),
                            NSColor.black.withAlphaComponent(0), NSColor.black.withAlphaComponent(0.16)].map { $0.cgColor }
            shade.locations = [0, 0.4, 0.6, 1]
            body.addSublayer(shade)
            fig.addSublayer(body)
            if b.parent != nil { antenna(on: body, bw: bw, bh: bh) }

            let eyeW = bw * 0.13, eyeH = bh * (st == .done ? 0.06 : 0.22)
            var eyes: [CALayer] = []
            for ex in (st == .working ? [0.5, 0.78] : [0.33, 0.67]) {
                let e = CALayer()
                e.backgroundColor = NSColor.black.withAlphaComponent(0.85).cgColor
                e.cornerRadius = eyeW / 2
                e.bounds = CGRect(x: 0, y: 0, width: eyeW, height: eyeH)
                e.position = CGPoint(x: bw * CGFloat(ex), y: bh * 0.42)
                body.addSublayer(e); eyes.append(e)
            }
            // Cheeks: cute.
            for cx in [0.2, 0.8] {
                let ch = CALayer()
                ch.backgroundColor = NSColor.systemPink.withAlphaComponent(0.45).cgColor
                ch.bounds = CGRect(x: 0, y: 0, width: bw * 0.14, height: bw * 0.08)
                ch.cornerRadius = bw * 0.04
                ch.position = CGPoint(x: bw * CGFloat(cx), y: bh * 0.62)
                body.addSublayer(ch)
            }
            dressUp(body: body, agent: b.agent, bw: bw, bh: bh)     // level accessories (BuddyXP)
            if music { headphones(on: body, bw: bw, bh: bh) }
            // State badge: orange "!" when it needs you, green check when done.
            if st != .working {
                let badge = CATextLayer()
                badge.string = st == .attention ? "!" : "✓"
                badge.font = NSFont.systemFont(ofSize: 0, weight: .black)
                badge.fontSize = size * 0.55
                badge.alignmentMode = .center
                badge.foregroundColor = NSColor.white.cgColor
                badge.backgroundColor = (st == .attention ? NSColor.systemOrange : NSColor.systemGreen).cgColor
                badge.contentsScale = NSScreen.main?.backingScaleFactor ?? 2
                let bs = size * 0.62
                badge.bounds = CGRect(x: 0, y: 0, width: bs, height: bs)
                badge.cornerRadius = bs / 2
                badge.position = CGPoint(x: bw * 0.95, y: bh * 0.05)
                buddy.addSublayer(badge)
            }
            root.addSublayer(buddy)
            buddyLayers[b.agent] = buddy
            if born {
                fig.add(keys("transform.scale", [0.1, 1.35, 0.9, 1], nil, 0.45), forKey: "pop")
                fig.add(keys("position.y", [0, -size * 0.6, 0], nil, 0.45, additive: true), forKey: "popUp")
            }

            // Blink every few seconds.
            if st != .done {
                let blink = CAKeyframeAnimation(keyPath: "transform.scale.y")
                blink.values = [1, 1, 0.1, 1]; blink.keyTimes = [0, 0.92, 0.96, 1]
                blink.duration = 3.4 + phase; blink.repeatCount = .infinity
                eyes.forEach { $0.add(blink, forKey: "blink") }
            }

            switch st {
            case .working:
                if frozen { break }
                // A little life of its own: walks to random spots, looks around, hops, sits, stretches…
                let gen = generation
                if let wd = world {
                    let actor = Actor(key: b.agent, buddy: buddy, body: body, eyes: eyes, legs: [left, right],
                                      lo: 16, hi: bounds.width - 16, size: size, bw: bw, bh: bh, leg: leg)
                    actors[b.agent] = actor
                    // Under the notch (it was in the tunnel): walks out at once, to the nearer side.
                    var wait = 0.4 + phase * 3
                    if wd.notch.contains(x) {
                        let out = x - wd.notch.lowerBound < wd.notch.upperBound - x ? wd.notch.lowerBound - bw : wd.notch.upperBound + bw
                        wait = walk(actor, to: out) + 0.2
                    }
                    DispatchQueue.main.asyncAfter(deadline: .now() + wait) { [weak self] in self?.live(actor, gen) }
                } else {
                    // The whole row is theirs: they cross and pass each other.
                    let actor = Actor(key: b.agent, buddy: buddy, body: body, eyes: eyes, legs: [left, right],
                                      lo: roam.lowerBound, hi: roam.upperBound, size: size, bw: bw, bh: bh, leg: leg)
                    actors[b.agent] = actor
                    var wait = 0.5 + phase * 3
                    if let sn = sneak, x > roam.upperBound, x < sn.notch.upperBound {
                        // Under the notch (it was in the tunnel): comes back to the row now.
                        wait = walk(actor, to: roam.upperBound - .random(in: 0...bw)) + 0.2
                    }
                    DispatchQueue.main.asyncAfter(deadline: .now() + wait) { [weak self] in self?.live(actor, gen) }
                }
            case .attention:
                // Jumps to get your attention.
                let jump = CAKeyframeAnimation(keyPath: "position.y")
                jump.values = [0, -size * 0.45, 0, 0]; jump.keyTimes = [0, 0.18, 0.36, 1]
                jump.isAdditive = true
                jump.duration = 0.9; jump.repeatCount = .infinity
                buddy.add(jump, forKey: "jump")
            case .done:
                // Resting, happy: gentle breathing.
                let breathe = CABasicAnimation(keyPath: "transform.scale")
                breathe.fromValue = 1; breathe.toValue = 1.05
                breathe.duration = 1.6; breathe.autoreverses = true; breathe.repeatCount = .infinity
                body.add(breathe, forKey: "breathe")
                // Dozing: little z's float up.
                for z in 0..<2 {
                    let t = CATextLayer()
                    t.string = "z"; t.fontSize = size * 0.55; t.font = NSFont.systemFont(ofSize: 0, weight: .heavy)
                    t.foregroundColor = NSColor.white.withAlphaComponent(0.85).cgColor
                    t.contentsScale = NSScreen.main?.backingScaleFactor ?? 2
                    t.alignmentMode = .center
                    t.bounds = CGRect(x: 0, y: 0, width: size * 0.6, height: size * 0.7)
                    t.position = CGPoint(x: bw * 0.85, y: 0)
                    t.opacity = 0
                    buddy.addSublayer(t)
                    let rise = CAKeyframeAnimation(keyPath: "position")
                    rise.values = [CGPoint(x: bw * 0.8, y: bh * 0.1), CGPoint(x: bw * 1.1, y: -bh * 0.4), CGPoint(x: bw * 0.95, y: -bh * 0.9)].map { NSValue(point: $0) }
                    let fade = CAKeyframeAnimation(keyPath: "opacity")
                    fade.values = [0, 1, 0]; fade.keyTimes = [0, 0.3, 1]
                    let grow = CABasicAnimation(keyPath: "transform.scale"); grow.fromValue = 0.6; grow.toValue = 1.1
                    let g = CAAnimationGroup(); g.animations = [rise, fade, grow]
                    g.duration = 2.4; g.repeatCount = .infinity; g.beginTime = now + Double(z) * 1.2 + phase
                    t.add(g, forKey: "z")
                }
            }
        }
    }
}

extension LumiHost {
    // MARK: Life

    /// One working buddy and what its behaviours move.
    struct Actor {
        let key: String
        let buddy: CALayer, body: CALayer, eyes: [CALayer], legs: [CALayer]
        let lo: CGFloat, hi: CGFloat           // where it may walk (its slot)
        let size: CGFloat, bw: CGFloat, bh: CGFloat, leg: CGFloat
    }

    /// Picks the next thing to do, does it, then picks again after a short pause. Behaviours are one-shot
    /// Core Animation animations: nothing runs per frame in the app.
    func live(_ a: Actor, _ gen: Int) {
        guard gen == generation, !closing, a.buddy.superlayer != nil else { return }
        // Taken by another buddy (they are doing something together): picks up again once it is over.
        if let e = engagedUntil[a.key], e > CACurrentMediaTime() {
            DispatchQueue.main.asyncAfter(deadline: .now() + e - CACurrentMediaTime() + .random(in: 0.3...0.8)) { [weak self] in
                self?.live(a, gen)
            }
            return
        }
        var options: [(Double, (Actor) -> Double)] = [
            (46, walk), (12, lookAround), (9, hop), (8, sit), (6, stretch), (5, yawn), (4, spin), (2, trip),
        ]
        if music { options.append((30, dance)) }
        if world != nil { options += [(26, useProp), (6, tunnel)] }
        options.append((world != nil ? 7 : 10, changeLane))
        if sneak != nil, world == nil, !actors.values.contains(where: { $0.buddy.opacity < 0.6 }) { options.append((4, sneakOut)) }
        if Date() >= Self.demoUntil, let busy = together(a, gen) {
            busyUntil[a.key] = CACurrentMediaTime() + busy
            DispatchQueue.main.asyncAfter(deadline: .now() + busy + .random(in: 0.4...1.2)) { [weak self] in self?.live(a, gen) }
            return
        }
        if Date() < Self.demoUntil {
            let compact: [(String, (Actor) -> Double)] = world != nil ? [] : (sneak == nil ? [] : [("Se faufiler", sneakOut)]) + [("Changer de voie", changeLane)]
            let list: [(String, (Actor) -> Double)] = compact + [("Marcher", walk), ("Regarder", lookAround), ("Sautiller", hop),
                ("S'asseoir", sit), ("S'étirer", stretch), ("Bâiller", yawn), ("Pirouette", spin), ("Trébucher", trip),
                ("Danser", dance)] + (world == nil ? [] : soloActions().map { _, act in
                    (act.name, { (b: Actor) in self.useProp(b, act.id) }) } + [("Changer de voie", changeLane), ("Tunnel", tunnel)])
            let id = ObjectIdentifier(a.buddy)
            let n = demoSteps[id] ?? 0
            if n < list.count {
                demoSteps[id] = n + 1
                let busy = list[n].1(a)
                label(list[n].0, under: a, for: busy)
                DispatchQueue.main.asyncAfter(deadline: .now() + busy + 0.9) { [weak self] in self?.live(a, gen) }
                return
            }
        }
        var r = Double.random(in: 0..<options.reduce(0) { $0 + $1.0 })
        var act = options[0].1
        for o in options { if r < o.0 { act = o.1; break }; r -= o.0 }
        let busy = act(a)
        busyUntil[a.key] = CACurrentMediaTime() + busy
        DispatchQueue.main.asyncAfter(deadline: .now() + busy + .random(in: 0.25...1.1)) { [weak self] in
            self?.live(a, gen)
        }
    }

    /// Demo caption under the buddy (on the root layer, so it isn't mirrored when the buddy turns).
    func label(_ text: String, under a: Actor, for d: Double) {
        guard let root = layer else { return }
        let t = CATextLayer()
        t.string = text
        t.font = NSFont.systemFont(ofSize: 0, weight: .bold); t.fontSize = a.size * 0.85
        t.foregroundColor = NSColor.white.cgColor
        t.alignmentMode = .center
        t.contentsScale = NSScreen.main?.backingScaleFactor ?? 2
        t.bounds = CGRect(x: 0, y: 0, width: a.size * 9, height: a.size * 1.2)
        t.position = CGPoint(x: a.buddy.position.x, y: a.buddy.position.y + a.bh + a.leg * 0.6 + a.size * 0.9)
        root.addSublayer(t)
        DispatchQueue.main.asyncAfter(deadline: .now() + d + 0.6) { t.removeFromSuperlayer() }
    }

    func set(_ l: CALayer, _ body: () -> Void) {
        CATransaction.begin(); CATransaction.setDisableActions(true); body(); CATransaction.commit()
    }
    func face(_ a: Actor, _ dir: CGFloat) {
        let k = abs(a.buddy.transform.m22)          // keep the lane's scale
        set(a.buddy) { a.buddy.transform = CATransform3DMakeScale(dir * k, k, 1) }
    }
    func dir(_ a: Actor) -> CGFloat { a.buddy.transform.m11 < 0 ? -1 : 1 }

    func keys(_ path: String, _ values: [Any], _ times: [NSNumber]? = nil, _ d: Double, additive: Bool = false) -> CAKeyframeAnimation {
        let k = CAKeyframeAnimation(keyPath: path)
        k.values = values; k.keyTimes = times; k.duration = d; k.isAdditive = additive
        k.timingFunctions = nil; k.calculationMode = .cubic
        return k
    }

    /// Walks to a random spot of its slot, legs swinging, body bobbing.
    func walk(_ a: Actor) -> Double { walk(a, to: nil) }
    func walk(_ a: Actor, to target: CGFloat?, speed: CGFloat = 1) -> Double {
        let from = a.buddy.position.x
        var to = target ?? CGFloat.random(in: a.lo...max(a.lo, a.hi))
        if let wd = world, target == nil {
            // Short strolls on its own side; the notch is crossed on purpose (tunnel).
            let lo = from < wd.notch.lowerBound ? a.lo : wd.notch.upperBound + 14
            let hi = from < wd.notch.lowerBound ? wd.notch.lowerBound - 14 : a.hi
            let a1 = max(lo, from - 90), b1 = max(a1, min(hi, from + 90))
            to = CGFloat.random(in: a1...b1)
        }
        if target == nil, world == nil, abs(to - from) < a.size { to = from > (a.lo + a.hi) / 2 ? a.lo : a.hi }
        worldX[a.key] = to
        if let wd = world, !closing { Self.closedX[a.key] = to - wd.entry }     // same spot on screen once it closes
        let dist = abs(to - from)
        guard dist > 1 else { return lookAround(a) }
        let d = Double(dist / (a.size * 0.9 * speed)) * 0.85 + 0.3
        face(a, to > from ? 1 : -1)
        set(a.buddy) { a.buddy.position.x = to }
        let w = CABasicAnimation(keyPath: "position.x")
        w.fromValue = from; w.toValue = to; w.duration = d
        w.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        a.buddy.add(w, forKey: "walk")
        // Whole steps only, so legs and bounce end at rest exactly when it stops (no snap).
        let steps = max(1, (d / (0.22 / Double(speed.squareRoot()) * 2)).rounded())
        let stepT = d / steps / 2
        for (n, l) in a.legs.enumerated() {
            // From rest and back to rest each step, legs opposite.
            let sw = CAKeyframeAnimation(keyPath: "transform.rotation.z")
            let s = n == 0 ? 0.45 : -0.45
            sw.values = [0, s, 0, -s, 0]
            sw.duration = stepT * 2; sw.repeatCount = Float(steps)
            sw.timingFunctions = Array(repeating: CAMediaTimingFunction(name: .easeInEaseOut), count: 4)
            l.add(sw, forKey: "step")
        }
        let bob = CABasicAnimation(keyPath: "position.y")
        bob.fromValue = 0; bob.toValue = -a.size * 0.07; bob.isAdditive = true   // from 0: additive on the model value
        bob.duration = stepT / 2; bob.autoreverses = true; bob.repeatCount = Float(steps * 2)
        a.buddy.add(bob, forKey: "bob")               // the whole buddy bounces: legs keep their length
        return d
    }

    /// Stops, looks back over its shoulder, sometimes turns around.
    func lookAround(_ a: Actor) -> Double {
        let back = -a.bw * 0.2
        let look = keys("position.x", [0, back, back, a.bw * 0.04, a.bw * 0.04, 0], [0, 0.15, 0.45, 0.6, 0.9, 1], 1.8, additive: true)
        a.eyes.forEach { $0.add(look, forKey: "look") }
        if Bool.random() {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.7) { [weak self] in
                guard let self else { return }
                self.face(a, -self.dir(a))
            }
        }
        return 1.8
    }

    /// One or two happy hops, squashing on landing.
    func hop(_ a: Actor) -> Double {
        let h = a.size * 0.5
        let double = Bool.random()
        let d = double ? 1.0 : 0.6
        let ys: [Any] = double ? [0, -h, 0, -h * 0.6, 0, 0] : [0, -h, 0, 0]
        let ts: [NSNumber] = double ? [0, 0.22, 0.45, 0.62, 0.8, 1] : [0, 0.4, 0.8, 1]
        a.buddy.add(keys("position.y", ys, ts, d, additive: true), forKey: "hop")
        let sq: [Any] = double ? [1, 1.12, 0.8, 1.08, 0.85, 1] : [1, 1.12, 0.8, 1]
        a.body.add(keys("transform.scale.y", sq, ts, d), forKey: "squash")
        a.legs.forEach { $0.add(keys("transform.rotation.z", [0, 0.35, 0, 0], [0, 0.3, 0.7, 1], d), forKey: "tuck") }
        return d
    }

    /// Sits down a moment, legs stretched out in front.
    func sit(_ a: Actor) -> Double {
        let d = 3.2, ts: [NSNumber] = [0, 0.12, 0.86, 1]
        let down = a.leg * 0.55
        a.body.add(keys("position.y", [0, down, down, 0], ts, d, additive: true), forKey: "sit")
        a.legs.forEach {
            $0.add(keys("position.y", [0, down, down, 0], ts, d, additive: true), forKey: "sit")
            $0.add(keys("transform.rotation.z", [0, -1.35, -1.35, 0], ts, d), forKey: "sitLegs")
        }
        // A slow blink while resting.
        a.eyes.forEach { $0.add(keys("transform.scale.y", [1, 1, 0.15, 1, 1], [0, 0.4, 0.5, 0.6, 1], d), forKey: "rest") }
        return d
    }

    func stretch(_ a: Actor) -> Double {
        let d = 1.5, ts: [NSNumber] = [0, 0.35, 0.65, 0.82, 1]
        a.body.add(keys("transform.scale.y", [1, 1.24, 1.24, 0.9, 1], ts, d), forKey: "stretchY")
        a.body.add(keys("transform.scale.x", [1, 0.88, 0.88, 1.08, 1], ts, d), forKey: "stretchX")
        a.eyes.forEach { $0.add(keys("transform.scale.y", [1, 0.2, 0.2, 1, 1], ts, d), forKey: "squint") }
        return d
    }

    /// Sleepy: eyes droop slowly, body sags, then it shakes it off.
    func yawn(_ a: Actor) -> Double {
        let d = 2.2, ts: [NSNumber] = [0, 0.3, 0.7, 0.8, 0.9, 1]
        a.eyes.forEach { $0.add(keys("transform.scale.y", [1, 0.25, 0.15, 1, 1, 1], ts, d), forKey: "yawn") }
        a.body.add(keys("transform.scale.y", [1, 1.06, 1.08, 0.94, 1, 1], ts, d), forKey: "yawnBody")
        a.body.add(keys("transform.rotation.z", [0, 0, 0, 0.12, -0.12, 0], ts, d), forKey: "shake")
        return d
    }

    /// A jump with a full turn in the air.
    func spin(_ a: Actor) -> Double {
        let d = 0.8
        a.buddy.add(keys("position.y", [0, -a.size * 0.7, 0], [0, 0.45, 1], d, additive: true), forKey: "spinJump")
        let r = CABasicAnimation(keyPath: "transform.rotation.z")
        r.fromValue = 0; r.toValue = -dir(a) * 2 * .pi; r.duration = d * 0.8; r.beginTime = CACurrentMediaTime() + d * 0.08
        r.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        a.buddy.add(r, forKey: "spin")
        return d
    }

    /// Trips over, lies there a beat, gets back up.
    func trip(_ a: Actor) -> Double {
        let d = 2.0, ts: [NSNumber] = [0, 0.14, 0.7, 1]
        let fall = dir(a) * 1.45
        a.buddy.add(keys("transform.rotation.z", [0, fall, fall, 0], ts, d), forKey: "trip")
        a.buddy.add(keys("position.y", [0, a.bh * 0.25, a.bh * 0.25, 0], ts, d, additive: true), forKey: "tripDown")
        a.eyes.forEach { $0.add(keys("transform.scale.y", [1, 0.15, 0.15, 1], ts, d), forKey: "ouch") }
        return d
    }

    /// Music on: sways and bobs to the beat, turning around halfway.
    func dance(_ a: Actor) -> Double {
        let beat = 0.42, d = beat * 6
        let sway = keys("transform.rotation.z", [0, 0.28, 0, -0.28, 0], nil, beat * 2)
        sway.repeatCount = 3
        a.body.add(sway, forKey: "dance")
        let bob = CABasicAnimation(keyPath: "position.y")
        bob.fromValue = 0; bob.toValue = -a.size * 0.22; bob.isAdditive = true   // from 0: additive on the model value
        bob.duration = beat / 2; bob.autoreverses = true; bob.repeatCount = 6
        bob.timingFunction = CAMediaTimingFunction(name: .easeOut)
        a.buddy.add(bob, forKey: "danceBob")
        a.legs.enumerated().forEach { n, l in
            let k = keys("transform.rotation.z", [0, n == 0 ? 0.5 : -0.5, 0], nil, beat)
            k.repeatCount = 6
            l.add(k, forKey: "danceLegs")
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + d / 2) { [weak self] in
            guard let self else { return }
            self.face(a, -self.dir(a))
        }
        return d
    }
}
/// Open island: the running agents keep walking along its top band, left of the notch. On opening, the
/// row glides from where the closed island showed it (left ear, centred) to its wider spot along the band,
/// same size all along, so the buddies never jump.
struct TopWalkers: View {
    @ObservedObject var m: IslandModel
    var body: some View {
        let buddies = LumiRow.buddies(m.sessions, subagents: m.subagents)
        if !buddies.isEmpty || m.showInventory {          // the inventory shows the scenery even with nobody at work
            GeometryReader { g in
                let size: CGFloat = 13                                    // the closed island's buddy size
                let rowW = max(size * 4.6, CGFloat(buddies.count) * size * 2.2)
                // Closed island: row centred in the left ear (both islands are centred on the notch).
                let mid = g.size.width / 2
                let closedX = mid - m.notchW / 2 - IslandModel.ear / 2 - rowW / 2
                LumiLayers(buddies: buddies, size: size, music: m.music.playing,
                           world: BuddyWorld(notch: (mid - m.notchW / 2)...(mid + m.notchW / 2), entry: closedX),
                           closing: m.mode != .expanded,   // from the end of the hover until it is gone (or reopened)
                           arranging: m.arrangingScenery,
                           openInventory: {
                               withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) {
                                   m.tab = .home; m.detail = nil; m.showSetup = false; m.showInventory = true
                               }
                           })
                    .frame(width: g.size.width, height: m.notchH)
            }
            .frame(height: m.notchH)
        }
    }
}

extension LumiHost {
    /// A sub-agent's mini buddy: a little antenna with a glowing tip, so it reads as a helper of its parent.
    func antenna(on body: CALayer, bw: CGFloat, bh: CGFloat) {
        let stem = CALayer()
        stem.anchorPoint = CGPoint(x: 0.5, y: 1)
        stem.bounds = CGRect(x: 0, y: 0, width: max(0.6, bw * 0.08), height: bh * 0.45)
        stem.position = CGPoint(x: bw * 0.5, y: bh * 0.06)
        stem.backgroundColor = NSColor.white.withAlphaComponent(0.85).cgColor
        stem.cornerRadius = bw * 0.04
        let tip = CALayer()
        let t = max(1.6, bw * 0.26)
        tip.bounds = CGRect(x: 0, y: 0, width: t, height: t); tip.cornerRadius = t / 2
        tip.position = CGPoint(x: bw * 0.5, y: bh * 0.06 - bh * 0.45)
        tip.backgroundColor = NSColor(red: 1, green: 0.9, blue: 0.45, alpha: 1).cgColor
        let pulse = CABasicAnimation(keyPath: "opacity")
        pulse.fromValue = 0.5; pulse.toValue = 1; pulse.duration = 0.7; pulse.autoreverses = true; pulse.repeatCount = .infinity
        tip.add(pulse, forKey: "pulse")
        body.addSublayer(stem); body.addSublayer(tip)
    }
}
