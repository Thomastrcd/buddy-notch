import AppKit
import SwiftUI

/// Buddies earn XP per finished turn (XPCurve). Per agent: a level and its accessories. All agents together
/// (décor XP): unlocks the furniture with an `unlockXP`.
enum BuddyXP {
    static let xpKey = "buddyXP", ownedKey = "buddyOwned"
    static let order = ["claude", "codex", "cursor", "copilot", "antigravity"]

    static var xp: [String: Int] {
        get { (IslandModel.defaults.dictionary(forKey: xpKey) as? [String: Int]) ?? [:] }
        set { IslandModel.defaults.set(newValue, forKey: xpKey) }
    }
    static func xp(_ agent: String) -> Int { xp[agent] ?? 0 }
    static func level(_ agent: String) -> Int { XPCurve.level(xp(agent)) }
    static var total: Int { xp.values.reduce(0, +) }

    /// Pieces that were out before XP existed: kept for good (nothing is taken away).
    static var owned: Set<String> {
        if let o = IslandModel.defaults.stringArray(forKey: ownedKey) { return Set(o) }
        let had = IslandModel.defaults.stringArray(forKey: LumiHost.placedKey) ?? []
        IslandModel.defaults.set(had, forKey: ownedKey)
        return Set(had)
    }
    static func unlocked(_ f: Furniture) -> Bool { f.unlockXP <= total || owned.contains(f.id) || LumiHost.placed.contains(f.id) }
    static func unlocked(_ id: String) -> Bool { LumiHost.furniture(id).map(unlocked) ?? false }

    static func name(_ agent: String) -> String {
        agent == "claude" ? "Claude" : agent == "copilot" ? "Copilot" : agent.capitalized
    }
    /// Agents with XP, plus those at work now, in the usual order.
    static func known(_ sessions: [AgentSession]) -> [String] {
        let all = Set(xp.filter { $0.value > 0 }.keys).union(sessions.filter { !$0.id.hasPrefix("demo-") }.map(\.agent))
        return all.sorted { (order.firstIndex(of: $0) ?? 99, $0) < (order.firstIndex(of: $1) ?? 99, $1) }
    }
}

extension IslandModel {
    /// A turn just ended: its agent gains XP; level up → celebration + HUD; new piece unlocked → HUD.
    func awardXP(agent: String, duration: TimeInterval, tools: Int) {
        _ = BuddyXP.owned                                  // grandfather what is out before the first unlock
        let gain = XPCurve.turnXP(duration: duration, tools: tools)
        let before = BuddyXP.xp(agent), totalBefore = BuddyXP.total
        var all = BuddyXP.xp; all[agent] = before + gain; BuddyXP.xp = all
        let l0 = XPCurve.level(before), l1 = XPCurve.level(before + gain)
        let fresh = LumiHost.catalog.filter { $0.unlockXP > totalBefore && $0.unlockXP <= totalBefore + gain }
        sceneryVersion += 1
        var delay = 0.0
        if l1 > l0 {
            LumiHost.celebrateLevel(agent, l1)
            let c = Color(nsColor: LumiHost.color(agent))
            showLevel(LevelHUD(kind: .command, value: 1, muted: false, label: "\(BuddyXP.name(agent)) passe niveau \(l1)",
                               icon: "sparkles", color: c), duration: 2.2)
            delay = 2.4
        }
        for (n, f) in fresh.enumerated() {
            DispatchQueue.main.asyncAfter(deadline: .now() + delay + Double(n) * 2.2) { [weak self] in
                self?.showLevel(LevelHUD(kind: .command, value: 1, muted: false, label: "Débloqué : \(f.name)",
                                         icon: f.symbol, color: .yellow), duration: 2)
            }
        }
    }
}

