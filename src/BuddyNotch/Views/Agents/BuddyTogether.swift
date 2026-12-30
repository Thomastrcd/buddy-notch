import AppKit

/// Things buddies do together: greet each other, dance in step, pass the ball, play tag, and visit one
/// that is waiting for you. A buddy only ever takes a partner that is free (between two behaviours of
/// its own), and holds it until they are done, so nothing it was doing is cut.
extension LumiHost {
    // MARK: Picking

    /// Maybe starts something with another buddy; returns how long `a` is busy, or nil (it does its own thing).
    func together(_ a: Actor, _ gen: Int) -> Double? {
        let now = CACurrentMediaTime()
        if Date() < Self.togetherDemoUntil { return togetherDemo(a, gen, now) }
        // Someone needs you: a working buddy sometimes goes to keep it company (not too often for the same one).
        if let w = current.first(where: { $0.state == .attention && $0.agent != a.key }), let wl = buddyLayers[w.agent],
           (engagedUntil["visit:" + w.agent] ?? 0) < now, Double.random(in: 0..<1) < 0.3 {
            engagedUntil["visit:" + w.agent] = now + 15
            return comfort(a, wl, gen)
        }
        let partners = actors.values.filter { $0.key != a.key && isFree($0, now) && sameSide(a, $0) }
        guard let b = partners.min(by: { abs($0.buddy.position.x - a.buddy.position.x) < abs($1.buddy.position.x - a.buddy.position.x) })
        else { return nil }
        if abs(b.buddy.position.x - a.buddy.position.x) < a.size * 2.4, Double.random(in: 0..<1) < 0.5 { return greetBack(a, b, gen) }
        var r = Double.random(in: 0..<1)
        if music { if r < 0.3 { return danceTogether(a, b, gen) }; r -= 0.3 }
        if canPass(a) {
            if r < 0.12 { return started(passBall(a, b, gen)) }; r -= 0.12
        }
        if r < (world == nil ? 0.08 : 0.05) { return started(chase(a, b, gen)) }
        return nil
    }
    /// 0: there was no room for it, it did not start.
    func started(_ d: Double) -> Double? { d > 0 ? d : nil }
    func canPass(_ a: Actor) -> Bool {
        guard world != nil, let bx = ballX, props["ball"] != nil else { return false }
        return sameSide(a.buddy.position.x, bx)
    }

    // MARK: Demo (debug command "togetherdemo")

    static var togetherDemoUntil = Date.distantPast
    static var togetherDemoStep = 0
    static var togetherDemoNext: CFTimeInterval = 0
    static let togetherDemoNames = ["Salut", "Danse à deux", "Passes", "Chat", "Réconfort"]

    /// Each interaction in turn, one at a time, named under the buddy that starts it.
    func togetherDemo(_ a: Actor, _ gen: Int, _ now: CFTimeInterval) -> Double? {
        guard now >= Self.togetherDemoNext else { return nil }
        let step = Self.togetherDemoStep % Self.togetherDemoNames.count
        var d: Double?
        if step == 4 {
            guard let w = current.first(where: { $0.state == .attention && $0.agent != a.key }), let wl = buddyLayers[w.agent]
            else { return nil }
            d = comfort(a, wl, gen)
        } else {
            let partners = actors.values.filter { $0.key != a.key && isFree($0, now) && sameSide(a, $0) }
            guard let b = partners.first else { return nil }
            switch step {
            case 0: d = greetBack(a, b, gen)
            case 1: d = danceTogether(a, b, gen)
            case 2: d = canPass(a) ? started(passBall(a, b, gen)) : nil
            default: d = started(chase(a, b, gen))
            }
        }
        guard let busy = d else { return nil }
        label(Self.togetherDemoNames[step], under: a, for: busy)
        Self.togetherDemoStep += 1
        Self.togetherDemoNext = now + busy + 1.2
        return busy
    }

