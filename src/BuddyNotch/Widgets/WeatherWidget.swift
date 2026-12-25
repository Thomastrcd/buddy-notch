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

/// Animated sky behind the weather widget, in the spirit of Apple's Weather app: condition and
/// time-of-day gradients, layered puffy clouds with parallax, a breathing sun, moon and twinkling stars,
/// rain and snow in depth, lightning, fog banks. Drawn only while visible (the island is open).
struct SkyView: View {
    let symbol: String

    private struct Sky {
        let night, rain, snow, storm, fog, sun, partly, overcast: Bool
        init(_ s: String) {
            let h = Calendar.current.component(.hour, from: Date())
            night = s.contains("moon") || h < 7 || h >= 20
            rain = s.contains("rain") || s.contains("drizzle")
            snow = s.contains("snow") || s.contains("sleet")
            storm = s.contains("bolt")
            fog = s.contains("fog") || s.contains("haze")
            partly = s.contains("cloud.sun") || s.contains("cloud.moon")
            overcast = s.contains("cloud") && !partly
            sun = !night && (s.contains("sun") || (!overcast && !rain && !snow && !storm && !fog))
        }
        var colors: (Color, Color) {
            func c(_ r: Double, _ g: Double, _ b: Double) -> Color { Color(red: r, green: g, blue: b) }
            if storm { return (c(0.13, 0.11, 0.22), c(0.27, 0.25, 0.38)) }
            if rain { return night ? (c(0.08, 0.10, 0.16), c(0.18, 0.21, 0.29)) : (c(0.24, 0.30, 0.40), c(0.40, 0.46, 0.56)) }
            if snow { return night ? (c(0.16, 0.19, 0.28), c(0.30, 0.34, 0.44)) : (c(0.50, 0.58, 0.70), c(0.74, 0.80, 0.88)) }
            if fog { return night ? (c(0.14, 0.15, 0.19), c(0.26, 0.27, 0.31)) : (c(0.46, 0.50, 0.56), c(0.66, 0.68, 0.72)) }
            if overcast { return night ? (c(0.09, 0.11, 0.19), c(0.20, 0.22, 0.32)) : (c(0.38, 0.50, 0.65), c(0.58, 0.68, 0.79)) }
            return night ? (c(0.02, 0.04, 0.15), c(0.10, 0.12, 0.33)) : (c(0.13, 0.43, 0.92), c(0.40, 0.70, 0.99))
        }
    }

    /// Stable pseudo-random number in 0…1.
    private static func rnd(_ i: Int, _ salt: Int) -> Double {
        let x = sin(Double(i * 127 + salt * 311) + 0.5) * 43758.5453
        return x - x.rounded(.down)
    }

    /// Volumetric cloud: soft radial "puffs" (no hard outline); a darker, lower pass gives the underside.
    private static let puffs: [(x: Double, y: Double, r: Double)] = [
        (0.16, 0.66, 0.26), (0.32, 0.48, 0.32), (0.50, 0.36, 0.36), (0.68, 0.46, 0.30), (0.84, 0.62, 0.22),
        (0.28, 0.76, 0.26), (0.48, 0.70, 0.30), (0.68, 0.74, 0.26),
    ]
    private static func cloud(_ l: inout GraphicsContext, _ r: CGRect, light: Color, shade: Color, alpha: Double, seed: Int) {
        // pass 0: underside shade (lower), 1: body, 2: sunlit highlight (upper-left, smaller)
        for pass in 0..<3 {
            let color = pass == 0 ? shade : pass == 1 ? light : Color.white
            let a = pass == 0 ? alpha * 0.75 : pass == 1 ? alpha : alpha * 0.45
            for (k, p) in puffs.enumerated() where pass != 2 || p.y < 0.6 {
                let size = pass == 2 ? 0.55 : pass == 0 ? 1.02 : 1
                let rad = p.r * r.width * (0.9 + 0.2 * rnd(seed * 13 + k, 20)) * size
                let dy = pass == 0 ? r.height * 0.1 : pass == 2 ? -r.height * 0.06 : 0
                let dx = pass == 2 ? -rad * 0.25 : 0
                let c = CGPoint(x: r.minX + p.x * r.width + dx, y: r.minY + p.y * r.height + dy)
                // Mostly solid, soft only at the rim: reads as a cloud, not as mist.
                l.fill(Path(ellipseIn: CGRect(x: c.x - rad, y: c.y - rad, width: rad * 2, height: rad * 2)),
                       with: .radialGradient(Gradient(stops: [.init(color: color.opacity(a), location: 0),
                                                              .init(color: color.opacity(a * 0.92), location: 0.68),
                                                              .init(color: color.opacity(0), location: 1)]),
                                             center: c, startRadius: 0, endRadius: rad))
            }
        }
    }

