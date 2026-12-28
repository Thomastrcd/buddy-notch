import AppKit
import SwiftUI

/// Launch animation for a new agent session, starring its buddy: a portal opens on the island's floor,
/// the buddy hops out, lands with a squash and a puff of dust, looks around, blinks, does a happy hop,
/// then leaps up into the notch where the buddies live. A pure function of the time since the session
/// appeared (one TimelineView); the buddy is drawn like the walking ones (body, eyes, cheeks, legs).
struct ArrivalView: View {
    @ObservedObject var m: IslandModel

    var body: some View {
        if let a = m.arrival {
            TimelineView(.animation) { tl in
                let t = tl.date.timeIntervalSince(a.at)
                let color = Color(nsColor: LumiHost.color(a.agent))
                GeometryReader { g in
                    let ground = g.size.height - 14
                    let home = CGFloat(58)
                    ZStack(alignment: .topLeading) {
                        portal(t, color).position(x: home, y: ground)
                        dust(t, color, x: home, ground: ground)
                        buddy(t, color, size: g.size, home: home, ground: ground)
                        title(a, t, color)
                            .padding(.leading, 116)
                            .frame(width: g.size.width, height: g.size.height - m.notchH, alignment: .leading)
                            .offset(y: m.notchH)
                    }
                }
            }
            .allowsHitTesting(false)
        }
    }

    // MARK: Pieces

    /// A glowing hole on the floor that opens, lets the buddy out and closes.
    private func portal(_ t: Double, _ c: Color) -> some View {
        let open = ease(p(t, 0, 0.3)) * (1 - ease(p(t, 0.8, 1.05)))
        return ZStack {
            Ellipse().fill(RadialGradient(colors: [c.opacity(0.9), c.opacity(0)], center: .center, startRadius: 0, endRadius: 34))
                .frame(width: 80, height: 26).blur(radius: 3)
            Ellipse().fill(Color.black).frame(width: 46, height: 11)
            Ellipse().stroke(c, lineWidth: 2).frame(width: 46, height: 11).shadow(color: c, radius: 4)
            // Swirl of sparks around the rim.
            ForEach(0..<6, id: \.self) { i in
                let ang = t * 5 + Double(i) / 6 * 2 * .pi
                Circle().fill(i % 2 == 0 ? .white : c).frame(width: 2.5, height: 2.5)
                    .offset(x: cos(ang) * 24, y: sin(ang) * 6)
            }
        }
        .scaleEffect(x: open, y: open)
        .opacity(open > 0.01 ? 1 : 0)
    }

    /// Puffs on landing, sliding out along the floor.
    private func dust(_ t: Double, _ c: Color, x: CGFloat, ground: CGFloat) -> some View {
        let q = p(t, 0.78, 1.25)
        return ZStack {
            ForEach(0..<6, id: \.self) { i in puff(i, q, c, x: x, ground: ground) }
        }
        .opacity(q > 0 && q < 1 ? 1 - q : 0)
    }

    private func puff(_ i: Int, _ q: Double, _ c: Color, x: CGFloat, ground: CGFloat) -> some View {
        let row = Double(i / 2)
        let side: CGFloat = i % 2 == 0 ? -1 : 1
        let spread: Double = 1 + row * 0.35
        let d = CGFloat(10 + 22 * ease(q) * spread)
        let lift = CGFloat(6 * sin(Double.pi * q) * (1 + row))
        let r = CGFloat(5 - row)
        return Circle().fill(i < 2 ? c.opacity(0.8) : Color.white.opacity(0.7))
            .frame(width: r, height: r)
            .position(x: x + side * d, y: ground - 2 - lift)
    }