extension LumiHost {
    /// Accessories by level, on the body (flipped: y down, 0 = top of the head). 2: scarf, 4: beanie, 6: crown.
    func dressUp(body: CALayer, agent: String, bw: CGFloat, bh: CGFloat) {
        let l = BuddyXP.level(agent)
        guard l >= 2 else { return }
        // Scarf: a band under the cheeks, one end hanging.
        let scarfC = agent == "claude" ? NSColor(red: 0.25, green: 0.55, blue: 0.85, alpha: 1) : NSColor(red: 0.9, green: 0.28, blue: 0.32, alpha: 1)
        let band = CALayer()
        band.frame = CGRect(x: bw * 0.09, y: bh * 0.72, width: bw * 0.82, height: bh * 0.13)
        band.cornerRadius = bh * 0.065; band.backgroundColor = scarfC.cgColor
        let tail = CALayer()
        tail.anchorPoint = CGPoint(x: 0.5, y: 0)
        tail.bounds = CGRect(x: 0, y: 0, width: bw * 0.13, height: bh * 0.24)
        tail.position = CGPoint(x: bw * 0.7, y: bh * 0.78)
        tail.cornerRadius = bw * 0.04; tail.backgroundColor = scarfC.blended(withFraction: 0.2, of: .black)?.cgColor
        tail.transform = CATransform3DMakeRotation(-0.25, 0, 0, 1)
        body.addSublayer(tail); body.addSublayer(band)
        if l >= 6 {
            // Tiny gold crown, three points.
            let w = bw * 0.44, h = bh * 0.24, x0 = (bw - w) / 2, base = bh * 0.07
            let p = CGMutablePath()
            p.move(to: CGPoint(x: x0, y: base))
            p.addLine(to: CGPoint(x: x0, y: base - h * 0.55))
            p.addLine(to: CGPoint(x: x0 + w * 0.25, y: base - h * 0.25))
            p.addLine(to: CGPoint(x: x0 + w * 0.5, y: base - h))
            p.addLine(to: CGPoint(x: x0 + w * 0.75, y: base - h * 0.25))
            p.addLine(to: CGPoint(x: x0 + w, y: base - h * 0.55))
            p.addLine(to: CGPoint(x: x0 + w, y: base))
            p.closeSubpath()
            let crown = CAShapeLayer()
            crown.path = p; crown.fillColor = NSColor(red: 1, green: 0.8, blue: 0.25, alpha: 1).cgColor
            crown.strokeColor = NSColor(red: 0.8, green: 0.55, blue: 0.1, alpha: 1).cgColor; crown.lineWidth = bw * 0.02
            crown.lineJoin = .round
            let gem = CALayer()
            gem.bounds = CGRect(x: 0, y: 0, width: bw * 0.07, height: bw * 0.07); gem.cornerRadius = bw * 0.035
            gem.position = CGPoint(x: bw / 2, y: base - h * 0.3); gem.backgroundColor = NSColor.systemPink.cgColor
            body.addSublayer(crown); body.addSublayer(gem)
        } else if l >= 4 {
            // Beanie: a dome, a cuff and a pompom.
            let knit = NSColor(red: 0.98, green: 0.78, blue: 0.3, alpha: 1)
            let dome = CALayer()
            dome.frame = CGRect(x: bw * 0.23, y: -bh * 0.13, width: bw * 0.54, height: bh * 0.3)
            dome.cornerRadius = bh * 0.15; dome.backgroundColor = knit.cgColor
            let cuff = CALayer()
            cuff.frame = CGRect(x: bw * 0.19, y: bh * 0.03, width: bw * 0.62, height: bh * 0.1)
            cuff.cornerRadius = bh * 0.05; cuff.backgroundColor = knit.blended(withFraction: 0.25, of: .black)?.cgColor
            let pom = CALayer()
            pom.bounds = CGRect(x: 0, y: 0, width: bw * 0.16, height: bw * 0.16); pom.cornerRadius = bw * 0.08
            pom.position = CGPoint(x: bw / 2, y: -bh * 0.14); pom.backgroundColor = NSColor.white.cgColor
            body.addSublayer(dome); body.addSublayer(cuff); body.addSublayer(pom)
        }
    }