    var body: some View {
        let sky = Sky(symbol)
        TimelineView(.animation(minimumInterval: 1 / 30)) { ctx in
            let t = ctx.date.timeIntervalSinceReferenceDate
            Canvas { g, size in draw(&g, size, t, sky) }
        }
    }

    private func draw(_ g: inout GraphicsContext, _ size: CGSize, _ t: Double, _ sky: Sky) {
        let w = size.width, h = size.height
        let full = Path(CGRect(origin: .zero, size: size))
        let (top, bottom) = sky.colors
        g.fill(full, with: .linearGradient(Gradient(colors: [top, bottom]), startPoint: .zero, endPoint: CGPoint(x: w * 0.3, y: h)))

        // Stars and moon
        if sky.night && !sky.rain && !sky.storm && !sky.snow {
            for i in 0..<34 {
                let x = Self.rnd(i, 1) * w, y = Self.rnd(i, 2) * h * 0.8
                let r = 0.5 + Self.rnd(i, 3) * 0.9
                let tw = 0.35 + 0.65 * (0.5 + 0.5 * sin(t * (0.8 + Self.rnd(i, 4) * 1.6) + Self.rnd(i, 5) * 6))
                g.fill(Path(ellipseIn: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2)), with: .color(.white.opacity(tw * (sky.overcast ? 0.4 : 0.9))))
            }
            // Shooting star every ~14 s
            let cycle = t.truncatingRemainder(dividingBy: 14)
            if cycle < 0.9 {
                let k = cycle / 0.9, sx = w * (0.15 + 0.5 * k), sy = h * (0.08 + 0.3 * k)
                var p = Path(); p.move(to: CGPoint(x: sx, y: sy)); p.addLine(to: CGPoint(x: sx - 26, y: sy - 14))
                g.stroke(p, with: .linearGradient(Gradient(colors: [.white.opacity(0.9 * (1 - k)), .clear]),
                                                  startPoint: CGPoint(x: sx, y: sy), endPoint: CGPoint(x: sx - 26, y: sy - 14)), lineWidth: 1.2)
            }
            let c = CGPoint(x: w * 0.84, y: h * 0.24)
            g.fill(Path(ellipseIn: CGRect(x: c.x - 34, y: c.y - 34, width: 68, height: 68)),
                   with: .radialGradient(Gradient(colors: [Color.white.opacity(0.22), .clear]), center: c, startRadius: 6, endRadius: 34))
            var moon = Path(ellipseIn: CGRect(x: c.x - 10, y: c.y - 10, width: 20, height: 20))
            moon = moon.subtracting(Path(ellipseIn: CGRect(x: c.x - 4, y: c.y - 13, width: 20, height: 20)))
            g.fill(moon, with: .color(Color(red: 1, green: 0.97, blue: 0.86)))
        }

