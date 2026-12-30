import AppKit

/// The open island's top band as a little world: where the notch is (a tunnel the buddies walk through)
/// and where the closed island's row was (buddies walk out from there when the island opens).
struct BuddyWorld: Equatable {
    var notch: ClosedRange<CGFloat>   // in the band's coordinates
    var entry: CGFloat                // x of the closed island's buddy row
}

/// The closed island, in the buddy row's coordinates: the notch (a tunnel) and the right ear (the timer's side),
/// where a buddy sometimes sneaks in.
struct BuddySneak: Equatable {
    var notch: ClosedRange<CGFloat>
    var ear: ClosedRange<CGFloat>
}

/// A piece of scenery, and the layers its interactions animate.
struct Prop {
    var x: CGFloat
    var parts: [String: CALayer] = [:]
    var root: CALayer?                    // holds all its layers: moved as one when the user arranges the scenery
}

extension LumiHost {
    // MARK: Lanes (depth)

    /// 0: back (smaller, dimmer, behind the props), 1: front.
    /// Same in the closed and the open island, so nothing jumps when it opens or closes.
    func laneScale(_ lane: Int) -> CGFloat { lane == 0 ? 0.86 : 1 }
    func laneY(_ lane: Int) -> CGFloat { bounds.midY - (lane == 0 ? size * 0.16 : 0) }
    /// Where props stand: between the two lanes' feet.
    var ground: CGFloat { bounds.midY + size * 0.62 }

    /// The closed island's spot of buddy i, in the band (same maths as the closed row).
    func entrySpot(_ i: Int) -> CGFloat {
        let n = CGFloat(max(1, current.count))
        let rowW = max(size * 4.6, n * size * 2.2), slot = rowW / n
        let range = max(0, slot - size * Self.bodyW * 1.3) / 2
        let agent = i < current.count ? current[i].agent : ""
        // Where it was in the closed island (it may have wandered off its slot there).
        return (world?.entry ?? 0) + (Self.closedX[agent] ?? slot * (CGFloat(i) + 0.5) - range)
    }

    /// Hides what is under the notch (soft edges), from x `from` to `to`: buddies fade into it like a tunnel.
    func notchMask(_ notch: ClosedRange<CGFloat>, from: CGFloat, to: CGFloat) -> CALayer {
        let mask = CAGradientLayer()
        let w = to - from
        mask.frame = CGRect(x: from, y: -40, width: w, height: bounds.height + 80)
        mask.startPoint = CGPoint(x: 0, y: 0.5); mask.endPoint = CGPoint(x: 1, y: 0.5)
        mask.colors = [NSColor.black, .black, .clear, .clear, .black, .black].map { $0.cgColor }
        // The fade happens under the notch only: nothing outside it is ever half hidden.
        mask.locations = [0, notch.lowerBound, notch.lowerBound + 5, notch.upperBound - 5, notch.upperBound, to]
            .map { NSNumber(value: Double(min(max(($0 - from) / w, 0), 1))) }
        return mask
    }

    // MARK: Scenery