    /// Level up: on every island showing this agent, a jump with a spin and "✦ Niv. N" floating up.
    static func celebrateLevel(_ agent: String, _ level: Int) {
        // After the turn's "done" rebuild (the new accessory is drawn by then).
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
            for host in [closedHost, openHost].compactMap({ $0 }) where host.window != nil {
                host.celebrate(agent, level)
            }
        }
    }
    func celebrate(_ agent: String, _ level: Int) {
        guard let b = buddyLayers[agent], b.superlayer != nil else { return }
        let d = 0.9
        b.add(keys("position.y", [0, -size * 0.8, 0, -size * 0.2, 0], [0, 0.4, 0.75, 0.87, 1], d, additive: true), forKey: "levelUp")
        let r = CABasicAnimation(keyPath: "transform.rotation.z")
        r.fromValue = 0; r.toValue = (b.transform.m11 < 0 ? 1 : -1) * 2 * CGFloat.pi
        r.duration = d * 0.6; r.beginTime = CACurrentMediaTime() + d * 0.08
        r.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        b.add(r, forKey: "levelSpin")
        levelText("✦ Niv. \(level)", over: b)
    }
    /// Like `float`, wider (the text is longer) and kept inside the band.
    private func levelText(_ text: String, over b: CALayer) {
        guard let root = layer else { return }
        let t = CATextLayer()
        t.string = text; t.font = NSFont.systemFont(ofSize: 0, weight: .heavy); t.fontSize = size * 0.62
        t.foregroundColor = NSColor(red: 1, green: 0.85, blue: 0.35, alpha: 1).cgColor; t.alignmentMode = .center
        t.contentsScale = NSScreen.main?.backingScaleFactor ?? 2
        t.bounds = CGRect(x: 0, y: 0, width: size * 4.5, height: size * 0.85)
        let y = max(b.frame.minY - size * 0.2, size * 0.45)
        let p = CGPoint(x: min(max(b.position.x, size * 2.3), bounds.width - size * 2.3), y: y)
        t.position = p; t.opacity = 0; t.zPosition = 5
        let rise = CABasicAnimation(keyPath: "position.y"); rise.fromValue = p.y; rise.toValue = p.y - size * 0.5
        let fade = CAKeyframeAnimation(keyPath: "opacity"); fade.values = [0, 1, 1, 0]; fade.keyTimes = [0, 0.15, 0.7, 1]
        let pop = CAKeyframeAnimation(keyPath: "transform.scale"); pop.values = [0.4, 1.2, 1, 1]; pop.keyTimes = [0, 0.2, 0.35, 1]
        let g = CAAnimationGroup(); g.animations = [rise, fade, pop]; g.duration = 1.8
        g.beginTime = CACurrentMediaTime() + 0.25
        t.add(g, forKey: "float")
        root.addSublayer(t)
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.2) { t.removeFromSuperlayer() }
    }
}

/// Top of the inventory: each known agent's level and XP bar, and the décor XP (unlocks).
struct LevelsSection: View {
    @ObservedObject var m: IslandModel
    private let cols = [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)]

    var body: some View {
        let _ = m.sceneryVersion
        let agents = BuddyXP.known(m.sessions)
        let total = BuddyXP.total
        let next = LumiHost.catalog.filter { !BuddyXP.unlocked($0) }.min { $0.unlockXP < $1.unlockXP }
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Text("Niveaux").font(.system(size: 11, weight: .semibold)).foregroundColor(.white)
                Spacer()
                Text(next.map { "Décor : \(total) XP · \($0.name) dans \($0.unlockXP - total) XP" } ?? "Décor : \(total) XP · tout est débloqué")
                    .font(.system(size: 9.5)).foregroundColor(tertiary).lineLimit(1)
            }
            if agents.isEmpty {
                Text("Chaque tour terminé fait gagner de l'XP à son personnage.")
                    .font(.system(size: 10)).foregroundColor(secondary)
            } else {
                LazyVGrid(columns: cols, spacing: 6) { ForEach(agents, id: \.self) { row($0) } }
            }
        }
        .padding(.horizontal, 18).padding(.top, 4)
    }

    private func row(_ agent: String) -> some View {
        let xp = BuddyXP.xp(agent), l = XPCurve.level(xp), (into, span) = XPCurve.progress(xp)
        let c = Color(nsColor: LumiHost.color(agent))
        return HStack(spacing: 7) {
            Circle().fill(c).frame(width: 9, height: 9)
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 4) {
                    Text(BuddyXP.name(agent)).font(.system(size: 10.5, weight: .semibold)).foregroundColor(.white)
                    Text("Niv. \(l)").font(.system(size: 9.5, weight: .bold)).foregroundColor(c)
                    Spacer(minLength: 2)
                    Text("\(into)/\(span) XP").font(.system(size: 9)).foregroundColor(tertiary).monospacedDigit()
                }
                GeometryReader { g in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color.white.opacity(0.1))
                        Capsule().fill(c).frame(width: max(3, g.size.width * CGFloat(into) / CGFloat(max(span, 1))))
                    }
                }
                .frame(height: 4)
            }
        }
        .padding(.horizontal, 8).padding(.vertical, 6)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.white.opacity(0.05)))
        .help(l >= 6 ? "Écharpe et couronne" : l >= 4 ? "Écharpe et bonnet · couronne au niveau 6" : l >= 2 ? "Écharpe · bonnet au niveau 4" : "Écharpe au niveau 2")
    }
}
