import AppKit

/// "Arranger le décor" (right-click on the open island, or the inventory): the user drags what is out (see
/// BuddyFurniture) along the top band. They stay out of the notch and out of the closed island's reach
/// (the zones), and keep their spot, saved as an offset from the notch, across openings and restarts.
extension LumiHost {
    static let sceneryKey = "buddyScenery"
    static let sceneryReset = Notification.Name("buddySceneryReset")
    /// What one can move: all that is out, the ball first (it wins when they overlap).
    var movableProps: [String] { Self.placed.sorted { a, _ in a == "ball" }.filter { props[$0] != nil } }

    /// Saved spots: offset from the notch's middle, per prop.
    static var savedScenery: [String: CGFloat] {
        get { (IslandModel.defaults.dictionary(forKey: sceneryKey) as? [String: Double] ?? [:]).mapValues { CGFloat($0) } }
        set { IslandModel.defaults.set(newValue.mapValues { Double($0) }, forKey: sceneryKey) }
    }
    static func resetScenery() {
        IslandModel.defaults.removeObject(forKey: sceneryKey)
        IslandModel.defaults.removeObject(forKey: placedKey)
        NotificationCenter.default.post(name: sceneryReset, object: nil)
    }

    var sceneryMid: CGFloat { world.map { ($0.notch.lowerBound + $0.notch.upperBound) / 2 } ?? bounds.midX }
    /// The nearest spot a prop may stand on.
    func fit(_ x: CGFloat) -> CGFloat {
        guard !sceneryZones.isEmpty else { return x }
        return sceneryZones.map { min(max(x, $0.lowerBound), $0.upperBound) }.min { abs($0 - x) < abs($1 - x) } ?? x
    }

    /// Where a prop is drawn, a little larger to grab.
    func propFrame(_ name: String) -> CGRect? {
        if name == "ball" { return props["ball"]?.parts["ball"]?.frame.insetBy(dx: -4, dy: -4) }
        guard let p = props[name], let c = p.root else { return nil }
        // Built with its own outline: moved along since (the container's offset).
        if let b = p.box { return b.offsetBy(dx: c.position.x - bounds.midX, dy: 0).insetBy(dx: -3, dy: -3) }
        var box = CGRect.null
        // Its drawn parts only: not the glow, nor holders as big as the band (steam, flames).
        for l in c.sublayers ?? [] where !(l is CAGradientLayer) && l.frame.width > 0 && l.frame.height > 0
            && l.frame.width < bounds.width / 2 {
            box = box.union(c.convert(l.frame, to: c.superlayer))
        }
        return box.isNull ? nil : box.insetBy(dx: -3, dy: -3)
    }
    func propAt(_ p: CGPoint) -> String? { movableProps.first { propFrame($0)?.contains(p) == true } }

    /// Dashed outlines around what can be moved, while arranging.
    func showOutlines() {
        outlines.forEach { $0.removeFromSuperlayer() }
        outlines = []
        guard arranging, world != nil, let root = layer else { return }
        for name in movableProps {
            guard let f = propFrame(name) else { continue }
            let o = CAShapeLayer()
            o.path = CGPath(roundedRect: f, cornerWidth: 3, cornerHeight: 3, transform: nil)
            o.fillColor = NSColor.white.withAlphaComponent(0.06).cgColor
            o.strokeColor = NSColor.white.withAlphaComponent(0.7).cgColor
            o.lineWidth = 0.8; o.lineDashPattern = [2, 2]; o.zPosition = 5
            root.addSublayer(o)
            outlines.append(o)
        }
    }

    /// Puts a prop at `x` (the ball rolls nowhere: it is just there).
    func moveProp(_ name: String, to x: CGFloat) {
        guard let p = props[name] else { return }
        let dx = x - p.x
        set(layer ?? CALayer()) {
            if name == "ball", let ball = p.parts["ball"] {
                ball.removeAllAnimations()
                ball.position.x = x; ballX = x
            } else {
                p.root?.position.x += dx
            }
        }
        props[name]?.x = x
        showOutlines()
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { world != nil }
    override func mouseDown(with e: NSEvent) {
        if !arranging, world != nil, propAt(convert(e.locationInWindow, from: nil)) != nil { openInventory?(); return }
        guard arranging, world != nil else { return super.mouseDown(with: e) }
        let p = convert(e.locationInWindow, from: nil)
        guard let name = propAt(p), let x = props[name]?.x else { return }
        dragging = (name, p.x - x)
        NSCursor.closedHand.push()
    }
    override func mouseDragged(with e: NSEvent) {
        guard let d = dragging, let first = sceneryZones.first, let last = sceneryZones.last else { return super.mouseDragged(with: e) }
        let p = convert(e.locationInWindow, from: nil)
        // Free while dragged (it may cross over the notch), it lands on the nearest allowed spot.
        moveProp(d.name, to: min(max(p.x - d.grab, first.lowerBound), last.upperBound))
    }
    override func mouseUp(with e: NSEvent) {
        guard let d = dragging, let x = props[d.name]?.x else { return super.mouseUp(with: e) }
        dragging = nil
        NSCursor.pop()
        let spot = fit(x)
        moveProp(d.name, to: spot)
        Self.savedScenery[d.name] = spot - sceneryMid
        window?.invalidateCursorRects(for: self)
    }
    override func resetCursorRects() {
        guard world != nil, arranging || openInventory != nil else { return }
        for name in movableProps { if let f = propFrame(name) { addCursorRect(f, cursor: arranging ? .openHand : .pointingHand) } }
    }
}