    func buildWorld(_ root: CALayer) {
        guard let wd = world else { return }
        let w = bounds.width, g = ground
        // Usual spots: where the closed island never reaches (it is the same world, seen narrower).
        let ear = IslandModel.ear + 6
        let l0: CGFloat = 18, l1 = wd.notch.lowerBound - ear, r0 = wd.notch.upperBound + ear, r1 = w - 18
        guard l1 - l0 > 60, r1 - r0 > 60 else { return }
        func at(_ a: CGFloat, _ b: CGFloat, _ f: CGFloat) -> CGFloat { a + (b - a) * f }
        props = [:]
        // Where the user put it (Arranger le décor), else its usual spot.
        // Anywhere but under the notch itself (it hides them): right up to its sides too, where the closed
        // island sits (the scenery is only there while it is open).
        sceneryZones = [(l0 + 12)...(wd.notch.lowerBound - 12), (wd.notch.upperBound + 12)...(r1 - 12)]
        func spot(_ name: String, _ usual: CGFloat) -> CGFloat { Self.savedScenery[name].map { fit(sceneryMid + $0) } ?? usual }

        // The notch is a tunnel: buddies fade into it and come out the other side.
        root.mask = notchMask(wd.notch, from: 0, to: w)

        let wood = NSColor(red: 0.62, green: 0.43, blue: 0.3, alpha: 1)
        func rect(_ x: CGFloat, _ y: CGFloat, _ rw: CGFloat, _ rh: CGFloat, _ c: NSColor, _ r: CGFloat = 0.5) -> CALayer {
            let l = CALayer()
            l.frame = CGRect(x: x, y: y, width: rw, height: rh)
            l.backgroundColor = c.cgColor; l.cornerRadius = r
            return l
        }
        func prop(_ name: String, _ x: CGFloat, _ build: (CALayer, inout Prop) -> Void) {
            let c = CALayer(); c.frame = bounds; c.zPosition = 1
            var p = Prop(x: x)
            build(c, &p)
            p.root = c
            root.addSublayer(c)
            props[name] = p
        }
        let night = { let h = Calendar.current.component(.hour, from: Date()); return h >= 20 || h < 7 }()
        let warm = NSColor(red: 1, green: 0.82, blue: 0.45, alpha: 1)

        // Street lamp, with a soft warm glow (stronger at night).
        prop("lamp", spot("lamp", at(l0, l1, 0.06))) { c, p in
            let x = p.x
            let glow = CAGradientLayer()
            glow.type = .radial
            glow.colors = [warm.withAlphaComponent(night ? 0.55 : 0.3).cgColor, warm.withAlphaComponent(0).cgColor]
            glow.startPoint = CGPoint(x: 0.5, y: 0.5); glow.endPoint = CGPoint(x: 1, y: 1)
            glow.frame = CGRect(x: x + 5 - 14, y: 8 - 14, width: 28, height: 28)
            let flicker = CABasicAnimation(keyPath: "opacity")
            flicker.fromValue = 0.8; flicker.toValue = 1; flicker.duration = 2.6
            flicker.autoreverses = true; flicker.repeatCount = .infinity
            glow.add(flicker, forKey: "flicker")
            c.addSublayer(glow)
            c.addSublayer(rect(x - 0.6, 5, 1.2, g - 5, NSColor(white: 0.55, alpha: 1)))
            c.addSublayer(rect(x - 1, 4, 7.5, 2.2, NSColor(white: 0.72, alpha: 1), 1.1))
            c.addSublayer(rect(x + 3.6, 6.1, 3, 1.4, warm, 0.7))
            p.parts["glow"] = glow
        }
        // Desk with a laptop: they come and type.
        prop("desk", spot("desk", at(l0, l1, 0.5))) { c, p in
            let x = p.x
            c.addSublayer(rect(x - 10, g - 8, 20, 1.6, wood))
            c.addSublayer(rect(x - 9, g - 8, 1.3, 8, wood))
            c.addSublayer(rect(x + 7.7, g - 8, 1.3, 8, wood))
            c.addSublayer(rect(x - 5, g - 9.2, 10, 1.3, NSColor(white: 0.75, alpha: 1)))
            c.addSublayer(rect(x - 4.4, g - 15.6, 8.8, 6.5, NSColor(white: 0.35, alpha: 1), 0.8))
            let screen = rect(x - 3.7, g - 14.9, 7.4, 5.1, NSColor(red: 0.35, green: 0.65, blue: 1, alpha: 0.85), 0.4)
            for (n, lw) in [4.5, 3.0, 5.2].enumerated() {
                screen.addSublayer(rect(0.9, 0.9 + CGFloat(n) * 1.3, lw, 0.6, NSColor.white.withAlphaComponent(0.7), 0.3))
            }
            c.addSublayer(screen)
            p.parts["screen"] = screen
        }
        // Potted plant, gently swaying.
        prop("plant", spot("plant", at(l0, l1, 0.93))) { c, p in
            let x = p.x
            let leaves = CALayer()
            leaves.bounds = .zero; leaves.position = CGPoint(x: x, y: g - 5)
            for r in [-0.6, 0, 0.6] {
                let leaf = rect(0, 0, 3.4, 8.5, NSColor(red: 0.35, green: 0.78, blue: 0.45, alpha: 1), 1.7)
                leaf.anchorPoint = CGPoint(x: 0.5, y: 1); leaf.position = .zero
                leaf.transform = CATransform3DMakeRotation(CGFloat(r), 0, 0, 1)
                leaves.addSublayer(leaf)
            }
            let sway = CABasicAnimation(keyPath: "transform.rotation.z")
            sway.fromValue = -0.08; sway.toValue = 0.08; sway.duration = 3.2
            sway.autoreverses = true; sway.repeatCount = .infinity
            sway.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            leaves.add(sway, forKey: "sway")
            c.addSublayer(leaves)
            c.addSublayer(rect(x - 3.2, g - 5.5, 6.4, 5.5, NSColor(red: 0.74, green: 0.42, blue: 0.28, alpha: 1), 1.2))
            p.parts["leaves"] = leaves
        }
        // Bench, with a steaming mug on it.
        let benchX = spot("bench", at(r0, r1, 0.28))
        prop("bench", benchX) { c, p in
            let x = p.x
            c.addSublayer(rect(x - 11, g - 11, 22, 1.5, wood, 0.6))
            for px in [x - 9.5, x + 8.3] {
                c.addSublayer(rect(px, g - 11, 1.2, 11, wood))
            }
            c.addSublayer(rect(x - 11, g - 5.5, 22, 1.8, wood, 0.6))
        }
        prop("mug", benchX + 6.5) { c, p in            // on the bench: moves with it
            let x = p.x
            c.addSublayer(rect(x - 2, g - 9.6, 4, 4.1, NSColor(white: 0.93, alpha: 1), 0.8))
            let handle = CALayer()
            handle.frame = CGRect(x: x + 1.3, y: g - 8.9, width: 2.4, height: 2.4)
            handle.borderColor = NSColor(white: 0.93, alpha: 1).cgColor; handle.borderWidth = 0.8; handle.cornerRadius = 1.2
            c.addSublayer(handle)
            let steam = CALayer(); steam.frame = c.bounds
            for n in 0..<2 { steam.addSublayer(self.puff(x + CGFloat(n) * 1.4 - 0.7, g - 10, delay: Double(n) * 0.9, d: 1.8)) }
            c.addSublayer(steam)
            p.parts["steam"] = steam
        }
        // A ball they kick around (keeps its spot while the island stays open).
        let bx = fit(ballX ?? spot("ball", at(r0, r1, 0.78)))
        ballX = bx
        prop("ball", bx) { c, p in
            let ball = CALayer()
            ball.bounds = CGRect(x: 0, y: 0, width: 6, height: 6); ball.position = CGPoint(x: bx, y: g - 3)
            ball.backgroundColor = NSColor(white: 0.95, alpha: 1).cgColor; ball.cornerRadius = 3; ball.masksToBounds = true
            ball.addSublayer(rect(0, 2.2, 6, 1.6, NSColor(red: 1, green: 0.55, blue: 0.25, alpha: 1), 0))
            c.addSublayer(ball)
            p.parts["ball"] = ball
        }
        // Stars twinkle in the evening.
        if night {
            let c = CALayer(); c.frame = bounds
            for n in 0..<12 {
                let x = n % 2 == 0 ? CGFloat.random(in: l0...l1) : CGFloat.random(in: r0...r1)
                let d = CGFloat.random(in: 1.1...1.8)
                let s = rect(x, CGFloat.random(in: 2...10), d, d, .white, d / 2)
                let tw = CABasicAnimation(keyPath: "opacity")
                tw.fromValue = 0.15; tw.toValue = 0.9; tw.duration = .random(in: 1.4...3.4)
                tw.autoreverses = true; tw.repeatCount = .infinity; tw.beginTime = CACurrentMediaTime() + .random(in: 0...2)
                s.add(tw, forKey: "twinkle")
                c.addSublayer(s)
            }
            root.addSublayer(c)
        }
    }

