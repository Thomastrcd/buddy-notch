import SwiftUI

/// Small line chart (with a soft fill) for histories and intraday prices.
struct Sparkline: View {
    let points: [Double]
    var color: Color = .green
    var fill = true
    var minValue: Double? = nil      // fixed scale (e.g. 0 for CPU), else fitted to the data
    var maxValue: Double? = nil

    var body: some View {
        GeometryReader { g in
            if points.count > 1 {
                let line = path(g.size)
                ZStack {
                    if fill {
                        area(line, g.size)
                            .fill(LinearGradient(colors: [color.opacity(0.35), color.opacity(0)], startPoint: .top, endPoint: .bottom))
                    }
                    line.stroke(color, style: StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round))
                }
            }
        }
    }

    private func area(_ line: Path, _ s: CGSize) -> Path {
        var a = line
        a.addLine(to: CGPoint(x: s.width, y: s.height))
        a.addLine(to: CGPoint(x: 0, y: s.height))
        a.closeSubpath()
        return a
    }

    private func path(_ s: CGSize) -> Path {
        let lo = minValue ?? (points.min() ?? 0), hi = maxValue ?? (points.max() ?? 1)
        let span = max(hi - lo, 1e-9)
        var p = Path()
        for (i, v) in points.enumerated() {
            let pt = CGPoint(x: s.width * CGFloat(i) / CGFloat(points.count - 1),
                             y: s.height * (1 - CGFloat((v - lo) / span)) * 0.92 + s.height * 0.04)
            if i == 0 { p.move(to: pt) } else { p.addLine(to: pt) }
        }
        return p
    }
}