    func isFree(_ b: Actor, _ now: CFTimeInterval) -> Bool {
        (busyUntil[b.key] ?? 0) <= now && (engagedUntil[b.key] ?? 0) <= now
            && b.buddy.superlayer != nil && b.buddy.opacity >= 0.6          // not sneaking about
    }
    /// Same side of the notch (open island); the closed row is all one side.
    func sameSide(_ x0: CGFloat, _ x1: CGFloat) -> Bool {
        guard let wd = world else { return true }
        return (x0 < wd.notch.lowerBound) == (x1 < wd.notch.lowerBound)
    }
    func sameSide(_ a: Actor, _ b: Actor) -> Bool { sameSide(a.buddy.position.x, b.buddy.position.x) }
    /// Where a buddy may go without crossing the notch.
    func side(_ a: Actor) -> ClosedRange<CGFloat> {
        guard let wd = world else { return a.lo...max(a.lo, a.hi) }
        return a.buddy.position.x < wd.notch.lowerBound
            ? a.lo...max(a.lo, wd.notch.lowerBound - 14)
            : min(a.hi, wd.notch.upperBound + 14)...a.hi
    }
    func engage(_ buddies: [Actor], for d: Double) {
        let until = CACurrentMediaTime() + d
        buddies.forEach { engagedUntil[$0.key] = until; busyUntil[$0.key] = until }
    }
    /// Runs `f` in `t` seconds, unless the buddies were rebuilt or the island is closing by then.
    func later(_ t: Double, _ gen: Int, _ f: @escaping () -> Void) {
        DispatchQueue.main.asyncAfter(deadline: .now() + t) { [weak self] in
            guard let self, gen == self.generation, !self.closing else { return }
            f()
        }
    }
    /// How long walk(_:to:speed:) takes over `dist`.
    func walkTime(_ dist: CGFloat, _ a: Actor, speed: CGFloat = 1) -> Double {
        dist > 1 ? Double(dist / (a.size * 0.9 * speed)) * 0.85 + 0.3 : 0
    }
    func above(_ a: Actor, _ b: Actor) -> CGPoint {
        CGPoint(x: (a.buddy.position.x + b.buddy.position.x) / 2, y: min(a.buddy.position.y, b.buddy.position.y) - a.bh * 0.9)
    }
    func bounce(_ a: Actor, _ h: CGFloat = 0.3, _ d: Double = 0.45) {
        a.buddy.add(keys("position.y", [0, -a.size * h, 0], nil, d, additive: true), forKey: "joy")
        a.body.add(keys("transform.scale.y", [1, 1.1, 0.88, 1], nil, d), forKey: "joySquash")
    }

    // MARK: 1. Greeting, both ways

    /// One says hi (hop, heart), the other turns and answers, then they lean in for a little check.
    func greetBack(_ a: Actor, _ b: Actor, _ gen: Int) -> Double {
        let toward: CGFloat = b.buddy.position.x > a.buddy.position.x ? 1 : -1
        // Too far apart: walks up to it first.
        var t0 = 0.0
        if abs(b.buddy.position.x - a.buddy.position.x) > a.size * 2.4 {
            let room = side(a)
            t0 = walk(a, to: min(max(b.buddy.position.x - toward * a.bw * 1.4, room.lowerBound), room.upperBound)) + 0.1
        }
        let d = t0 + 1.7
        engage([a, b], for: d)
        later(t0, gen) { _ = self.greet(a, b) }
        later(t0 + 0.4, gen) {
            self.face(b, -toward)
            b.buddy.add(self.keys("position.y", [0, -b.size * 0.3, 0, -b.size * 0.15, 0], nil, 0.7, additive: true), forKey: "hi")
            b.body.add(self.keys("transform.scale.y", [1, 1.1, 0.85, 1.05, 1], nil, 0.7), forKey: "hiSquash")
        }
        later(t0 + 1.15, gen) {
            // Leaning forward (the way each faces): toward each other.
            [a, b].forEach { $0.body.add(self.keys("transform.rotation.z", [0, 0.32, 0], nil, 0.4, additive: true), forKey: "check") }
            self.float("✦", at: self.above(a, b), color: NSColor(red: 1, green: 0.9, blue: 0.4, alpha: 1), delay: 0.15)
        }
        return d
    }

    // MARK: 2. Dancing in step

    /// Music on: they face each other and dance the same steps at the same time.
    func danceTogether(_ a: Actor, _ b: Actor, _ gen: Int) -> Double {
        let toward: CGFloat = b.buddy.position.x > a.buddy.position.x ? 1 : -1
        face(a, toward); face(b, -toward)
        let d = dance(a)
        _ = dance(b)
        engage([a, b], for: d)
        float("♪", at: above(a, b), color: .white)
        later(d / 2, gen) { self.float("♫", at: self.above(a, b), color: .white) }
        return d
    }

    // MARK: 3. Passing the ball

    /// `a` gets behind the ball, `b` stands a little way off; they pass it back and forth three times.
    func passBall(_ a: Actor, _ b: Actor, _ gen: Int) -> Double {
        guard let bx = ballX else { return 0 }
        let room = side(a)
        // Towards b, if there is room for a pass that way; else the other way.
        var k: CGFloat = b.buddy.position.x >= bx ? 1 : -1
        if (k > 0 ? room.upperBound - bx : bx - room.lowerBound) < 46 { k = -k }
        let gap = CGFloat.random(in: 40...64)
        let atA = bx, atB = min(max(bx + k * gap, room.lowerBound + 8), room.upperBound - 8)
        guard abs(atB - atA) > 24 else { return 0 }
        let dA = walk(a, to: atA - k * 8, speed: 1.4)
        let dB = walk(b, to: atB + k * 8, speed: 1.4)
        let start = max(dA, dB) + 0.2, pass = 1.3, passes = 3
        let d = start + Double(passes) * pass + 0.8
        engage([a, b], for: d)
        later(start, gen) { self.face(a, k); self.face(b, -k) }
        for n in 0..<passes {
            let (kicker, k1, to) = n % 2 == 0 ? (a, k, atB) : (b, -k, atA)
            let receiver = n % 2 == 0 ? b : a
            later(start + Double(n) * pass, gen) {
                kicker.buddy.add(self.keys("position.y", [0, -kicker.size * 0.2, 0], nil, 0.3, additive: true), forKey: "kick")
                kicker.legs.last?.add(self.keys("transform.rotation.z", [0, -k1 * 0.7, 0], nil, 0.3), forKey: "kick")
                self.rollBall(to: to, duration: 0.95)
            }
            // Stops it with a foot (a little squash).
            later(start + Double(n) * pass + 1.0, gen) {
                receiver.body.add(self.keys("transform.scale.y", [1, 0.9, 1], nil, 0.25), forKey: "trap")
            }
        }
        later(start + Double(passes) * pass, gen) {
            self.bounce(a); self.bounce(b)
            self.float("✦", at: self.above(a, b), color: NSColor(red: 1, green: 0.9, blue: 0.4, alpha: 1))
        }
        return d
    }