    /// A wisp of steam rising and fading (repeats unless `once`).
    func puff(_ x: CGFloat, _ y: CGFloat, delay: Double, d: Double, once: Bool = false) -> CALayer {
        let p = CALayer()
        p.bounds = CGRect(x: 0, y: 0, width: 1.4, height: 2.8); p.cornerRadius = 0.7
        p.backgroundColor = NSColor.white.withAlphaComponent(0.6).cgColor
        p.position = CGPoint(x: x, y: y); p.opacity = 0
        let rise = CABasicAnimation(keyPath: "position.y"); rise.fromValue = y; rise.toValue = y - 7
        let drift = CAKeyframeAnimation(keyPath: "position.x"); drift.values = [x, x + 1.2, x - 0.8, x + 0.6]
        let fade = CAKeyframeAnimation(keyPath: "opacity"); fade.values = [0, 0.7, 0]; fade.keyTimes = [0, 0.3, 1]
        let g = CAAnimationGroup(); g.animations = [rise, drift, fade]; g.duration = d
        g.beginTime = CACurrentMediaTime() + delay
        if !once { g.repeatCount = .infinity }
        p.add(g, forKey: "steam")
        return p
    }

    /// AirPods while music plays: a white bud on each side of the head, stem pointing down.
    func headphones(on body: CALayer, bw: CGFloat, bh: CGFloat) {
        for side in [-1.0, 1.0] {
            let x = bw / 2 + CGFloat(side) * bw * 0.49
            let stem = CALayer()
            stem.bounds = CGRect(x: 0, y: 0, width: bw * 0.07, height: bh * 0.26)
            stem.cornerRadius = bw * 0.035
            stem.anchorPoint = CGPoint(x: 0.5, y: 0)
            stem.position = CGPoint(x: x - CGFloat(side) * bw * 0.03, y: bh * 0.44)
            stem.transform = CATransform3DMakeRotation(CGFloat(side) * 0.12, 0, 0, 1)
            stem.backgroundColor = NSColor.white.cgColor
            let pod = CALayer()
            pod.bounds = CGRect(x: 0, y: 0, width: bw * 0.16, height: bw * 0.16)
            pod.cornerRadius = bw * 0.08
            pod.position = CGPoint(x: x, y: bh * 0.42)
            pod.backgroundColor = NSColor.white.cgColor
            pod.borderColor = NSColor(white: 0.75, alpha: 1).cgColor; pod.borderWidth = bw * 0.015
            body.addSublayer(stem)
            body.addSublayer(pod)
        }
    }

    // MARK: World behaviours