        // Sun: warm halo that breathes, soft rotating rays
        if sky.sun {
            let c = CGPoint(x: w * 0.86, y: h * 0.16)
            let breathe = 1 + 0.06 * sin(t * 0.7)
            g.fill(Path(ellipseIn: CGRect(x: c.x - 90, y: c.y - 90, width: 180, height: 180)),
                   with: .radialGradient(Gradient(colors: [Color(red: 1, green: 0.95, blue: 0.75).opacity(0.55), Color(red: 1, green: 0.85, blue: 0.5).opacity(0.12), .clear]),
                                         center: c, startRadius: 4, endRadius: 90 * breathe))
            g.drawLayer { l in
                l.translateBy(x: c.x, y: c.y); l.rotate(by: .radians(t * 0.05))
                for k in 0..<12 {
                    let a = Double(k) / 12 * 2 * .pi
                    var wedge = Path()
                    wedge.move(to: .zero)
                    wedge.addLine(to: CGPoint(x: cos(a - 0.05) * 120, y: sin(a - 0.05) * 120))
                    wedge.addLine(to: CGPoint(x: cos(a + 0.05) * 120, y: sin(a + 0.05) * 120))
                    wedge.closeSubpath()
                    l.fill(wedge, with: .radialGradient(Gradient(colors: [.white.opacity(0.13), .clear]), center: .zero, startRadius: 10, endRadius: 120))
                }
            }
            g.fill(Path(ellipseIn: CGRect(x: c.x - 13, y: c.y - 13, width: 26, height: 26)),
                   with: .radialGradient(Gradient(colors: [.white, Color(red: 1, green: 0.93, blue: 0.6)]), center: c, startRadius: 0, endRadius: 13))
        }

        // Clouds: three parallax layers (far → near)
        let dark = sky.rain || sky.storm
        let count = sky.fog ? 0 : sky.overcast || dark || sky.snow ? 3 : sky.partly ? 1 : 0
        if count > 0 {
            let light = dark ? Color(red: 0.78, green: 0.81, blue: 0.88) : sky.night ? Color(red: 0.62, green: 0.66, blue: 0.78) : .white
            let shade = dark ? Color(red: 0.36, green: 0.40, blue: 0.50) : sky.night ? Color(red: 0.30, green: 0.33, blue: 0.45)
                : Color(red: 0.70, green: 0.76, blue: 0.86)
            for layer in 0..<3 {
                let scale = [0.5, 0.68, 0.85][layer]
                let speed = [2.5, 5.0, 9.0][layer]
                let alpha = (sky.overcast || dark ? [0.45, 0.6, 0.8] : [0.35, 0.5, 0.75])[layer]
                let n = layer == 2 ? count : max(1, count - 1)
                for i in 0..<n {
                    let seed = i + layer * 7
                    let cw = (70 + Self.rnd(seed, 6) * 40) * scale, ch = cw * 0.5
                    let span = Double(w) + cw * 2
                    let x = (Self.rnd(seed, 7) * span + t * speed).truncatingRemainder(dividingBy: span) - cw
                    let y = h * (-0.05 + 0.35 * Self.rnd(seed, 8)) + Double(layer) * 6
                    Self.cloud(&g, CGRect(x: x, y: y, width: cw, height: ch), light: light, shade: shade, alpha: alpha, seed: seed)
                }
            }
        }

        // Rain in depth
        if sky.rain || sky.storm {
            for i in 0..<56 {
                let near = i % 3 == 0
                let len = near ? 13.0 : 7.0, speed = near ? 420.0 : 240.0
                let span = Double(h) + len * 2
                let y = (Self.rnd(i, 9) * span + t * speed).truncatingRemainder(dividingBy: span) - len
                let x = Self.rnd(i, 10) * (Double(w) + 30) - 10 + y * 0.18
                var p = Path(); p.move(to: CGPoint(x: x, y: y)); p.addLine(to: CGPoint(x: x + len * 0.18, y: y + len))
                g.stroke(p, with: .linearGradient(Gradient(colors: [.white.opacity(0), .white.opacity(near ? 0.55 : 0.3)]),
                                                  startPoint: CGPoint(x: x, y: y), endPoint: CGPoint(x: x, y: y + len)),
                         style: StrokeStyle(lineWidth: near ? 1.3 : 0.8, lineCap: .round))
            }
        }