    // MARK: 4. Tag

    /// `b` startles ("!") and runs off; `a` runs after it, catches up, and they both hop, laughing.
    func chase(_ a: Actor, _ b: Actor, _ gen: Int) -> Double {
        let room = side(b)
        let ax = a.buddy.position.x, bx = b.buddy.position.x
        let away: CGFloat = bx >= ax ? 1 : -1
        var target = away > 0 ? room.upperBound - .random(in: 0...10) : room.lowerBound + .random(in: 0...10)
        if abs(target - bx) < b.size * 3 {        // cornered: dashes back past it
            target = away > 0 ? room.lowerBound + .random(in: 0...10) : room.upperBound - .random(in: 0...10)
        }
        guard abs(target - bx) > b.size * 2 else { return 0 }
        let run: CGFloat = target > bx ? 1 : -1
        let catchX = min(max(target - run * b.bw * 1.1, room.lowerBound), room.upperBound)
        let dB = 0.3 + walkTime(abs(target - bx), b, speed: 2.6)
        let dA = 0.45 + walkTime(abs(catchX - ax), a, speed: 2.2)
        let end = max(dA, dB) + 0.1, d = end + 0.9
        engage([a, b], for: d)
        face(b, -away)
        float("!", at: CGPoint(x: bx, y: b.buddy.position.y - b.bh * 0.9), color: .systemOrange)
        bounce(b, 0.25, 0.3)
        later(0.3, gen) { _ = self.walk(b, to: target, speed: 2.6) }
        later(0.45, gen) { _ = self.walk(a, to: catchX, speed: 2.2) }
        later(end, gen) {
            // Tagged: they turn to each other and laugh (eyes squeezed, hops).
            let toward: CGFloat = b.buddy.position.x > a.buddy.position.x ? 1 : -1
            self.face(a, toward); self.face(b, -toward)
            self.bounce(a); self.bounce(b, 0.35, 0.5)
            [a, b].forEach { $0.eyes.forEach { $0.add(self.keys("transform.scale.y", [1, 0.2, 0.2, 1], [0, 0.15, 0.8, 1], 0.7), forKey: "laugh") } }
            self.float("✦", at: self.above(a, b), color: NSColor(red: 1, green: 0.9, blue: 0.4, alpha: 1))
        }
        return d
    }

    // MARK: 5. Keeping company

    /// Another AI is waiting for you: `a` goes next to it (through the tunnel if it is on the other side),
    /// turns to it and gives it a couple of comforting pats; a heart pops over the waiting one.
    func comfort(_ a: Actor, _ w: CALayer, _ gen: Int) -> Double {
        let wx = w.position.x, ax = a.buddy.position.x, gap = a.bw * 1.15
        var spot = ax < wx ? wx - gap : wx + gap
        if let wd = world {
            if wd.notch.contains(spot) { spot = spot < wx ? wx + gap : wx - gap }      // not under the notch
            spot = min(max(spot, a.lo), a.hi)
        } else {
            spot = min(max(spot, a.lo), a.hi)
            if abs(spot - wx) < a.bw * 0.8 { spot = min(max(spot < wx ? wx + gap : wx - gap, a.lo), a.hi) }
        }
        let crossing = world.map { (spot < $0.notch.lowerBound) != (ax < $0.notch.lowerBound) } ?? false
        let d1 = crossing ? tunnel(a, to: spot) : walk(a, to: spot)
        let d = d1 + 1.8
        engage([a], for: d)
        later(d1 + 0.1, gen) {
            self.face(a, wx > a.buddy.position.x ? 1 : -1)
            a.body.add(self.keys("transform.rotation.z", [0, 0.26, 0.04, 0.26, 0], nil, 1.1, additive: true), forKey: "pat")
            let top = CGPoint(x: wx, y: w.position.y - a.bh * 1.1)
            self.float("♥", at: top, color: .systemPink, delay: 0.3)
            self.float("♥", at: top, color: .systemPink, delay: 1.0)
        }
        return d
    }
}