    /// Goes to a prop (a random one, more often on its own side) and does that prop's thing.
    func useProp(_ a: Actor) -> Double { useProp(a, nil) }
    func useProp(_ a: Actor, _ only: String?) -> Double {
        guard let wd = world, !props.isEmpty else { return walk(a) }
        let left = a.buddy.position.x < wd.notch.lowerBound
        let names = ["lamp", "desk", "plant", "bench", "mug", "ball"].filter { props[$0] != nil }
        let mine = names.filter { (props[$0]!.x < wd.notch.lowerBound) == left }
        let name = only ?? ((Double.random(in: 0..<1) < 0.8 && !mine.isEmpty ? mine : names).randomElement() ?? "lamp")
        guard let p = props[name] else { return walk(a) }
        let from = a.buddy.position.x
        var spot: CGFloat, look: CGFloat = 0
        switch name {
        case "lamp": spot = p.x + 5
        case "desk": spot = p.x
        case "plant": spot = p.x - 9; look = 1
        case "bench": spot = p.x - 4 + .random(in: -2...2)
        case "mug": spot = p.x - 7; look = 1
        default:
            let bx = ballX ?? p.x
            spot = from < bx ? bx - 8 : bx + 8; look = from < bx ? 1 : -1
        }
        // On the other side: through the tunnel first.
        let crossing = (spot < wd.notch.lowerBound) != left
        let d1 = crossing ? tunnel(a, to: spot) : walk(a, to: spot)
        let gen = generation
        let d2: Double = ["lamp": 1.8, "desk": 2.6, "plant": 2.3, "bench": 3.2, "mug": 1.8, "ball": 1.3][name] ?? 1.5
        DispatchQueue.main.asyncAfter(deadline: .now() + d1 + 0.1) { [weak self] in
            guard let self, gen == self.generation else { return }
            if look != 0 { self.face(a, look) }
            switch name {
            case "lamp": self.lampLook(a)
            case "desk": self.type(a)
            case "plant": self.water(a)
            case "bench": _ = self.sit(a)
            case "mug": self.sip(a)
            default: self.kick(a, look)
            }
        }
        return d1 + 0.1 + d2
    }

    private func lampLook(_ a: Actor) {
        let up = -a.bh * 0.14
        a.eyes.forEach { $0.add(keys("position.y", [0, up, up, 0], [0, 0.2, 0.8, 1], 1.8, additive: true), forKey: "up") }
        props["lamp"]?.parts["glow"]?.add(keys("transform.scale", [1, 1.35, 1.1, 1.3, 1], nil, 1.8), forKey: "bright")
    }

    private func type(_ a: Actor) {
        let tap = CABasicAnimation(keyPath: "position.y")
        tap.fromValue = 0; tap.toValue = -a.size * 0.05; tap.isAdditive = true   // from 0: additive on the model value
        tap.duration = 0.09; tap.autoreverses = true; tap.repeatDuration = 2.6
        a.buddy.add(tap, forKey: "type")
        a.legs.forEach { $0.add(keys("transform.rotation.z", [0, 0.12, -0.08, 0.12, 0], nil, 0.5), forKey: "fidget") }
        let flick = keys("opacity", [0.85, 1, 0.55, 1, 0.75, 1], nil, 0.65)
        flick.repeatCount = 4
        props["desk"]?.parts["screen"]?.add(flick, forKey: "flick")
    }

