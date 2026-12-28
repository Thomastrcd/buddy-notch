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
    var size: CGFloat = 11
    var showLogos = false
    /// One buddy per AI in use (Claude, Copilot, Codex, Cursor…); its state is the most urgent of its sessions.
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
        let buddies = Self.buddies(sessions)
        VStack(spacing: 1) {
            Group {
                if doc {
                    HStack(spacing: size * 0.6) {
                        ForEach(Array(buddies.enumerated()), id: \.offset) { i, b in Firefly(state: b.state, size: size, t: 0.3, phase: Double(i)) }
                    }
                } else {
                    LumiLayers(buddies: buddies, size: size)
                }
            }
                .frame(width: max(size * 4.6, CGFloat(buddies.count) * size * 2.2), height: size * 2.2)
            if showLogos {
                HStack(spacing: size * 0.8) { ForEach(buddies, id: \.agent) { b in AgentLogo(agent: b.agent, size: size * 0.9) } }
            }
        }
        .help(sessions.map { "\($0.name) · \($0.project)" }.joined(separator: "\n"))
    }
}

/// Little walking buddies (one per agent) drawn with CALayers and repeating CAAnimations: no per-frame work in the app (≈ 0 % CPU).
struct Buddy: Equatable { let agent: String; let state: AgentState }

struct LumiLayers: NSViewRepresentable {
    let buddies: [Buddy]
    let size: CGFloat
    func makeNSView(context: Context) -> LumiHost { LumiHost() }
    func updateNSView(_ v: LumiHost, context: Context) { v.set(buddies, size) }
}

final class LumiHost: NSView {
    private var current: [Buddy] = []
    private var size: CGFloat = 11
    override init(frame: NSRect) { super.init(frame: frame); wantsLayer = true; layer?.masksToBounds = false }
    required init?(coder: NSCoder) { nil }
    override var isFlipped: Bool { true }

    func set(_ buddies: [Buddy], _ size: CGFloat) {
        guard buddies != current || size != self.size else { return }
        current = buddies; self.size = size
        rebuild()
    }
    override func layout() { super.layout(); rebuild() }
    // Core Animation drops animations when the view leaves the window (island opened / closed): restart them.
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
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

