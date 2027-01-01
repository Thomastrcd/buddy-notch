import AppKit

/// The scenery catalog. A piece of furniture is data: how it is drawn, where it goes by default, and its
/// actions (where a buddy stands, which way it looks, what it does there). The engine does the rest: placing
/// (inventory), arranging (drag), walking there (through the tunnel if needed), previews, the buddies' random
/// choices. A new piece = one entry in `catalog`.
struct Furniture {
    let id: String
    let name: String
    let symbol: String                    // SF Symbol, for the inventory
    let blurb: String
    /// Default spot of the original scenery: which side of the notch, and how far along it (0…1).
    /// nil: the first free spot when it is placed.
    var usual: (right: Bool, at: CGFloat)? = nil
    /// Total XP (all agents) that unlocks it (0: always there). See BuddyXP.
    var unlockXP: Int = 0
    let actions: [FurnitureAction]
    /// Draws it at `x` (ground `g`) into its own layer; keeps the layers its actions animate in `p.parts`.
    let draw: (_ host: LumiHost, _ c: CALayer, _ p: inout Prop, _ x: CGFloat, _ g: CGFloat) -> Void
}

struct FurnitureAction {
    let id: String
    let name: String
    /// How often a buddy picks it on its own (0: only in a preview, or done together elsewhere).
    var weight: Double = 1
    /// How long it lasts once the buddy is there.
    let duration: Double
    /// Where to stand and which way to look (0: as it comes), from where the buddy is.
    let stand: (_ host: LumiHost, _ p: Prop, _ from: CGFloat) -> (x: CGFloat, look: CGFloat)
    let run: (_ host: LumiHost, _ a: LumiHost.Actor, _ p: Prop) -> Void
    /// Done by two buddies (it walks them itself, returns how long, 0 if it could not start).
    var duo: ((_ host: LumiHost, _ a: LumiHost.Actor, _ b: LumiHost.Actor) -> Double)? = nil
}

extension LumiHost {
    static let classicScenery = ["lamp", "desk", "plant", "bench", "ball"]
    static let placedKey = "buddyPlaced"
    static let sceneryChanged = Notification.Name("buddySceneryChanged")
    static let previewNote = Notification.Name("buddySceneryPreview")

    /// What is out (in the order it was placed); the rest is in the inventory.
    static var placed: [String] {
        get { (IslandModel.defaults.stringArray(forKey: placedKey) ?? classicScenery).filter { furniture($0) != nil } }
        set {
            IslandModel.defaults.set(newValue, forKey: placedKey)
            NotificationCenter.default.post(name: sceneryChanged, object: nil)
        }
    }
    static func furniture(_ id: String) -> Furniture? { catalog.first { $0.id == id } }
    static func action(_ id: String) -> (Furniture, FurnitureAction)? {
        for f in catalog { if let a = f.actions.first(where: { $0.id == id }) { return (f, a) } }
        return nil
    }

    // MARK: Drawing helpers