    private func water(_ a: Actor) {
        guard let root = layer, let plant = props["plant"] else { return }
        let sx = a.buddy.position.x + a.bw * 0.5, sy = a.buddy.position.y - a.bh * 0.2
        for n in 0..<4 {
            let drop = CALayer()
            drop.bounds = CGRect(x: 0, y: 0, width: 1.6, height: 2.2); drop.cornerRadius = 0.8
            drop.backgroundColor = NSColor(red: 0.45, green: 0.75, blue: 1, alpha: 1).cgColor
            drop.position = CGPoint(x: plant.x, y: ground - 8); drop.opacity = 0; drop.zPosition = 3
            let fall = CAKeyframeAnimation(keyPath: "position")
            fall.values = [CGPoint(x: sx, y: sy), CGPoint(x: (sx + plant.x) / 2, y: sy - 4), CGPoint(x: plant.x, y: ground - 8)].map { NSValue(point: $0) }
            let show = CAKeyframeAnimation(keyPath: "opacity"); show.values = [1, 1, 0]; show.keyTimes = [0, 0.85, 1]
            let g = CAAnimationGroup(); g.animations = [fall, show]; g.duration = 0.55
            g.beginTime = CACurrentMediaTime() + Double(n) * 0.18
            drop.add(g, forKey: "drop")
            root.addSublayer(drop)
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { drop.removeFromSuperlayer() }
        }
        a.body.add(keys("transform.rotation.z", [0, 0.25, 0.25, 0], [0, 0.15, 0.6, 1], 1.4), forKey: "pour")
        // The plant perks up, with a sparkle.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.9) { [weak self] in
            guard let self else { return }
            plant.parts["leaves"]?.add(self.keys("transform.scale", [1, 1.35, 0.92, 1.06, 1], nil, 0.8), forKey: "perk")
            self.float("✦", at: CGPoint(x: plant.x + 3, y: self.ground - 14), color: NSColor(red: 1, green: 0.9, blue: 0.4, alpha: 1))
        }
    }

    private func sip(_ a: Actor) {
        let back = -dir(a) * 0.3
        a.body.add(keys("transform.rotation.z", [0, back, back, 0], [0, 0.25, 0.75, 1], 1.6), forKey: "sip")
        a.eyes.forEach { $0.add(keys("transform.scale.y", [1, 0.15, 0.15, 1], [0, 0.25, 0.75, 1], 1.6), forKey: "savour") }
        if let steam = props["mug"]?.parts["steam"], let mug = props["mug"] {
            for n in 0..<3 {
                let p = puff(mug.x + CGFloat(n - 1) * 1.3, ground - 10, delay: Double(n) * 0.15, d: 1.2, once: true)
                steam.addSublayer(p)
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.6) { p.removeFromSuperlayer() }
            }
        }
        float("♥", at: CGPoint(x: a.buddy.position.x, y: a.buddy.position.y - a.bh * 0.9), color: NSColor.systemPink, delay: 0.5)
    }

    private func kick(_ a: Actor, _ k: CGFloat) {
        guard let wd = world, let ball = props["ball"]?.parts["ball"], let from = ballX else { return }
        a.buddy.add(keys("position.y", [0, -a.size * 0.2, 0], nil, 0.3, additive: true), forKey: "kick")
        a.legs.last?.add(keys("transform.rotation.z", [0, -k * 0.7, 0], nil, 0.3), forKey: "kick")
        // It rolls on its side of the notch.
        let lo = from < wd.notch.lowerBound ? 24 : wd.notch.upperBound + 16
        let hi = from < wd.notch.lowerBound ? wd.notch.lowerBound - 16 : bounds.width - 24
        var to = from + k * .random(in: 30...70)
        if to > hi || to < lo { to = from - k * .random(in: 20...40) }      // would hit the wall: bounce back the other way
        to = min(max(to, lo), hi)
        rollBall(to: to)
    }

    /// The ball rolls from where it is to `to` (it starts a beat later: the kick), spinning as it goes.
    func rollBall(to: CGFloat, duration: Double = 1.1) {
        guard let ball = props["ball"]?.parts["ball"], let from = ballX else { return }
        ballX = to
        let roll = CABasicAnimation(keyPath: "position.x")
        roll.fromValue = from; roll.toValue = to; roll.duration = duration
        roll.timingFunction = CAMediaTimingFunction(controlPoints: 0.2, 0.7, 0.3, 1)
        roll.beginTime = CACurrentMediaTime() + 0.12; roll.fillMode = .backwards
        // Rolls (angle = distance / radius) and keeps the angle it ends on.
        let a0 = atan2(ball.transform.m12, ball.transform.m11), a1 = a0 + (to - from) / 3
        let spin = CABasicAnimation(keyPath: "transform.rotation.z")
        spin.fromValue = a0; spin.toValue = a1; spin.duration = duration; spin.timingFunction = roll.timingFunction
        spin.beginTime = roll.beginTime; spin.fillMode = .backwards
        set(ball) { ball.position.x = to; ball.transform = CATransform3DMakeRotation(a1, 0, 0, 1) }
        ball.add(roll, forKey: "roll"); ball.add(spin, forKey: "spin")
    }

    /// Steps to the other lane while strolling: passes in front of / behind the others and the props.
    func changeLane(_ a: Actor) -> Double {
        let lane = 1 - (worldLane[a.key] ?? 1)
        worldLane[a.key] = lane
        let wd = world
        let from = a.buddy.position.x
        var to = from + .random(in: -30...30)
        if let wd { to = from < wd.notch.lowerBound ? min(max(to, a.lo), wd.notch.lowerBound - 14) : min(max(to, wd.notch.upperBound + 14), a.hi) }
        else { to = min(max(to, a.lo), a.hi) }
        let dw = walk(a, to: to)
        let k = laneScale(lane), d = max(0.7, dw)
        let old = a.buddy.transform
        let new = CATransform3DMakeScale(dir(a) * k, k, 1)
        let y0 = a.buddy.position.y
        set(a.buddy) { a.buddy.transform = new; a.buddy.position.y = laneY(lane); a.buddy.opacity = lane == 0 ? 0.85 : 1 }
        let t = CABasicAnimation(keyPath: "transform"); t.fromValue = old; t.toValue = new; t.duration = 0.7
        let y = CABasicAnimation(keyPath: "position.y"); y.fromValue = y0; y.toValue = laneY(lane); y.duration = 0.7
        [t, y].forEach { $0.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut) }
        a.buddy.add(t, forKey: "lane"); a.buddy.add(y, forKey: "laneY")
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { a.buddy.zPosition = lane == 1 ? 2 : 0 }
        return d
    }

    /// Walks into the notch and comes out the other side.
    func tunnel(_ a: Actor) -> Double {
        guard let wd = world else { return walk(a) }
        let left = a.buddy.position.x < wd.notch.lowerBound
        let to = left ? wd.notch.upperBound + .random(in: 24...90) : wd.notch.lowerBound - .random(in: 24...90)
        return tunnel(a, to: min(max(to, a.lo), a.hi))
    }
    func tunnel(_ a: Actor, to: CGFloat) -> Double {
        guard let wd = world else { return walk(a, to: to) }
        let left = a.buddy.position.x < wd.notch.lowerBound
        let inX = left ? wd.notch.lowerBound + 10 : wd.notch.upperBound - 10
        let outX = left ? wd.notch.upperBound - 10 : wd.notch.lowerBound + 10
        let d1 = walk(a, to: inX)
        let gen = generation
        let hidden = 0.9                                  // quick dash, unseen, under the notch
        DispatchQueue.main.asyncAfter(deadline: .now() + d1) { [weak self] in
            guard let self, gen == self.generation else { return }
            self.set(a.buddy) { a.buddy.position.x = outX }
            let dash = CABasicAnimation(keyPath: "position.x"); dash.fromValue = inX; dash.toValue = outX; dash.duration = hidden
            a.buddy.add(dash, forKey: "walk")
            DispatchQueue.main.asyncAfter(deadline: .now() + hidden) { [weak self] in
                guard let self, gen == self.generation else { return }
                _ = self.walk(a, to: to)
            }
        }
        worldX[a.key] = to
        let d3 = Double(abs(to - outX) / (a.size * 0.9)) * 0.85 + 0.3
        return d1 + hidden + d3
    }

    /// Two buddies meet: one turns to the other, hops and a little heart pops.
    func greet(_ a: Actor, _ other: Actor) -> Double {
        let toward: CGFloat = other.buddy.position.x > a.buddy.position.x ? 1 : -1
        face(a, toward)
        a.buddy.add(keys("position.y", [0, -a.size * 0.35, 0, -a.size * 0.2, 0], nil, 0.8, additive: true), forKey: "hi")
        a.body.add(keys("transform.scale.y", [1, 1.1, 0.85, 1.05, 1], nil, 0.8), forKey: "hiSquash")
        let mid = CGPoint(x: (a.buddy.position.x + other.buddy.position.x) / 2, y: min(a.buddy.position.y, other.buddy.position.y) - a.bh * 0.9)
        float("♥", at: mid, color: NSColor.systemPink, delay: 0.25)
        return 1.2
    }

    /// A little symbol that pops up and floats away.
    func float(_ text: String, at p: CGPoint, color: NSColor, delay: Double = 0) {
        guard let root = layer else { return }
        let t = CATextLayer()
        t.string = text; t.font = NSFont.systemFont(ofSize: 0, weight: .bold); t.fontSize = size * 0.6
        t.foregroundColor = color.cgColor; t.alignmentMode = .center
        t.contentsScale = NSScreen.main?.backingScaleFactor ?? 2
        t.bounds = CGRect(x: 0, y: 0, width: size, height: size * 0.8)
        t.position = p; t.opacity = 0; t.zPosition = 4
        let rise = CABasicAnimation(keyPath: "position.y"); rise.fromValue = p.y; rise.toValue = p.y - size * 0.7
        let fade = CAKeyframeAnimation(keyPath: "opacity"); fade.values = [0, 1, 1, 0]; fade.keyTimes = [0, 0.2, 0.6, 1]
        let pop = CAKeyframeAnimation(keyPath: "transform.scale"); pop.values = [0.4, 1.2, 1, 1]; pop.keyTimes = [0, 0.25, 0.4, 1]
        let g = CAAnimationGroup(); g.animations = [rise, fade, pop]; g.duration = 1.1
        g.beginTime = CACurrentMediaTime() + delay
        t.add(g, forKey: "float")
        root.addSublayer(t)
        DispatchQueue.main.asyncAfter(deadline: .now() + delay + 1.2) { t.removeFromSuperlayer() }
    }

    // MARK: Sneaking (closed island)

    /// Not really allowed on the timer's side: slips through the notch, tiptoes out on the right, faint and
    /// small, looks around, then hurries back.
    func sneakOut(_ a: Actor) -> Double {
        guard let sn = sneak else { return walk(a) }
        let gen = generation
        // In and out are fully under the notch; the peek spot is fully outside it, beside the timer.
        let inX = sn.notch.lowerBound + a.bw + 7, outX = sn.notch.upperBound - a.bw - 7
        let out = sn.notch.upperBound + a.bw * 0.55 + 1
        let peek = out + .random(in: 0...2.5)                     // stays just clear of the timer
        let d1 = walk(a, to: inX)
        let dash = 0.8
        let step = Double(abs(out - outX) / (a.size * 0.9 * 1.4)) * 0.85 + 0.3       // pops out briskly…
        let tip = step + Double(abs(peek - out) / (a.size * 0.9 * 0.5)) * 0.85 + 0.3  // …then tiptoes a bit
        let home = CGFloat.random(in: a.lo...a.hi)
        func after(_ t: Double, _ f: @escaping () -> Void) {
            DispatchQueue.main.asyncAfter(deadline: .now() + t) { [weak self] in
                guard let self, gen == self.generation else { return }
                f()
            }
        }
        // Under the notch, unseen: switch to "sneaking" (back lane, faint).
        after(d1) {
            let k = self.laneScale(0)
            self.set(a.buddy) {
                a.buddy.transform = CATransform3DMakeScale(k, k, 1)
                // Smaller but feet on the same ground.
                a.buddy.position = CGPoint(x: outX, y: self.laneY(1) + (1 - k) * (a.bh + a.leg) / 2)
                a.buddy.opacity = 0.42
                a.buddy.zPosition = 0
            }
            let d = CABasicAnimation(keyPath: "position.x"); d.fromValue = inX; d.toValue = outX; d.duration = dash
            a.buddy.add(d, forKey: "walk")
        }
        // Tiptoes out beside the timer (slow, small steps), glances back…
        after(d1 + dash) {
            _ = self.walk(a, to: out, speed: 1.4)
        }
        after(d1 + dash + step) {
            _ = self.walk(a, to: peek, speed: 0.5)
        }
        after(d1 + dash + tip) {
            let back = -a.bw * 0.22
            a.eyes.forEach { $0.add(self.keys("position.x", [0, back, back, 0], [0, 0.2, 0.8, 1], 1.1, additive: true), forKey: "look") }
        }
        // …and hurries back home.
        let hurry = Double(abs(peek - outX) / (a.size * 0.9 * 2.4)) * 0.85 + 0.3
        after(d1 + dash + tip + 1.2) {
            _ = self.walk(a, to: outX, speed: 2.4)
        }
        after(d1 + dash + tip + 1.2 + hurry) {
            let lane = self.worldLane[a.key] ?? 1, k = self.laneScale(lane)
            self.set(a.buddy) {
                a.buddy.position = CGPoint(x: inX, y: self.laneY(lane))
                a.buddy.transform = CATransform3DMakeScale(-k, k, 1)
                a.buddy.opacity = lane == 0 ? 0.85 : 1
                a.buddy.zPosition = lane == 1 ? 2 : 0
            }
            let d = CABasicAnimation(keyPath: "position.x"); d.fromValue = outX; d.toValue = inX; d.duration = dash * 0.6
            a.buddy.add(d, forKey: "walk")
        }
        after(d1 + dash + tip + 1.2 + hurry + dash * 0.6) {
            _ = self.walk(a, to: home, speed: 1.6)
        }
        let d6 = Double(abs(home - inX) / (a.size * 0.9)) * 0.85 / 1.6 + 0.3
        return d1 + dash + tip + 1.2 + hurry + dash * 0.6 + d6
    }

    // MARK: Closing

    /// The open island is closing: like in a box getting smaller, every buddy is carried to its spot in the closed
    /// island on the island's own spring, arriving as its edges do.
    func squeeze() {
        guard let wd = world else { return }
        generation += 1                                   // behaviours stop
        squeezes = [:]; squeezeStart = CACurrentMediaTime()
        let n = CGFloat(max(1, current.count))
        let rowW = max(size * 4.6, n * size * 2.2)
        let bw = size * Self.bodyW
        // The closed island in this band's coordinates: the buddy row (left ear) and the spot just past the notch.
        let left = (wd.entry + bw * 0.7)...max(wd.entry + bw * 0.7, wd.entry + rowW - bw * 0.7)
        let rightSpot = wd.notch.upperBound + bw * 0.55 + 1
        let rightMax = max(rightSpot, wd.notch.upperBound + IslandModel.ear - bw * 0.7)
        let mid = (wd.notch.lowerBound + wd.notch.upperBound) / 2
        let now = buddyLayers.mapValues { $0.presentation()?.position.x ?? $0.position.x }
        // Pushed buddies line up side by side against the edge instead of piling up on one spot.
        let pushedLeft = now.filter { $0.value < mid && $0.value < left.lowerBound }.sorted { $0.value < $1.value }.map(\.key)   // nearest the wall first
        let pushedRight = now.filter { $0.value >= mid && $0.value > rightMax }.sorted { $0.value > $1.value }.map(\.key)
        for (key, layer) in buddyLayers {
            let from = now[key] ?? layer.position.x
            // Only a buddy the closing edges reach is pushed in; the others stay exactly where they are.
            var to = from < mid ? min(max(from, left.lowerBound), left.upperBound) : min(max(from, rightSpot), rightMax)
            // Under the notch (in the tunnel): the notch is there closed too, nothing pushes it.
            if wd.notch.contains(from) { to = from }
            if let i = pushedLeft.firstIndex(of: key) { to = min(left.lowerBound + CGFloat(i) * bw * 0.9, left.upperBound) }
            if let i = pushedRight.firstIndex(of: key) { to = max(rightMax - CGFloat(i) * bw * 0.9, rightSpot) }
            Self.closedX[key] = to - wd.entry
            worldX[key] = to
            // Stops whatever it was doing (a walk too: its model position is the walk's target, not where it is).
            layer.removeAllAnimations()
            layer.sublayers?.forEach { $0.removeAnimation(forKey: "step") }     // a walk's legs stop with it
            set(layer) { layer.position.x = from }
            squeezes[key] = (nil, layer.transform.m11 < 0 ? -1 : 1)
            guard abs(to - from) > 0.5 else { continue }
            let k = abs(layer.transform.m22)
            set(layer) {
                layer.position.x = to
                layer.transform = CATransform3DMakeScale((to > from ? 1 : -1) * k, k, 1)
            }
            // Stays put until the closing edge reaches it, then is pushed along with it. The edge follows SwiftUI's
            // spring(response: 0.5, dampingFraction: 0.9), sampled here.
            let leftSide = to > from
            let open = leftSide ? bw * 0.7 : bounds.width - bw * 0.7       // where the edge leaves room for it, open
            let w0 = 2 * Double.pi / 0.5, z = 0.9, wd0 = w0 * (1 - z * z).squareRoot()
            func progress(_ t: Double) -> Double { 1 - exp(-z * w0 * t) * (cos(wd0 * t) + z * w0 / wd0 * sin(wd0 * t)) }
            let d = 0.9, steps = 45
            var xs: [NSNumber] = []
            var contact: Double?, settled = d
            for i in 0...steps {
                let t = d * Double(i) / Double(steps)
                let wall = open + (to - open) * CGFloat(progress(t))
                xs.append(NSNumber(value: Double(leftSide ? max(from, wall) : min(from, wall))))
                if contact == nil, leftSide ? wall >= from : wall <= from { contact = t }
                if contact != nil, settled == d, abs(wall - to) < 0.8 { settled = t }
            }
            if let c = contact { pushedPose(layer, at: c, for: max(0.1, settled - c)) }
            xs[xs.count - 1] = NSNumber(value: Double(to))
            let g = CAKeyframeAnimation(keyPath: "position.x")
            g.values = xs; g.duration = d; g.calculationMode = .linear
            layer.add(g, forKey: "squeeze")
            squeezes[key] = (g, to > from ? 1 : -1)
        }
    }

    /// Pushed by the closing edge (it faces the way it is pushed, the wall at its back): it leans back against
    /// the wall, legs braced forward, eyes squeezed with the effort, feet skidding; when the wall stops, it
    /// springs upright with a little hop and blinks.
    func pushedPose(_ buddy: CALayer, at contact: Double, for push: Double) {
        guard let parts = buddy.sublayers, parts.count >= 3 else { return }
        let legs = [parts[0], parts[1]], body = parts[2]
        let ink = NSColor.black.withAlphaComponent(0.85).cgColor
        let eyes = body.sublayers?.filter { $0.backgroundColor == ink } ?? []
        let rest = 0.45, total = push + rest
        // Contact, leaning in, held while skidding, released (overshoot), settled.
        let ts = [0, min(0.08, push * 0.5), push * 0.6, push, push + 0.15, push + 0.3, total].map { NSNumber(value: $0 / total) }
        let begin = CACurrentMediaTime() + contact
        func pose(_ l: CALayer, _ path: String, _ values: [Double], additive: Bool = true, key: String) {
            let k = keys(path, values, ts, total, additive: additive)
            k.beginTime = begin
            l.add(k, forKey: key)
        }
        // Rotations: positive tips the top forward (the way it faces), so back is negative; a leg's foot goes
        // forward with a negative turn.
        body.removeAllAnimations()
        pose(body, "transform.rotation.z", [0, -0.34, -0.27, -0.31, 0.1, -0.04, 0], key: "pushedLean")
        pose(legs[0], "transform.rotation.z", [0, -0.5, -0.42, -0.48, 0.12, 0, 0], key: "pushedBrace")
        pose(legs[1], "transform.rotation.z", [0, -0.32, -0.38, -0.3, 0.06, 0, 0], key: "pushedBrace")
        eyes.forEach { pose($0, "transform.scale.y", [1, 0.3, 0.35, 0.3, 1.2, 1, 1], additive: false, key: "pushedEffort") }
        // Skidding feet shake the whole buddy a little; then the hop when the wall lets go.
        let h = Double(size)
        pose(buddy, "position.y", [0, h * 0.03, -h * 0.02, h * 0.03, -h * 0.16, 0, 0], key: "pushedHop")
    }
}
