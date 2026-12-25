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

/// Soft gradient or photo behind the open island.
/// Theme behind the open island; the notch band at the top stays black to blend with the notch.
struct HomeBackdrop: View {
    @ObservedObject var m: IslandModel
    var body: some View {
        ThemeBackdrop(theme: m.theme, photo: m.homePhoto, band: m.notchH)
            .allowsHitTesting(false)
    }
}

struct ThemeBackdrop: View {
    let theme: ThemeID
    let photo: NSImage?
    let band: CGFloat
    var body: some View {
        let t = theme.tokens
        GeometryReader { geo in
            ZStack {
                if theme == .photo, let img = photo {
                    Image(nsImage: img).resizable().aspectRatio(contentMode: .fill)
                        .frame(width: geo.size.width, height: geo.size.height).clipped()
                        .overlay(Color.black.opacity(0.5))
                } else if theme.animated {
                    TimelineView(.animation(minimumInterval: 1 / 20)) { ctx in
                        LivingScene(theme: theme, t: ctx.date.timeIntervalSinceReferenceDate)
                    }
                } else if t.glass {
                    // Light catching the top of the glass slab.
                    LinearGradient(stops: [.init(color: .white.opacity(0.05), location: 0),
                                           .init(color: .white.opacity(0.0), location: 0.45),
                                           .init(color: .clear, location: 1)],
                                   startPoint: .topLeading, endPoint: .bottomTrailing)
                } else {
                    LinearGradient(colors: t.backdrop, startPoint: .topLeading, endPoint: .bottomTrailing)
                }
                // Black under the notch, fading into the theme.
                LinearGradient(stops: [.init(color: .black, location: 0),
                                       .init(color: .black, location: min(0.9, band / max(1, geo.size.height))),
                                       .init(color: .black.opacity(0), location: min(1, (band + 60) / max(1, geo.size.height)))],
                               startPoint: .top, endPoint: .bottom)
            }
        }
    }
}

/// Animated home scenes (Canvas), slow and quiet.
struct LivingScene: View {
    let theme: ThemeID
    let t: Double
    private static func c(_ r: Double, _ g: Double, _ b: Double, _ a: Double = 1) -> Color {
        Color(red: r / 255, green: g / 255, blue: b / 255).opacity(a)
    }
    var body: some View {
        Canvas { ctx, size in
            let w = size.width, h = size.height
            let base = theme.tokens.backdrop
            ctx.fill(Path(CGRect(origin: .zero, size: size)),
                     with: .linearGradient(Gradient(colors: base), startPoint: .zero, endPoint: CGPoint(x: w, y: h)))
            switch theme {
            case .marble:
                // Ink blobs drifting and swirling.
                var g = ctx; g.addFilter(.blur(radius: min(w, h) * 0.18))
                let inks = [Self.c(120, 60, 255, 0.75), Self.c(255, 80, 190, 0.55), Self.c(30, 200, 220, 0.5), Self.c(255, 170, 90, 0.35)]
                for (i, ink) in inks.enumerated() {
                    let a = t * (0.07 + Double(i) * 0.02) + Double(i) * 1.7
                    let x = w * (0.5 + 0.38 * cos(a)), y = h * (0.55 + 0.3 * sin(a * 1.3))
                    let r = min(w, h) * (0.42 + 0.08 * sin(t * 0.3 + Double(i)))
                    g.fill(Path(ellipseIn: CGRect(x: x - r * 1.4, y: y - r * 0.8, width: r * 2.8, height: r * 1.6)), with: .color(ink))
                }
            case .ripple:
                // Rings rising from below, like glass under rain.
                for i in 0..<6 {
                    let p = (t * 0.12 + Double(i) / 6).truncatingRemainder(dividingBy: 1)
                    let r = p * max(w, h) * 1.1
                    let cx = w * (i % 2 == 0 ? 0.3 : 0.72), cy = h * 1.05
                    ctx.stroke(Path(ellipseIn: CGRect(x: cx - r, y: cy - r * 0.6, width: r * 2, height: r * 1.2)),
                               with: .color(Self.c(150, 220, 255, 0.35 * (1 - p))), lineWidth: 1.5)
                }
                var g = ctx; g.addFilter(.blur(radius: 30))
                g.fill(Path(ellipseIn: CGRect(x: w * 0.1, y: h * 0.4, width: w * 0.8, height: h * 0.9)), with: .color(Self.c(40, 140, 255, 0.35)))
            case .chrome:
                // A soft highlight sweeping across brushed metal.
                let x = (t * 0.08).truncatingRemainder(dividingBy: 1) * (w * 1.8) - w * 0.4
                var g = ctx; g.addFilter(.blur(radius: 24))
                g.fill(Path(CGRect(x: x, y: -h * 0.2, width: w * 0.22, height: h * 1.4)).applying(CGAffineTransform(rotationAngle: 0.25)),
                       with: .color(.white.opacity(0.35)))
                for i in stride(from: 0.0, to: h, by: 3) {
                    ctx.fill(Path(CGRect(x: 0, y: i, width: w, height: 0.6)), with: .color(.white.opacity(0.025)))
                }
            case .sumi:
                // Ink washes slowly spreading on paper.
                var g = ctx; g.addFilter(.blur(radius: 26))
                for i in 0..<3 {
                    let a = t * 0.05 + Double(i) * 2.1
                    let x = w * (0.25 + 0.25 * Double(i)) + 20 * cos(a), y = h * (0.6 + 0.12 * sin(a))
                    g.fill(Path(ellipseIn: CGRect(x: x - 90, y: y - 30, width: 180, height: 60)), with: .color(Self.c(90, 88, 84, 0.45)))
                }
                let sun = CGRect(x: w * 0.84 - 16, y: h * 0.32 - 16, width: 32, height: 32)
                ctx.fill(Path(ellipseIn: sun), with: .color(Self.c(220, 60, 50, 0.55)))
            case .riso:
                // Two-ink halftone dots, slightly misregistered, slowly drifting.
                let step: CGFloat = 9
                let shift = CGFloat(sin(t * 0.4)) * 2
                var y: CGFloat = 0
                while y < h + step {
                    var x: CGFloat = 0
                    while x < w + step {
                        let k = 0.5 + 0.5 * sin(Double(x) / 60 + Double(y) / 40 + t * 0.3)
                        let r1 = CGFloat(1 + 2.2 * k), r2 = CGFloat(1 + 2.2 * (1 - k))
                        ctx.fill(Path(ellipseIn: CGRect(x: x - r1, y: y - r1, width: r1 * 2, height: r1 * 2)), with: .color(Self.c(255, 72, 176, 0.32)))
                        ctx.fill(Path(ellipseIn: CGRect(x: x + 3 + shift - r2, y: y + 2 - r2, width: r2 * 2, height: r2 * 2)), with: .color(Self.c(0, 120, 255, 0.28)))
                        x += step
                    }
                    y += step
                }
            case .opal:
                // Iridescent sheen turning slowly.
                var g = ctx; g.addFilter(.blur(radius: 40))
                let hues = [0.55, 0.75, 0.9, 0.12, 0.45]
                for (i, hue) in hues.enumerated() {
                    let a = t * 0.1 + Double(i) * 1.25
                    let x = w * (0.5 + 0.4 * cos(a)), y = h * (0.5 + 0.35 * sin(a))
                    g.fill(Path(ellipseIn: CGRect(x: x - 110, y: y - 70, width: 220, height: 140)),
                           with: .color(Color(hue: hue, saturation: 0.45, brightness: 1).opacity(0.35)))
                }
            default: break
            }
        }
    }
}
