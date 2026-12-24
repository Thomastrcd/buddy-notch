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

/// Animated sky behind the weather widget: sun rays, drifting clouds, rain, snow, stars, lightning.
struct SkyView: View {
    let symbol: String
    var body: some View {
        let night = symbol.contains("moon")
        let rain = symbol.contains("rain") || symbol.contains("drizzle")
        let snow = symbol.contains("snow") || symbol.contains("sleet")
        let storm = symbol.contains("bolt")
        let sunny = symbol.contains("sun") && !symbol.contains("cloud")
        let cloudy = symbol.contains("cloud") || symbol.contains("fog")
        TimelineView(.animation(minimumInterval: 1 / 24)) { ctx in
            let t = ctx.date.timeIntervalSinceReferenceDate
            Canvas { g, size in
                let w = size.width, h = size.height
                let top: Color = night ? Color(red: 0.05, green: 0.07, blue: 0.2)
                    : rain || storm ? Color(red: 0.22, green: 0.3, blue: 0.42)
                    : cloudy ? Color(red: 0.3, green: 0.45, blue: 0.68) : Color(red: 0.16, green: 0.48, blue: 0.95)
                let bottom: Color = night ? Color(red: 0.12, green: 0.1, blue: 0.3)
                    : rain || storm ? Color(red: 0.12, green: 0.16, blue: 0.24) : Color(red: 0.08, green: 0.25, blue: 0.6)
                g.fill(Path(CGRect(origin: .zero, size: size)), with: .linearGradient(Gradient(colors: [top, bottom]),
                       startPoint: .zero, endPoint: CGPoint(x: 0, y: h)))
                if night {
                    for i in 0..<18 {
                        let x = CGFloat((i * 37) % 100) / 100 * w, y = CGFloat((i * 53) % 70) / 100 * h
                        let tw = 0.4 + 0.6 * abs(sin(t * 1.5 + Double(i)))
                        g.fill(Path(ellipseIn: CGRect(x: x, y: y, width: 1.6, height: 1.6)), with: .color(.white.opacity(tw)))
                    }
                }
                if sunny {
                    let c = CGPoint(x: w * 0.82, y: h * 0.18)
                    var rays = g; rays.addFilter(.blur(radius: 2))
                    for i in 0..<10 {
                        let a = Double(i) / 10 * 2 * .pi + t * 0.15
                        var p = Path(); p.move(to: c)
                        p.addLine(to: CGPoint(x: c.x + CGFloat(cos(a)) * 70, y: c.y + CGFloat(sin(a)) * 70))
                        rays.stroke(p, with: .color(Color.yellow.opacity(0.12)), lineWidth: 8)
                    }
                    var glow = g; glow.addFilter(.blur(radius: 12))
                    glow.fill(Path(ellipseIn: CGRect(x: c.x - 22, y: c.y - 22, width: 44, height: 44)), with: .color(Color.yellow.opacity(0.6)))
                }
                if cloudy || rain || snow || storm {
                    var cl = g; cl.addFilter(.blur(radius: 6))
                    for i in 0..<4 {
                        let speed = 6.0 + Double(i) * 3
                        let x = CGFloat((t * speed + Double(i) * 70).truncatingRemainder(dividingBy: Double(w) + 120)) - 60
                        let y = h * (0.12 + 0.12 * CGFloat(i % 2))
                        cl.fill(Path(ellipseIn: CGRect(x: x, y: y, width: 70, height: 22)), with: .color(.white.opacity(rain || storm ? 0.22 : 0.3)))
                    }
                }
                if rain || storm {
                    for i in 0..<28 {
                        let x0 = CGFloat((i * 29) % 100) / 100 * w
                        let p = (t * 1.6 + Double(i) * 0.137).truncatingRemainder(dividingBy: 1)
                        let y = CGFloat(p) * (h + 20) - 10
                        var line = Path(); line.move(to: CGPoint(x: x0, y: y)); line.addLine(to: CGPoint(x: x0 - 2, y: y + 8))
                        g.stroke(line, with: .color(.white.opacity(0.35)), lineWidth: 1)
                    }
                }
                if snow {
                    for i in 0..<24 {
                        let p = (t * 0.25 + Double(i) * 0.091).truncatingRemainder(dividingBy: 1)
                        let x = CGFloat((i * 41) % 100) / 100 * w + CGFloat(sin(t + Double(i))) * 5
                        let y = CGFloat(p) * (h + 10) - 5
                        g.fill(Path(ellipseIn: CGRect(x: x, y: y, width: 2.6, height: 2.6)), with: .color(.white.opacity(0.8)))
                    }
                }
                if storm && (t.truncatingRemainder(dividingBy: 5)) < 0.12 {
                    g.fill(Path(CGRect(origin: .zero, size: size)), with: .color(.white.opacity(0.25)))
                }
            }
        }
    }
}

struct WeatherWidget: View {
    @ObservedObject var m: IslandModel
    var body: some View {
        let w = m.weather
        WidgetBox(width: 150) {
            SkyView(symbol: m.weatherSymbol)
        } content: {
            VStack(alignment: .leading, spacing: 1) {
                Text(w.place.isEmpty ? "Météo" : w.place).font(.system(size: 11, weight: .semibold)).foregroundColor(.white).lineLimit(1)
                Text(w.temp.isEmpty ? m.temperature : w.temp).font(.system(size: 34, weight: .light)).foregroundColor(.white)
                Spacer(minLength: 0)
                Image(systemName: m.weatherSymbol).symbolRenderingMode(.multicolor).font(.system(size: 13))
                Text(w.desc.isEmpty ? " " : w.desc).font(.system(size: 10, weight: .medium)).foregroundColor(.white).lineLimit(1)
                if !w.max.isEmpty {
                    Text("H:\(w.max)  B:\(w.min)").font(.system(size: 10, weight: .medium)).foregroundColor(.white.opacity(0.8))
                }
            }
        }
    }
}