    func box(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ c: NSColor, _ r: CGFloat = 0.5) -> CALayer {
        let l = CALayer()
        l.frame = CGRect(x: x, y: y, width: w, height: h)
        l.backgroundColor = c.cgColor; l.cornerRadius = r
        return l
    }
    /// A thin bar from (x, y), `len` long, tilted by `angle` (0: straight up).
    func bar(_ x: CGFloat, _ y: CGFloat, _ len: CGFloat, _ w: CGFloat, _ angle: CGFloat, _ c: NSColor) -> CALayer {
        let l = CALayer()
        l.anchorPoint = CGPoint(x: 0.5, y: 1)
        l.bounds = CGRect(x: 0, y: 0, width: w, height: len); l.position = CGPoint(x: x, y: y)
        l.backgroundColor = c.cgColor; l.cornerRadius = w / 2
        l.transform = CATransform3DMakeRotation(angle, 0, 0, 1)
        return l
    }
    func glow(_ x: CGFloat, _ y: CGFloat, _ r: CGFloat, _ c: NSColor, _ alpha: CGFloat) -> CAGradientLayer {
        let g = CAGradientLayer()
        g.type = .radial
        g.colors = [c.withAlphaComponent(alpha).cgColor, c.withAlphaComponent(0).cgColor]
        g.startPoint = CGPoint(x: 0.5, y: 0.5); g.endPoint = CGPoint(x: 1, y: 1)
        g.frame = CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2)
        return g
    }
    static let wood = NSColor(red: 0.62, green: 0.43, blue: 0.3, alpha: 1)
    static let warm = NSColor(red: 1, green: 0.82, blue: 0.45, alpha: 1)
    static var night: Bool { let h = Calendar.current.component(.hour, from: Date()); return h >= 20 || h < 7 }

    /// Where a buddy's hands are (roughly), in the band.
    func hands(_ a: Actor) -> CGPoint {
        CGPoint(x: a.buddy.position.x + dir(a) * a.bw * 0.45, y: a.buddy.position.y - (a.bh + a.leg) / 2 + a.bh * 0.65)
    }
    func head(_ a: Actor) -> CGPoint { CGPoint(x: a.buddy.position.x, y: a.buddy.position.y - (a.bh + a.leg) / 2 - a.size * 0.3) }

    // MARK: Catalog

    static let catalog: [Furniture] = [
        Furniture(id: "lamp", name: "Lampadaire", symbol: "lightbulb.fill", blurb: "Une douce lumière, plus forte le soir.",
                  usual: (false, 0.06), actions: [
            FurnitureAction(id: "lamp", name: "Lever les yeux", duration: 1.8,
                            stand: { _, p, _ in (p.x + 5, 0) }, run: { h, a, p in h.lampLook(a, p) }),
        ]) { h, c, p, x, g in
            let glow = h.glow(x + 5, 8, 14, warm, night ? 0.55 : 0.3)
            let flicker = CABasicAnimation(keyPath: "opacity")
            flicker.fromValue = 0.8; flicker.toValue = 1; flicker.duration = 2.6
            flicker.autoreverses = true; flicker.repeatCount = .infinity
            glow.add(flicker, forKey: "flicker")
            c.addSublayer(glow)
            c.addSublayer(h.box(x - 0.6, 5, 1.2, g - 5, NSColor(white: 0.55, alpha: 1)))
            c.addSublayer(h.box(x - 1, 4, 7.5, 2.2, NSColor(white: 0.72, alpha: 1), 1.1))
            c.addSublayer(h.box(x + 3.6, 6.1, 3, 1.4, warm, 0.7))
            p.parts["glow"] = glow
        },
        Furniture(id: "desk", name: "Bureau", symbol: "laptopcomputer", blurb: "Un bureau et son ordi, pour bosser.",
                  usual: (false, 0.5), actions: [
            FurnitureAction(id: "desk", name: "Taper au clavier", duration: 2.6,
                            stand: { _, p, _ in (p.x, 0) }, run: { h, a, p in h.type(a, p) }),
        ]) { h, c, p, x, g in
            c.addSublayer(h.box(x - 10, g - 8, 20, 1.6, wood))
            c.addSublayer(h.box(x - 9, g - 8, 1.3, 8, wood))
            c.addSublayer(h.box(x + 7.7, g - 8, 1.3, 8, wood))
            c.addSublayer(h.box(x - 5, g - 9.2, 10, 1.3, NSColor(white: 0.75, alpha: 1)))
            c.addSublayer(h.box(x - 4.4, g - 15.6, 8.8, 6.5, NSColor(white: 0.35, alpha: 1), 0.8))
            let screen = h.box(x - 3.7, g - 14.9, 7.4, 5.1, NSColor(red: 0.35, green: 0.65, blue: 1, alpha: 0.85), 0.4)
            for (n, lw) in [4.5, 3.0, 5.2].enumerated() {
                screen.addSublayer(h.box(0.9, 0.9 + CGFloat(n) * 1.3, lw, 0.6, NSColor.white.withAlphaComponent(0.7), 0.3))
            }
            c.addSublayer(screen)
            p.parts["screen"] = screen
        },
        Furniture(id: "plant", name: "Plante", symbol: "leaf.fill", blurb: "Elle se balance, et adore être arrosée.",
                  usual: (false, 0.93), actions: [
            FurnitureAction(id: "plant", name: "Arroser", duration: 2.3,
                            stand: { _, p, _ in (p.x - 9, 1) }, run: { h, a, p in h.water(a, p) }),
        ]) { h, c, p, x, g in
            let leaves = CALayer()
            leaves.bounds = .zero; leaves.position = CGPoint(x: x, y: g - 5)
            for r in [-0.6, 0, 0.6] {
                let leaf = h.box(0, 0, 3.4, 8.5, NSColor(red: 0.35, green: 0.78, blue: 0.45, alpha: 1), 1.7)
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
            c.addSublayer(h.box(x - 3.2, g - 5.5, 6.4, 5.5, NSColor(red: 0.74, green: 0.42, blue: 0.28, alpha: 1), 1.2))
            p.parts["leaves"] = leaves
            p.box = CGRect(x: x - 6, y: g - 14, width: 12, height: 14)      // its leaves have no size of their own
        },
        Furniture(id: "bench", name: "Banc et café", symbol: "cup.and.saucer.fill", blurb: "Pour souffler un peu, un café fumant à côté.",
                  usual: (true, 0.28), actions: [
            FurnitureAction(id: "bench", name: "S'asseoir", duration: 3.2,
                            stand: { _, p, _ in (p.x - 4 + .random(in: -2...2), 0) }, run: { h, a, _ in _ = h.sit(a) }),
            FurnitureAction(id: "mug", name: "Boire un café", duration: 1.8,
                            stand: { _, p, _ in (p.x - 0.5, 1) }, run: { h, a, p in h.sip(a, p) }),
        ]) { h, c, p, x, g in
            c.addSublayer(h.box(x - 11, g - 11, 22, 1.5, wood, 0.6))
            for px in [x - 9.5, x + 8.3] { c.addSublayer(h.box(px, g - 11, 1.2, 11, wood)) }
            c.addSublayer(h.box(x - 11, g - 5.5, 22, 1.8, wood, 0.6))
            let mx = x + 6.5
            c.addSublayer(h.box(mx - 2, g - 9.6, 4, 4.1, NSColor(white: 0.93, alpha: 1), 0.8))
            let handle = CALayer()
            handle.frame = CGRect(x: mx + 1.3, y: g - 8.9, width: 2.4, height: 2.4)
            handle.borderColor = NSColor(white: 0.93, alpha: 1).cgColor; handle.borderWidth = 0.8; handle.cornerRadius = 1.2
            c.addSublayer(handle)
            let steam = CALayer(); steam.frame = c.bounds
            for n in 0..<2 { steam.addSublayer(h.puff(mx + CGFloat(n) * 1.4 - 0.7, g - 10, delay: Double(n) * 0.9, d: 1.8)) }
            c.addSublayer(steam)
            p.parts["steam"] = steam
        },
        Furniture(id: "ball", name: "Ballon", symbol: "soccerball", blurb: "On shoote, et à deux on se fait des passes.",
                  usual: (true, 0.78), actions: [
            FurnitureAction(id: "ball", name: "Shooter", duration: 1.3,
                            stand: { h, p, from in let bx = h.ballX ?? p.x; return from < bx ? (bx - 8, 1) : (bx + 8, -1) },
                            run: { h, a, _ in h.kick(a, h.dir(a)) }),
            FurnitureAction(id: "pass", name: "Passes à deux", weight: 0, duration: 0,
                            stand: { _, p, _ in (p.x, 0) }, run: { _, _, _ in },
                            duo: { h, a, b in h.passBall(a, b, h.generation) }),
        ]) { h, c, p, x, g in
            let ball = CALayer()
            ball.bounds = CGRect(x: 0, y: 0, width: 6, height: 6); ball.position = CGPoint(x: x, y: g - 3)
            ball.backgroundColor = NSColor(white: 0.95, alpha: 1).cgColor; ball.cornerRadius = 3; ball.masksToBounds = true
            ball.addSublayer(h.box(0, 2.2, 6, 1.6, NSColor(red: 1, green: 0.55, blue: 0.25, alpha: 1), 0))
            c.addSublayer(ball)
            p.parts["ball"] = ball
        },

        // New pieces (in the inventory at first).
        Furniture(id: "shelf", name: "Bibliothèque", symbol: "books.vertical.fill", blurb: "Ils y prennent un livre et lisent un moment.",
                  unlockXP: XPCurve.threshold(2), actions: [
            FurnitureAction(id: "read", name: "Lire un livre", duration: 3.6,
                            stand: { _, p, _ in (p.x + 12, -1) }, run: { h, a, p in h.read(a, p) }),
        ]) { h, c, p, x, g in
            let dark = NSColor(red: 0.45, green: 0.3, blue: 0.2, alpha: 1)
            c.addSublayer(h.box(x - 8, g - 17, 16, 17, dark, 0.8))
            c.addSublayer(h.box(x - 6.8, g - 15.8, 13.6, 14.6, NSColor(red: 0.2, green: 0.14, blue: 0.1, alpha: 1), 0.4))
            let colors: [NSColor] = [.systemRed, .systemBlue, .systemYellow, .systemGreen, .systemPurple, .systemOrange, .systemTeal]
            for (row, y) in [g - 11.2, g - 6.2, g - 1.2].enumerated() {
                c.addSublayer(h.box(x - 6.8, y, 13.6, 1, dark, 0))          // the shelf
                var bx = x - 6.3
                for n in 0..<(row == 1 ? 4 : 5) {
                    let bh = CGFloat([3.8, 3.2, 4, 3.5, 2.8][(n + row) % 5]), bw: CGFloat = n % 3 == 2 ? 1.9 : 1.5
                    let book = h.box(bx, y - bh, bw, bh, colors[(n * 2 + row) % colors.count].withAlphaComponent(0.9), 0.3)
                    c.addSublayer(book)
                    if row == 1 && n == 2 { p.parts["book"] = book }
                    bx += bw + 0.5
                }
            }
        },
        Furniture(id: "radio", name: "Radio", symbol: "radio.fill", blurb: "Un bouton, du son : ils dansent.",
                  unlockXP: XPCurve.threshold(3), actions: [
            FurnitureAction(id: "radio", name: "Monter le son", duration: 3.2,
                            stand: { _, p, _ in (p.x - 11, 1) }, run: { h, a, p in h.radio(a, p) }),
        ]) { h, c, p, x, g in
            c.addSublayer(h.bar(x + 4, g - 7.5, 7, 0.6, 0.35, NSColor(white: 0.7, alpha: 1)))     // antenna
            c.addSublayer(h.box(x - 6, g - 7.5, 12, 7.5, NSColor(red: 0.86, green: 0.3, blue: 0.27, alpha: 1), 1.6))
            let grille = h.box(x - 4.8, g - 6.4, 4.8, 4.8, NSColor(white: 0.18, alpha: 1), 2.4)
            c.addSublayer(grille)
            c.addSublayer(h.box(x + 0.9, g - 6.2, 3.6, 1.4, NSColor(red: 1, green: 0.9, blue: 0.6, alpha: 1), 0.5))
            for n in 0..<2 { c.addSublayer(h.box(x + 1.1 + CGFloat(n) * 2, g - 3.6, 1.2, 1.2, NSColor(white: 0.9, alpha: 1), 0.6)) }
            p.parts["grille"] = grille
        },
        Furniture(id: "pouf", name: "Pouf", symbol: "moon.zzz.fill", blurb: "Le coin sieste, avec de vrais Zzz.",
                  unlockXP: XPCurve.threshold(4), actions: [
            FurnitureAction(id: "nap", name: "Faire la sieste", duration: 5.4,
                            stand: { _, p, _ in (p.x, 0) }, run: { h, a, p in h.nap(a, p) }),
        ]) { h, c, p, x, g in
            let cushion = CALayer()
            cushion.anchorPoint = CGPoint(x: 0.5, y: 1)
            cushion.frame = CGRect(x: x - 8.5, y: g - 6.5, width: 17, height: 6.5)
            cushion.backgroundColor = NSColor(red: 0.55, green: 0.4, blue: 0.85, alpha: 1).cgColor; cushion.cornerRadius = 3.2
            cushion.addSublayer(h.box(3, 1, 11, 1.4, NSColor.white.withAlphaComponent(0.25), 0.7))
            c.addSublayer(cushion)
            p.parts["cushion"] = cushion
        },
        Furniture(id: "trampoline", name: "Trampoline", symbol: "figure.gymnastics", blurb: "Trois rebonds, et un salto pour finir.",
                  unlockXP: XPCurve.threshold(5), actions: [
            FurnitureAction(id: "bounce", name: "Rebondir", duration: 2.9,
                            stand: { _, p, _ in (p.x, 0) }, run: { h, a, p in h.bounce(a, p) }),
        ]) { h, c, p, x, g in
            for lx in [x - 9, x + 7.8] { c.addSublayer(h.box(lx, g - 4.2, 1.2, 4.2, NSColor(white: 0.6, alpha: 1))) }
            c.addSublayer(h.box(x - 10, g - 4.8, 20, 1.2, NSColor(white: 0.75, alpha: 1), 0.6))
            let mat = h.box(x - 8.6, g - 4.5, 17.2, 0.9, NSColor(red: 0.2, green: 0.45, blue: 0.95, alpha: 1), 0.4)
            c.addSublayer(mat)
            p.parts["mat"] = mat
        },
        Furniture(id: "telescope", name: "Télescope", symbol: "binoculars.fill", blurb: "On y guette les étoiles filantes.",
                  unlockXP: XPCurve.threshold(6), actions: [
            FurnitureAction(id: "stars", name: "Observer le ciel", duration: 3.4,
                            stand: { _, p, _ in (p.x - 7, 1) }, run: { h, a, p in h.stargaze(a, p) }),
        ]) { h, c, p, x, g in
            let metal = NSColor(white: 0.62, alpha: 1)
            for t in [-0.4, 0.4] { c.addSublayer(h.bar(x + CGFloat(t) * 9, g, 9.5, 0.9, CGFloat(t), metal)) }
            let tube = CALayer()
            tube.bounds = CGRect(x: 0, y: 0, width: 12, height: 2.6); tube.position = CGPoint(x: x + 1, y: g - 9.5)
            tube.backgroundColor = NSColor(red: 0.9, green: 0.88, blue: 0.82, alpha: 1).cgColor; tube.cornerRadius = 1.1
            tube.addSublayer(h.box(9.8, -0.4, 2.2, 3.4, NSColor(white: 0.35, alpha: 1), 0.6))
            tube.transform = CATransform3DMakeRotation(-0.5, 0, 0, 1)
            c.addSublayer(tube)
            p.parts["tube"] = tube
        },
        Furniture(id: "fire", name: "Feu de camp", symbol: "flame.fill", blurb: "Ça crépite : on s'y réchauffe, on y grille un marshmallow.",
                  unlockXP: XPCurve.threshold(7), actions: [
            FurnitureAction(id: "warm", name: "Se réchauffer", duration: 3.2,
                            stand: { _, p, _ in (p.x - 11, 1) }, run: { h, a, p in h.warm(a, p) }),
            FurnitureAction(id: "roast", name: "Griller un marshmallow", duration: 3.8,
                            stand: { _, p, _ in (p.x + 12, -1) }, run: { h, a, p in h.roast(a, p) }),
        ]) { h, c, p, x, g in
            let glow = h.glow(x, g - 4, 13, NSColor.orange, night ? 0.5 : 0.3)
            c.addSublayer(glow)
            for t in [-0.32, 0.32] {
                let log = h.box(0, 0, 11, 1.7, wood, 0.8)
                log.frame = CGRect(x: x - 5.5, y: g - 1.9, width: 11, height: 1.7)
                log.transform = CATransform3DMakeRotation(CGFloat(t), 0, 0, 1)
                c.addSublayer(log)
            }
            let flames = CALayer(); flames.frame = c.bounds
            for (dx, fh, col) in [(-2.2, 5.0, NSColor.systemOrange), (2.2, 4.4, NSColor.systemOrange), (0, 7.5, NSColor.systemOrange),
                                  (0, 4.5, NSColor.systemYellow)] as [(CGFloat, CGFloat, NSColor)] {
                let f = CALayer()
                f.anchorPoint = CGPoint(x: 0.5, y: 1)
                f.bounds = CGRect(x: 0, y: 0, width: 3.4, height: fh); f.position = CGPoint(x: x + dx, y: g - 1.6)
                f.backgroundColor = col.cgColor; f.cornerRadius = 1.7
                let fl = CAKeyframeAnimation(keyPath: "transform.scale.y")
                fl.values = [1, 0.75, 1.15, 0.85, 1]; fl.duration = .random(in: 0.5...0.8); fl.repeatCount = .infinity
                let sw = CAKeyframeAnimation(keyPath: "transform.rotation.z")
                sw.values = [0, 0.15, -0.12, 0]; sw.duration = .random(in: 0.7...1.1); sw.repeatCount = .infinity
                f.add(fl, forKey: "flicker"); f.add(sw, forKey: "sway")
                flames.addSublayer(f)
            }
            c.addSublayer(flames)
            p.parts["glow"] = glow; p.parts["flames"] = flames
            p.box = CGRect(x: x - 7, y: g - 10, width: 14, height: 10)
        },
        Furniture(id: "arcade", name: "Borne d'arcade", symbol: "gamecontroller.fill", blurb: "Une partie endiablée… et un GG.",
                  unlockXP: XPCurve.threshold(8), actions: [
            FurnitureAction(id: "play", name: "Faire une partie", duration: 3.4,
                            stand: { _, p, _ in (p.x, 0) }, run: { h, a, p in h.play(a, p) }),
        ]) { h, c, p, x, g in
            c.addSublayer(h.box(x - 5.5, g - 18, 11, 18, NSColor(red: 0.3, green: 0.18, blue: 0.5, alpha: 1), 1))
            c.addSublayer(h.box(x - 5.5, g - 18, 11, 2.4, NSColor(red: 1, green: 0.35, blue: 0.65, alpha: 1), 1))
            let screen = h.box(x - 4, g - 14.8, 8, 6, NSColor(red: 0.1, green: 0.8, blue: 0.75, alpha: 1), 0.6)
            for n in 0..<3 { screen.addSublayer(h.box(1 + CGFloat(n) * 2.3, 2 + CGFloat(n % 2) * 1.5, 1.3, 1.3, NSColor.white.withAlphaComponent(0.8), 0.3)) }
            c.addSublayer(screen)
            c.addSublayer(h.box(x - 6, g - 8.4, 12, 1.8, NSColor(white: 0.25, alpha: 1), 0.5))
            c.addSublayer(h.bar(x - 2.5, g - 8.4, 2.2, 0.7, 0, NSColor(white: 0.8, alpha: 1)))
            c.addSublayer(h.box(x + 1.2, g - 9.4, 1.3, 1, NSColor.systemRed, 0.5))
            c.addSublayer(h.box(x + 3, g - 9.4, 1.3, 1, NSColor.systemYellow, 0.5))
            let pulse = CAKeyframeAnimation(keyPath: "opacity")
            pulse.values = [1, 0.8, 1]; pulse.duration = 1.6; pulse.repeatCount = .infinity
            screen.add(pulse, forKey: "idle")
            p.parts["screen"] = screen
        },
    ]

    // MARK: Engine

    /// Builds what is placed: at its saved spot, else its usual one, else the first free one (then kept).
    func buildFurniture(_ root: CALayer, notch: ClosedRange<CGFloat>, left: ClosedRange<CGFloat>, right: ClosedRange<CGFloat>) {
        let g = ground
        var saved = Self.savedScenery
        var fresh = false
        for id in Self.placed {
            guard let f = Self.furniture(id) else { continue }
            var x: CGFloat
            if let s = saved[id] { x = fit(sceneryMid + s) }
            else if let u = f.usual { let z = u.right ? right : left; x = z.lowerBound + (z.upperBound - z.lowerBound) * u.at }
            else { x = freeSpot(); saved[id] = x - sceneryMid; fresh = true }
            if id == "ball" { x = fit(ballX ?? x); ballX = x }
            let c = CALayer(); c.frame = bounds; c.zPosition = 1
            var p = Prop(x: x)
            f.draw(self, c, &p, x, g)
            p.root = c
            root.addSublayer(c)
            props[id] = p
        }
        if fresh { Self.savedScenery = saved }
    }

    /// The allowed spot farthest from everything already out.
    func freeSpot() -> CGFloat {
        let taken = props.values.map(\.x) + (ballX.map { [$0] } ?? [])
        var best = sceneryZones.first?.lowerBound ?? bounds.midX, score: CGFloat = -1
        for z in sceneryZones {
            for x in stride(from: z.lowerBound, through: z.upperBound, by: 3) {
                let d = taken.map { abs($0 - x) }.min() ?? .infinity
                if d > score { score = d; best = x }
            }
        }
        return best
    }

    /// The actions out in the band (solo ones: done together ones have their own moments).
    func soloActions() -> [(Furniture, FurnitureAction)] {
        Self.placed.compactMap { Self.furniture($0) }.filter { props[$0.id] != nil }
            .flatMap { f in f.actions.filter { $0.duo == nil }.map { (f, $0) } }
    }

    /// Goes to a piece of furniture (a random one, more often on its own side) and does one of its actions.
    func useProp(_ a: Actor) -> Double { useProp(a, nil) }
    func useProp(_ a: Actor, _ only: String?) -> Double {
        guard let wd = world, !props.isEmpty else { return walk(a) }
        let left = a.buddy.position.x < wd.notch.lowerBound
        let all = soloActions().filter { only == nil ? $0.1.weight > 0 : $0.1.id == only }
        let mine = all.filter { (props[$0.0.id]!.x < wd.notch.lowerBound) == left }
        let pool = only == nil && Double.random(in: 0..<1) < 0.8 && !mine.isEmpty ? mine : all
        var r = Double.random(in: 0..<max(0.001, pool.reduce(0) { $0 + max($1.1.weight, 0.001) }))
        var pick = pool.first
        for c in pool { if r < max(c.1.weight, 0.001) { pick = c; break }; r -= max(c.1.weight, 0.001) }
        guard let (f, act) = pick, let p = props[f.id] else { return walk(a) }
        let (spot, look) = act.stand(self, p, a.buddy.position.x)
        // On the other side: through the tunnel first.
        let crossing = (spot < wd.notch.lowerBound) != left
        let d1 = crossing ? tunnel(a, to: spot) : walk(a, to: spot)
        let gen = generation
        later(d1 + 0.1, gen) {
            if look != 0 { self.face(a, look) }
            act.run(self, a, self.props[f.id] ?? p)
        }
        return d1 + 0.1 + act.duration
    }

    /// Inventory "Voir": a buddy goes and does `id` now (or as soon as it is done with what it is doing).
    func preview(_ id: String) {
        guard world != nil, !closing, let (f, act) = Self.action(id), props[f.id] != nil else { return }
        let now = CACurrentMediaTime()
        func wait(_ b: Actor) -> Double { max(0, max(busyUntil[b.key] ?? 0, engagedUntil[b.key] ?? 0) - now) }
        let ready = actors.values.filter { $0.buddy.superlayer != nil }.sorted { wait($0) < wait($1) }
        guard let a = ready.first else { return }
        let b = act.duo != nil ? ready.dropFirst().first : nil
        if act.duo != nil && b == nil { return }
        let start = max(wait(a), b.map(wait) ?? 0) + 0.05
        let gen = generation
        engage([a] + (b.map { [$0] } ?? []), for: start + 30)     // its own life waits; the action sets the real end
        later(start, gen) {
            var d: Double
            if let duo = act.duo, let b {
                self.engagedUntil[a.key] = 0; self.engagedUntil[b.key] = 0
                d = duo(self, a, b)
                if d <= 0 { d = self.useProp(a, "ball") }          // no room for passes there: a kick
                self.label(act.name, under: a, for: d)
            } else {
                d = self.useProp(a, id)
                self.engage([a], for: d)
                self.later(max(0, d - act.duration), gen) { self.label(act.name, under: a, for: act.duration) }
            }
            if let b, act.duo == nil { self.engagedUntil[b.key] = 0 }
        }
    }

    // MARK: Actions

    func lampLook(_ a: Actor, _ p: Prop) {
        let up = -a.bh * 0.14
        a.eyes.forEach { $0.add(keys("position.y", [0, up, up, 0], [0, 0.2, 0.8, 1], 1.8, additive: true), forKey: "up") }
        p.parts["glow"]?.add(keys("transform.scale", [1, 1.35, 1.1, 1.3, 1], nil, 1.8), forKey: "bright")
    }

    func type(_ a: Actor, _ p: Prop) {
        let tap = CABasicAnimation(keyPath: "position.y")
        tap.fromValue = 0; tap.toValue = -a.size * 0.05; tap.isAdditive = true   // from 0: additive on the model value
        tap.duration = 0.09; tap.autoreverses = true; tap.repeatDuration = 2.6
        a.buddy.add(tap, forKey: "type")
        a.legs.forEach { $0.add(keys("transform.rotation.z", [0, 0.12, -0.08, 0.12, 0], nil, 0.5), forKey: "fidget") }
        let flick = keys("opacity", [0.85, 1, 0.55, 1, 0.75, 1], nil, 0.65)
        flick.repeatCount = 4
        p.parts["screen"]?.add(flick, forKey: "flick")
    }

    func water(_ a: Actor, _ plant: Prop) {
        guard let root = layer else { return }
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
        later(0.9, generation) {
            plant.parts["leaves"]?.add(self.keys("transform.scale", [1, 1.35, 0.92, 1.06, 1], nil, 0.8), forKey: "perk")
            self.float("✦", at: CGPoint(x: plant.x + 3, y: self.ground - 14), color: NSColor(red: 1, green: 0.9, blue: 0.4, alpha: 1))
        }
    }

    func sip(_ a: Actor, _ bench: Prop) {
        let back = -dir(a) * 0.3
        a.body.add(keys("transform.rotation.z", [0, back, back, 0], [0, 0.25, 0.75, 1], 1.6), forKey: "sip")
        a.eyes.forEach { $0.add(keys("transform.scale.y", [1, 0.15, 0.15, 1], [0, 0.25, 0.75, 1], 1.6), forKey: "savour") }
        if let steam = bench.parts["steam"] {
            let mx = bench.x + 6.5
            for n in 0..<3 {
                let p = puff(mx + CGFloat(n - 1) * 1.3, ground - 10, delay: Double(n) * 0.15, d: 1.2, once: true)
                steam.addSublayer(p)
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.6) { p.removeFromSuperlayer() }
            }
        }
        float("♥", at: CGPoint(x: a.buddy.position.x, y: a.buddy.position.y - a.bh * 0.9), color: NSColor.systemPink, delay: 0.5)
    }

    /// Takes a book off the shelf, turns round and reads (pages turning), has an idea, puts it back.
    func read(_ a: Actor, _ shelf: Prop) {
        guard let root = layer else { return }
        let gen = generation
        a.body.add(keys("transform.scale.y", [1, 1.15, 1], nil, 0.5), forKey: "reach")
        let spine = shelf.parts["book"]
        later(0.4, gen) {
            spine?.opacity = 0
            self.face(a, 1)
            let book = CALayer()
            book.bounds = CGRect(x: 0, y: 0, width: 5, height: 3.6); book.zPosition = 4
            book.backgroundColor = NSColor(red: 0.95, green: 0.93, blue: 0.86, alpha: 1).cgColor; book.cornerRadius = 0.5
            book.borderColor = NSColor.systemBlue.cgColor; book.borderWidth = 0.6
            book.addSublayer(self.box(2.3, 0.3, 0.4, 3, NSColor(white: 0.6, alpha: 1), 0))
            book.position = self.hands(a)
            root.addSublayer(book)
            let flip = self.keys("transform.scale.x", [1, -1, 1], nil, 0.5)
            flip.beginTime = CACurrentMediaTime() + 0.8; flip.repeatCount = 3
            book.add(flip, forKey: "pages")
            a.eyes.forEach { $0.add(self.keys("position.y", [0, a.bh * 0.08, a.bh * 0.08, 0], [0, 0.1, 0.9, 1], 2.8, additive: true), forKey: "down") }
            self.later(2.5, gen) { self.float("💡", at: self.head(a), color: .systemYellow) }
            self.later(3.0, gen) { book.removeFromSuperlayer(); spine?.opacity = 1 }
            DispatchQueue.main.asyncAfter(deadline: .now() + 3.5) { book.removeFromSuperlayer(); spine?.opacity = 1 }
        }
    }

    /// Turns the knob: the radio jumps to the beat, notes fly out, and it dances.
    func radio(_ a: Actor, _ p: Prop) {
        a.buddy.add(keys("position.y", [0, -a.size * 0.15, 0], nil, 0.3, additive: true), forKey: "press")
        let gen = generation
        later(0.35, gen) {
            let beat = CABasicAnimation(keyPath: "position.y")
            beat.fromValue = 0; beat.toValue = -1.2; beat.isAdditive = true
            beat.duration = 0.21; beat.autoreverses = true; beat.repeatCount = 6
            p.root?.add(beat, forKey: "beat")
            p.parts["grille"]?.add(self.keys("transform.scale", [1, 1.2, 1], nil, 0.42), forKey: "boom")
            for n in 0..<6 {
                self.float(n % 2 == 0 ? "♪" : "♫", at: CGPoint(x: p.x + .random(in: -4...4), y: self.ground - 10),
                           color: [NSColor.systemPink, .systemYellow, .systemTeal][n % 3], delay: Double(n) * 0.42)
            }
            _ = self.dance(a)
        }
    }

    /// Sinks into the pouf, dozes off (Zzz), wakes with a start.
    func nap(_ a: Actor, _ p: Prop) {
        let d = 5.0, ts: [NSNumber] = [0, 0.08, 0.9, 1]
        let down = a.leg * 0.7
        a.body.add(keys("position.y", [0, down, down, 0], ts, d, additive: true), forKey: "sit")
        a.legs.forEach {
            $0.add(keys("position.y", [0, down, down, 0], ts, d, additive: true), forKey: "sit")
            $0.add(keys("transform.rotation.z", [0, -1.4, -1.4, 0], ts, d), forKey: "sitLegs")
        }
        a.body.add(keys("transform.rotation.z", [0, 0, -dir(a) * 0.2, -dir(a) * 0.2, 0], [0, 0.15, 0.25, 0.88, 1], d), forKey: "doze")
        a.eyes.forEach { $0.add(keys("transform.scale.y", [1, 0.1, 0.1, 1.3, 1], [0, 0.15, 0.88, 0.92, 1], d), forKey: "sleep") }
        p.parts["cushion"]?.add(keys("transform.scale.y", [1, 0.72, 0.72, 1.08, 1], [0, 0.08, 0.88, 0.94, 1], d), forKey: "squash")
        for n in 0..<3 { float("z", at: head(a), color: NSColor.white.withAlphaComponent(0.9), delay: 1 + Double(n) * 1.1) }
        later(d - 0.45, generation) { self.float("!", at: self.head(a), color: .systemYellow) }
    }

    /// Three bounces, higher and higher, the last one with a somersault; the mat gives under its feet.
    func bounce(_ a: Actor, _ p: Prop) {
        let s = a.size
        let ys: [Any] = [0, a.leg * 0.3, -s * 0.9, 0, -s * 1.3, 0, -s * 1.8, 0, a.leg * 0.2, 0]
        let ts: [NSNumber] = [0, 0.06, 0.2, 0.33, 0.48, 0.62, 0.8, 0.93, 0.96, 1]
        a.buddy.add(keys("position.y", ys, ts, 2.8, additive: true), forKey: "bounce")
        a.body.add(keys("transform.scale.y", [1, 0.8, 1.1, 0.8, 1.1, 0.8, 1.1, 0.8, 0.9, 1], ts, 2.8), forKey: "squash")
        p.parts["mat"]?.add(keys("position.y", [0, 1.6, 0, 1.6, 0, 1.6, 0, 1.6, 0, 0], [0, 0.06, 0.15, 0.33, 0.4, 0.62, 0.7, 0.93, 0.97, 1], 2.8, additive: true), forKey: "give")
        let flipT = CABasicAnimation(keyPath: "transform.rotation.z")
        flipT.fromValue = 0; flipT.toValue = -dir(a) * 2 * .pi; flipT.duration = 0.5
        flipT.beginTime = CACurrentMediaTime() + 2.8 * 0.66
        flipT.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        a.buddy.add(flipT, forKey: "flip")
        float("✦", at: CGPoint(x: a.buddy.position.x, y: 4), color: .systemYellow, delay: 2.2)
    }

    /// Looks through the telescope; a shooting star crosses the sky; it jumps for joy.
    func stargaze(_ a: Actor, _ p: Prop) {
        guard let root = layer else { return }
        a.body.add(keys("transform.rotation.z", [0, -dir(a) * 0.18, -dir(a) * 0.18, 0], [0, 0.15, 0.8, 1], 2.6), forKey: "lean")
        let up = -a.bh * 0.12
        a.eyes.forEach { $0.add(keys("position.y", [0, up, up, 0], [0, 0.15, 0.8, 1], 2.6, additive: true), forKey: "up") }
        p.parts["tube"]?.add(keys("transform.rotation.z", [-0.5, -0.62, -0.42, -0.5], nil, 2.4), forKey: "sweep")
        let star = CALayer()
        star.bounds = CGRect(x: 0, y: 0, width: 9, height: 1.2); star.cornerRadius = 0.6; star.zPosition = 0
        star.backgroundColor = NSColor.white.cgColor; star.opacity = 0
        let x0 = p.x - 50, x1 = p.x + 40
        star.position = CGPoint(x: x1, y: 9)
        star.transform = CATransform3DMakeRotation(0.2, 0, 0, 1)
        let move = CABasicAnimation(keyPath: "position"); move.fromValue = NSValue(point: CGPoint(x: x0, y: 2)); move.toValue = NSValue(point: CGPoint(x: x1, y: 10))
        let fade = CAKeyframeAnimation(keyPath: "opacity"); fade.values = [0, 1, 1, 0]; fade.keyTimes = [0, 0.15, 0.7, 1]
        let gr = CAAnimationGroup(); gr.animations = [move, fade]; gr.duration = 0.8; gr.beginTime = CACurrentMediaTime() + 1.2
        star.add(gr, forKey: "shoot")
        root.addSublayer(star)
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.2) { star.removeFromSuperlayer() }
        later(2.6, generation) {
            self.face(a, -self.dir(a))
            _ = self.hop(a)
            self.float("✦", at: self.head(a), color: .systemYellow)
        }
    }

    /// Sits by the fire, warms up (the flames rise, sparks fly), a contented heart.
    func warm(_ a: Actor, _ p: Prop) {
        _ = sit(a)
        p.parts["flames"]?.add(keys("transform.scale", [1, 1.2, 1.1, 1.2, 1], nil, 3), forKey: "rise")
        p.parts["glow"]?.add(keys("opacity", [1, 1.6, 1.3, 1], nil, 3), forKey: "bright")
        sparks(p, count: 5)
        float("♥", at: head(a), color: .systemPink, delay: 1.8)
    }

    /// A stick, a marshmallow over the flames: white, golden, toasted. Eaten.
    func roast(_ a: Actor, _ p: Prop) {
        guard let root = layer else { return }
        let h = hands(a)
        let tip = CGPoint(x: p.x + 1.5, y: ground - 8)
        let stick = bar(h.x, h.y, hypot(tip.x - h.x, tip.y - h.y), 0.6, atan2(tip.x - h.x, h.y - tip.y), Self.wood)
        stick.zPosition = 4
        let mallow = box(tip.x - 1.5, tip.y - 1.3, 3, 2.6, NSColor.white, 1)
        mallow.zPosition = 4
        root.addSublayer(stick); root.addSublayer(mallow)
        let toast = CAKeyframeAnimation(keyPath: "backgroundColor")
        toast.values = [NSColor.white, NSColor(red: 0.95, green: 0.8, blue: 0.5, alpha: 1), NSColor(red: 0.75, green: 0.5, blue: 0.25, alpha: 1)].map(\.cgColor)
        toast.duration = 2.6; toast.fillMode = .forwards; toast.isRemovedOnCompletion = false
        mallow.add(toast, forKey: "toast")
        let wobble = keys("transform.rotation.z", [0, 0.06, -0.06, 0], nil, 0.9); wobble.repeatCount = 3
        stick.add(wobble, forKey: "wobble")
        sparks(p, count: 3)
        later(2.9, generation) {
            stick.removeFromSuperlayer(); mallow.removeFromSuperlayer()
            a.body.add(self.keys("transform.scale.y", [1, 0.9, 1.05, 1], nil, 0.5), forKey: "yum")
            self.float("♥", at: self.head(a), color: .systemPink)
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 3.5) { stick.removeFromSuperlayer(); mallow.removeFromSuperlayer() }
    }

    func sparks(_ p: Prop, count: Int) {
        guard let root = layer else { return }
        for n in 0..<count {
            let s = CALayer()
            s.bounds = CGRect(x: 0, y: 0, width: 1.2, height: 1.2); s.cornerRadius = 0.6; s.zPosition = 3
            s.backgroundColor = NSColor.systemYellow.cgColor; s.opacity = 0
            let y0 = ground - 6, x0 = p.x + .random(in: -2...2)
            s.position = CGPoint(x: x0, y: y0 - 12)
            let rise = CABasicAnimation(keyPath: "position")
            rise.fromValue = NSValue(point: CGPoint(x: x0, y: y0)); rise.toValue = NSValue(point: CGPoint(x: x0 + .random(in: -5...5), y: y0 - 12))
            let fade = CAKeyframeAnimation(keyPath: "opacity"); fade.values = [0, 1, 0]
            let g = CAAnimationGroup(); g.animations = [rise, fade]; g.duration = 0.9
            g.beginTime = CACurrentMediaTime() + Double(n) * 0.45
            s.add(g, forKey: "spark")
            root.addSublayer(s)
            DispatchQueue.main.asyncAfter(deadline: .now() + Double(n) * 0.45 + 1) { s.removeFromSuperlayer() }
        }
    }

    /// Hammers the buttons, the screen goes wild, then a win: GG.
    func play(_ a: Actor, _ p: Prop) {
        let tap = CABasicAnimation(keyPath: "position.y")
        tap.fromValue = 0; tap.toValue = -a.size * 0.06; tap.isAdditive = true
        tap.duration = 0.07; tap.autoreverses = true; tap.repeatDuration = 2.4
        a.buddy.add(tap, forKey: "type")
        a.body.add(keys("transform.rotation.z", [0, 0.1, -0.1, 0.12, -0.08, 0], nil, 2.4), forKey: "lean")
        let wild = CAKeyframeAnimation(keyPath: "backgroundColor")
        wild.values = [NSColor.systemTeal, .systemPink, .systemYellow, .systemGreen, .systemPurple, .systemTeal].map(\.cgColor)
        wild.duration = 0.6; wild.repeatCount = 4
        p.parts["screen"]?.add(wild, forKey: "wild")
        later(2.5, generation) {
            _ = self.spin(a)
            self.float("GG", at: self.head(a), color: .systemYellow)
        }
    }
}