    private func buddy(_ t: Double, _ c: Color, size: CGSize, home: CGFloat, ground: CGFloat) -> some View {
        // Feet position, squash / stretch, eyes and legs for the moment t.
        var x = home, y = ground + 40, sx: CGFloat = 1, sy: CGFloat = 1, legs = 0.0, scale: CGFloat = 1
        var look: CGFloat = 0, blink = false, below = true
        let top = ground - 36
        switch t {
        case ..<0.25: y = ground + 40
        case ..<0.55:                       // springs out of the portal, stretched
            let k = ease(p(t, 0.25, 0.55)); y = ground + 40 - (ground + 40 - top) * CGFloat(k)
            sx = 0.86; sy = 1.2; legs = 18
        case ..<0.8:                        // falls back onto the floor
            let k = p(t, 0.55, 0.8); y = top + (ground - top) * CGFloat(k * k)
            sx = 0.94; sy = 1.08; legs = -14; below = false
        case ..<1.05:                       // landing squash, then a wobble
            y = ground; below = false
            let b = p(t, 0.8, 1.05)
            let w = exp(-5 * b) * cos(16 * b)
            sx = 1 + 0.28 * CGFloat(w); sy = 1 - 0.3 * CGFloat(w)
        case ..<1.75:                       // looks left, right, back; blinks
            y = ground; below = false
            let k = p(t, 1.05, 1.6)
            look = CGFloat(-sin(k * 2 * .pi))
            blink = t > 1.62 && t < 1.7
        case ..<2.1:                        // happy hop
            below = false
            let k = p(t, 1.75, 2.1)
            y = ground - CGFloat(12 * sin(.pi * k)); legs = 16 * sin(k * 2 * .pi)
            sy = k < 0.15 ? 0.82 : 1.05
        case ..<2.3:                        // crouches before the big leap
            y = ground; below = false; sy = 0.78; sx = 1.18
        default:                            // leaps up into the notch, shrinking to a notch buddy's size
            below = false
            let k = ease(p(t, 2.3, 2.78))
            let tx = size.width / 2 - m.notchW / 2 - 26, ty = m.notchH * 0.62
            x = home + (tx - home) * CGFloat(k)
            y = ground + (ty - ground) * CGFloat(k) - CGFloat(28 * sin(.pi * k))
            scale = 1 - 0.55 * CGFloat(k); sy = 1.12; sx = 0.92; legs = -20
        }
        let bw: CGFloat = 28, bh: CGFloat = 24, leg: CGFloat = 12
        return BuddyFigure(color: c, bw: bw, bh: bh, leg: leg, look: look, blink: blink, legs: legs)
            .scaleEffect(x: sx * scale, y: sy * scale, anchor: .bottom)
            .frame(width: bw * 1.4, height: bh + leg)
            .position(x: x, y: y - (bh + leg) / 2)
            // Still inside the portal: hide what is under the floor.
            .mask(alignment: .top) {
                Rectangle().frame(height: below ? ground : 10_000)
            }
    }

    private func title(_ a: Arrival, _ t: Double, _ c: Color) -> some View {
        let e = ease(p(t, 0.85, 1.3))
        return VStack(alignment: .leading, spacing: 3) {
            Text("\(a.name) débarque !")
                .font(.system(size: 15, weight: .bold)).foregroundColor(.white).lineLimit(1)
            HStack(spacing: 6) {
                Circle().fill(c).frame(width: 6, height: 6).shadow(color: c, radius: 3)
                Text(a.project.isEmpty ? "Nouvelle session" : a.project)
                    .font(.system(size: 12, weight: .medium)).foregroundColor(secondary).lineLimit(1)
            }
        }
        .offset(x: (1 - e) * -16)
        .opacity(e)
    }

    // MARK: Curves

    private func p(_ t: Double, _ a: Double, _ b: Double) -> Double { min(1, max(0, (t - a) / (b - a))) }
    private func ease(_ x: Double) -> Double { 1 - pow(1 - min(1, max(0, x)), 3) }
}

/// The buddy, drawn in SwiftUI like the CALayer walkers: round body in the agent's colour, two eyes,
/// pink cheeks and white legs swinging from the hip.
struct BuddyFigure: View {
    let color: Color
    var bw: CGFloat = 28, bh: CGFloat = 24, leg: CGFloat = 12
    var look: CGFloat = 0          // -1 left … 1 right
    var blink = false
    var legs: Double = 0           // swing angle, degrees

    var body: some View {
        ZStack(alignment: .top) {
            HStack(spacing: bw * 0.06) {
                legView.rotationEffect(.degrees(legs), anchor: .top)
                legView.rotationEffect(.degrees(-legs), anchor: .top)
            }
            .offset(y: bh - bw * 0.1)
            RoundedRectangle(cornerRadius: bw * 0.46, style: .continuous).fill(color)
                .frame(width: bw, height: bh)
                .overlay {
                    ZStack {
                        HStack(spacing: bw * 0.2) {
                            eye; eye
                        }
                        .offset(x: look * bw * 0.12, y: -bh * 0.08)
                        HStack(spacing: bw * 0.46) {
                            cheek; cheek
                        }
                        .offset(y: bh * 0.12)
                    }
                }
                .shadow(color: color.opacity(0.7), radius: 6)
        }
        .frame(width: bw, height: bh + leg, alignment: .top)
    }

    private var legView: some View {
        Capsule().fill(Color.white).frame(width: bw * 0.22, height: leg + bw * 0.1)
    }
    private var eye: some View {
        Capsule().fill(Color.black.opacity(0.85))
            .frame(width: bw * 0.13, height: blink ? bh * 0.04 : bh * 0.24)
    }
    private var cheek: some View {
        Capsule().fill(Color.pink.opacity(0.5)).frame(width: bw * 0.14, height: bw * 0.08)
    }
}