        // Snow in depth
        if sky.snow {
            g.drawLayer { l in
                for i in 0..<46 {
                    let depth = Self.rnd(i, 11)                     // 0 far … 1 near
                    let r = 0.8 + depth * 1.8, speed = 10 + depth * 22
                    let span = Double(h) + 10
                    let y = (Self.rnd(i, 12) * span + t * speed).truncatingRemainder(dividingBy: span) - 5
                    let x = Self.rnd(i, 13) * Double(w) + sin(t * (0.6 + depth) + Double(i)) * (4 + depth * 6)
                    l.fill(Path(ellipseIn: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2)), with: .color(.white.opacity(0.45 + depth * 0.5)))
                }
            }
        }

        // Fog banks
        if sky.fog {
            g.drawLayer { l in
                l.addFilter(.blur(radius: 9))
                for i in 0..<6 {
                    let span = Double(w) * 1.6
                    let x = (Double(i) * 90 + t * (4 + Double(i) * 2)).truncatingRemainder(dividingBy: span) - Double(w) * 0.4
                    let y = h * (0.12 + 0.15 * Double(i))
                    l.fill(Path(roundedRect: CGRect(x: x, y: y, width: w * 0.8, height: 12), cornerRadius: 6), with: .color(.white.opacity(0.42)))
                }
            }
        }

        // Lightning: double flicker and a bolt every ~7 s
        if sky.storm {
            let cycle = t.truncatingRemainder(dividingBy: 7)
            let flash = cycle < 0.08 ? 1.0 : (cycle > 0.16 && cycle < 0.26) ? 0.7 : 0
            if flash > 0 {
                g.fill(full, with: .color(.white.opacity(0.22 * flash)))
                let seed = Int(t / 7)
                var bolt = Path()
                var pt = CGPoint(x: w * (0.3 + 0.4 * Self.rnd(seed, 14)), y: h * 0.25)
                bolt.move(to: pt)
                for k in 0..<6 {
                    pt = CGPoint(x: pt.x + (Self.rnd(seed * 10 + k, 15) - 0.5) * 22, y: pt.y + h * 0.13)
                    bolt.addLine(to: pt)
                }
                g.drawLayer { l in
                    l.addFilter(.blur(radius: 4))
                    l.stroke(bolt, with: .color(Color(red: 0.8, green: 0.85, blue: 1).opacity(0.8 * flash)), lineWidth: 5)
                }
                g.stroke(bolt, with: .color(.white.opacity(flash)), style: StrokeStyle(lineWidth: 1.4, lineJoin: .round))
            }
        }

        // Depth: light from the top, darker bottom for the text
        g.fill(full, with: .linearGradient(Gradient(colors: [.white.opacity(0.08), .clear]), startPoint: .zero, endPoint: CGPoint(x: 0, y: h * 0.5)))
        g.fill(full, with: .linearGradient(Gradient(colors: [.clear, .black.opacity(0.22)]), startPoint: CGPoint(x: 0, y: h * 0.45), endPoint: CGPoint(x: 0, y: h)))
    }
}

