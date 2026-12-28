import AppKit
import SwiftUI

/// Launch animation for a new agent session: its logo springs in through shockwave rings and a burst
/// of sparks in the agent's colour, a light sweep crosses the island, then the name slides in.
/// Everything is a pure function of the time since the session appeared (one TimelineView).
struct ArrivalView: View {
    @ObservedObject var m: IslandModel

    var body: some View {
        if let a = m.arrival {
            TimelineView(.animation) { tl in
                let t = tl.date.timeIntervalSince(a.at)
                let color = Color(nsColor: LumiHost.color(a.agent))
                ZStack {
                    sweep(t, color)
                    ignition(t, color)
                    HStack(spacing: 16) {
                        logo(a, t, color).frame(width: 46, height: 46)
                        title(a, t, color)
                        Spacer(minLength: 0)
                        bars(t, color).opacity(ease((t - 0.45) / 0.4))
                    }
                    .padding(.horizontal, 26)
                    .padding(.top, m.notchH + 8)
                    .frame(maxHeight: .infinity, alignment: .top)
                }
            }
            .allowsHitTesting(false)
        }
    }

    // MARK: Pieces

    /// A soft band of light crossing the island once, left to right.
    private func sweep(_ t: Double, _ c: Color) -> some View {
        GeometryReader { g in
            let p = (t - 0.05) / 0.85
            LinearGradient(colors: [.clear, c.opacity(0.32), .white.opacity(0.18), c.opacity(0.32), .clear],
                           startPoint: .leading, endPoint: .trailing)
                .frame(width: 160)
                .rotationEffect(.degrees(14))
                .offset(x: -160 + (g.size.width + 320) * ease(p))
                .opacity(p > 0 && p < 1 ? 1 : 0)
                .blendMode(.plusLighter)
        }
    }

    /// A line of light that ignites along the island's bottom edge, from its centre outwards.
    private func ignition(_ t: Double, _ c: Color) -> some View {
        GeometryReader { g in
            let grow = ease((t - 0.02) / 0.55)
            let fade = 1 - ease((t - 0.9) / 0.9)
            let line = LinearGradient(colors: [c.opacity(0), c, .white, c, c.opacity(0)], startPoint: .leading, endPoint: .trailing)
            ZStack {
                line.frame(width: g.size.width * grow, height: 10).blur(radius: 6).opacity(0.8)
                line.frame(width: g.size.width * grow, height: 2)
            }
            .frame(width: g.size.width, height: g.size.height, alignment: .bottom)
            .opacity(fade)
            .blendMode(.plusLighter)
        }
    }

    private func logo(_ a: Arrival, _ t: Double, _ c: Color) -> some View {
        let s = spring(t)
        return ZStack {
            // Glow that blooms with the arrival, then breathes.
            Circle().fill(RadialGradient(colors: [c.opacity(0.75), c.opacity(0)], center: .center, startRadius: 0, endRadius: 40))
                .frame(width: 80, height: 80)
                .scaleEffect(0.6 + 0.5 * ease(t / 0.5) + 0.06 * sin(t * 5))
                .opacity(0.9 - 0.4 * ease((t - 0.4) / 0.8))
            // Shockwave rings.
            ForEach(0..<3, id: \.self) { k in
                let p = (t - 0.06 - Double(k) * 0.16) / 0.85
                Circle().stroke(c, lineWidth: 3 * (1 - p))
                    .frame(width: 30 + 110 * ease(p), height: 30 + 110 * ease(p))
                    .opacity(p > 0 && p < 1 ? (1 - p) * 0.9 : 0)
            }
            // Spark burst.
            ForEach(0..<14, id: \.self) { i in
                let p = (t - 0.1) / 0.8
                let angle = Double(i) / 14 * 2 * .pi + Double(i % 3) * 0.21
                let r = 18 + 46 * ease(p) * (0.75 + 0.25 * Double(i % 4) / 3)
                Circle().fill(i % 2 == 0 ? c : .white)
                    .frame(width: i % 3 == 0 ? 4 : 2.5, height: i % 3 == 0 ? 4 : 2.5)
                    .offset(x: cos(angle) * r, y: sin(angle) * r)
                    .opacity(p > 0 && p < 1 ? 1 - p : 0)
            }
            AgentLogo(agent: a.agent, size: 34)
                .scaleEffect(max(0.01, s))
                .rotationEffect(.degrees((1 - min(1, s)) * -40))
                .shadow(color: c.opacity(0.8), radius: 8)
        }
    }

    private func title(_ a: Arrival, _ t: Double, _ c: Color) -> some View {
        let e = ease((t - 0.22) / 0.45)
        let shine = (t - 0.6) / 0.9   // light running over the name once
        return VStack(alignment: .leading, spacing: 3) {
            Text("\(a.name) se lance")
                .font(.system(size: 15, weight: .bold)).foregroundColor(.white).lineLimit(1)
                .overlay {
                    GeometryReader { g in
                        LinearGradient(colors: [.clear, .white.opacity(0.9), .clear], startPoint: .leading, endPoint: .trailing)
                            .frame(width: 50)
                            .offset(x: -50 + (g.size.width + 100) * ease(shine))
                            .opacity(shine > 0 && shine < 1 ? 1 : 0)
                            .blendMode(.plusLighter)
                    }
                    .mask(Text("\(a.name) se lance").font(.system(size: 15, weight: .bold)).lineLimit(1))
                }
            HStack(spacing: 6) {
                Circle().fill(c).frame(width: 6, height: 6).shadow(color: c, radius: 3)
                Text(a.project.isEmpty ? "Nouvelle session" : a.project)
                    .font(.system(size: 12, weight: .medium)).foregroundColor(secondary).lineLimit(1)
            }
            .opacity(ease((t - 0.38) / 0.4))
        }
        .offset(x: (1 - e) * -22)
        .opacity(e)
    }

    /// Small "warming up" bars on the right.
    private func bars(_ t: Double, _ c: Color) -> some View {
        HStack(alignment: .bottom, spacing: 3) {
            ForEach(0..<4, id: \.self) { i in
                Capsule().fill(c)
                    .frame(width: 4, height: 6 + 14 * abs(sin(t * 6 + Double(i) * 0.9)))
            }
        }
        .frame(height: 22, alignment: .bottom)
    }

    // MARK: Curves

    private func ease(_ x: Double) -> Double {
        let p = min(1, max(0, x))
        return 1 - pow(1 - p, 3)
    }

    /// Damped spring from 0 to 1 with a little overshoot.
    private func spring(_ t: Double) -> Double {
        guard t > 0 else { return 0 }
        return 1 - exp(-7 * t) * cos(13 * t)
    }
}