    private func rebuild() {
        guard let root = layer else { return }
        root.sublayers?.forEach { $0.removeFromSuperlayer() }
        let waiting = current.contains { $0.state == .attention }
        let slot = bounds.width / CGFloat(max(1, current.count))
        let now = CACurrentMediaTime()
        for (i, b) in current.enumerated() {
            let st = b.state
            let phase = Double(i) * 0.23
            let out = st == .attention
            let k: CGFloat = out ? 1.15 : (waiting ? 0.9 : 1)
            let bw = size * 1.1 * k, bh = size * 0.95 * k, leg = size * 0.55 * k
            let c = Self.color(b.agent)

            // Little buddy: round body, two eyes, two legs. Flipped coordinates (y down).
            let buddy = CALayer()
            buddy.bounds = CGRect(x: 0, y: 0, width: bw, height: bh + leg)
            let home = slot * (CGFloat(i) + 0.5)
            buddy.position = CGPoint(x: home, y: bounds.midY)
            buddy.opacity = waiting && !out ? 0.55 : 1

            func legLayer(_ x: CGFloat) -> CALayer {
                let l = CALayer()
                l.backgroundColor = NSColor.white.cgColor          // bright legs: visible on the black notch
                l.cornerRadius = bw * 0.11
                l.anchorPoint = CGPoint(x: 0.5, y: 0)          // swing from the hip
                l.bounds = CGRect(x: 0, y: 0, width: bw * 0.22, height: leg + bw * 0.1)
                l.position = CGPoint(x: x, y: bh - bw * 0.1)
                return l
            }
            let left = legLayer(bw * 0.36), right = legLayer(bw * 0.64)
            buddy.addSublayer(left); buddy.addSublayer(right)

            let body = CALayer()
            body.frame = CGRect(x: 0, y: 0, width: bw, height: bh)
            body.backgroundColor = c.cgColor
            body.cornerRadius = bw * 0.46
            buddy.addSublayer(body)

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

            // Blink every few seconds.
            if st != .done {
                let blink = CAKeyframeAnimation(keyPath: "transform.scale.y")
                blink.values = [1, 1, 0.1, 1]; blink.keyTimes = [0, 0.92, 0.96, 1]
                blink.duration = 3.4 + phase; blink.repeatCount = .infinity
                eyes.forEach { $0.add(blink, forKey: "blink") }
            }

            switch st {
            case .working:
                // Walk across its spot, turn around at each end (mirror), legs swing in turn.
                let range = max(0, slot - bw * 1.3) / 2
                let trip = Double(max(range, 1) / (size * 0.9)) + 0.6
                let walk = CAKeyframeAnimation(keyPath: "position.x")
                walk.values = [home - range, home + range, home + range, home - range, home - range]
                walk.keyTimes = [0, 0.46, 0.5, 0.96, 1]
                walk.duration = trip * 2; walk.repeatCount = .infinity
                walk.beginTime = now + phase * 3
                buddy.add(walk, forKey: "walk")
                let turn = CAKeyframeAnimation(keyPath: "transform.scale.x")
                turn.values = [1, 1, -1, -1, 1]; turn.keyTimes = [0, 0.48, 0.48, 0.98, 0.98]
                turn.calculationMode = .discrete
                turn.duration = trip * 2; turn.repeatCount = .infinity
                turn.beginTime = now + phase * 3
                buddy.add(turn, forKey: "turn")
                let stepT = 0.22
                for (n, l) in [left, right].enumerated() {
                    let sw = CABasicAnimation(keyPath: "transform.rotation.z")
                    sw.fromValue = -0.45; sw.toValue = 0.45
                    sw.duration = stepT; sw.autoreverses = true; sw.repeatCount = .infinity
                    sw.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
                    sw.beginTime = now + phase + (n == 0 ? 0 : stepT)
                    l.add(sw, forKey: "walk")
                }
                let hop = CABasicAnimation(keyPath: "position.y")
                hop.byValue = -size * 0.07; hop.isAdditive = true
                hop.duration = stepT / 2; hop.autoreverses = true; hop.repeatCount = .infinity
                hop.timingFunction = CAMediaTimingFunction(name: .easeOut)
                hop.beginTime = now + phase
                body.add(hop, forKey: "hop")
                let lean = CABasicAnimation(keyPath: "transform.rotation.z")
                lean.fromValue = -0.05; lean.toValue = 0.05
                lean.duration = stepT * 2; lean.autoreverses = true; lean.repeatCount = .infinity
                lean.beginTime = now + phase
                body.add(lean, forKey: "lean")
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
            }
        }
    }
}

/// Open island: the running agents keep walking along its top band, left of the notch. On opening, the
/// row glides from where the closed island showed it (left ear, centred) to its wider spot along the band,
/// same size all along, so the buddies never jump.
struct TopWalkers: View {
    @ObservedObject var m: IslandModel
    var body: some View {
        let buddies = LumiRow.buddies(m.sessions)
        if !buddies.isEmpty {
            GeometryReader { g in
                let size: CGFloat = 13                                    // the closed island's buddy size
                let rowW = max(size * 4.6, CGFloat(buddies.count) * size * 2.2)
                // Closed island: row centred in the left ear (both islands are centred on the notch).
                let closedX = g.size.width / 2 - m.notchW / 2 - IslandModel.ear / 2 - rowW / 2
                let ear = max(rowW, (g.size.width - m.notchW) / 2 - 34)  // room between the corner and the notch
                LumiLayers(buddies: buddies, size: size)
                    .frame(width: m.walkersOpen ? ear : rowW, height: m.notchH)
                    .offset(x: m.walkersOpen ? 26 : closedX)
                    .help(m.sessions.map { "\($0.name) · \($0.project)" }.joined(separator: "\n"))
            }
            .frame(height: m.notchH)
            .onAppear {
                m.walkersOpen = false
                withAnimation(.spring(response: 0.6, dampingFraction: 0.82).delay(0.04)) { m.walkersOpen = true }
            }
            .onDisappear { m.walkersOpen = false }
        }
    }
}