/// Weather card: sky background (standard), compact temperature (small), or with the next hours (wide).
struct WeatherWidget: View {
    @ObservedObject var m: IslandModel
    var style: WidgetStyle = .standard
    var body: some View {
        let w = m.weather
        if style == .small {
            Card(width: 112) {
                VStack(alignment: .leading, spacing: 2) {
                    Image(systemName: m.weatherSymbol).symbolRenderingMode(.multicolor).font(.system(size: 20))
                    Spacer(minLength: 0)
                    Text(w.temp.isEmpty ? m.temperature : w.temp).font(.system(size: 28, weight: .semibold)).foregroundColor(.white)
                    Text(w.place.isEmpty ? "Météo" : w.place).font(.system(size: 10, weight: .medium)).foregroundColor(secondary).lineLimit(1)
                }
            }
        } else {
            WidgetBox(width: HomeWidget(.weather, style).width, padding: 13) {
                SkyView(symbol: m.weatherSymbol)
            } content: {
                HStack(alignment: .top, spacing: 10) {
                    VStack(alignment: .leading, spacing: 0) {
                        Text(w.place.isEmpty ? "Météo" : w.place).font(.system(size: 11, weight: .semibold)).foregroundColor(.white).lineLimit(1)
                        Text(w.temp.isEmpty ? m.temperature : w.temp).font(.system(size: 30, weight: .light)).foregroundColor(.white)
                        Spacer(minLength: 0)
                        // Icon on the description line, so the card keeps its bottom margin.
                        HStack(spacing: 4) {
                            Image(systemName: m.weatherSymbol).symbolRenderingMode(.multicolor).font(.system(size: 11))
                            Text(w.desc.isEmpty ? " " : w.desc).font(.system(size: 10, weight: .medium)).foregroundColor(.white).lineLimit(1)
                        }
                        if !w.max.isEmpty {
                            Text("H:\(w.max)  B:\(w.min)").font(.system(size: 10, weight: .medium)).foregroundColor(.white.opacity(0.8))
                                .padding(.top, 1)
                        }
                    }
                    .shadow(color: .black.opacity(0.25), radius: 2, y: 1)
                    if style == .wide && !w.hours.isEmpty {
                        HStack(spacing: 0) {
                            ForEach(w.hours.prefix(5)) { h in
                                VStack(spacing: 4) {
                                    Text(h.label).font(.system(size: 9, weight: .semibold)).foregroundColor(.white.opacity(0.75))
                                    Image(systemName: h.symbol).symbolRenderingMode(.multicolor).font(.system(size: 13))
                                    Text(h.temp).font(.system(size: 11, weight: .semibold)).foregroundColor(.white)
                                }
                                .frame(maxWidth: .infinity)
                            }
                        }
                        .frame(maxHeight: .infinity)
                    }
                }
            }
        }
    }
}

/// Full weather page: now, the next hours, the next days.
struct WeatherPage: View {
    @ObservedObject var m: IslandModel
    var body: some View {
        let w = m.weather
            detailPanel {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(alignment: .top) {
                        VStack(alignment: .leading, spacing: 1) {
                            Text(w.place.isEmpty ? "Météo" : w.place).font(.system(size: 11, weight: .semibold)).foregroundColor(secondary)
                            Text(w.temp.isEmpty ? m.temperature : w.temp).font(.system(size: 34, weight: .semibold)).foregroundColor(.white)
                            Text(w.desc).font(.system(size: 11)).foregroundColor(secondary).lineLimit(1)
                        }
                        Spacer()
                        Image(systemName: m.weatherSymbol).symbolRenderingMode(.multicolor).font(.system(size: 30))
                    }
                    if !w.feels.isEmpty {
                        HStack(spacing: 10) {
                            Label("Ressenti \(w.feels)", systemImage: "thermometer.medium")
                            Label(w.humidity, systemImage: "humidity")
                            Label(w.wind, systemImage: "wind")
                        }
                        .font(.system(size: 10)).foregroundColor(secondary)
                    }
                    HStack(spacing: 0) {
                        ForEach(w.hours) { h in
                            VStack(spacing: 3) {
                                Text(h.label).font(.system(size: 9, weight: .medium)).foregroundColor(tertiary)
                                Image(systemName: h.symbol).symbolRenderingMode(.multicolor).font(.system(size: 13))
                                Text(h.temp).font(.system(size: 11, weight: .semibold)).foregroundColor(.white)
                            }
                            .frame(maxWidth: .infinity)
                        }
                    }
                    HStack(spacing: 6) {
                        ForEach(w.days) { d in
                            HStack(spacing: 3) {
                                Text(d.label).foregroundColor(secondary)
                                Image(systemName: d.symbol).symbolRenderingMode(.multicolor)
                                Text("\(d.min) / \(d.max)").foregroundColor(.white)
                            }
                            .font(.system(size: 10, weight: .medium))
                            .frame(maxWidth: .infinity)
                        }
                    }
                    Spacer(minLength: 0)
                }
            }
        .onTapGesture(count: 2) { openBundle("com.apple.weather") }
    }
}

// MARK: - Registration

extension HomeCard { static let weather = HomeCard(rawValue: "weather") }

extension WidgetSpec {
    static let weather = WidgetSpec(.weather, "Météo", looks: [(.standard, 150), (.small, 112), (.wide, 300)],
        view: { AnyView(WeatherWidget(m: $0, style: $1)) }, detail: { AnyView(WeatherPage(m: $0)) })
}
