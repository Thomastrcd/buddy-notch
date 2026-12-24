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

struct PulsingDot: View {
    let color: Color
    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 30)) { ctx in
            let p = ctx.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 1.2) / 1.2
            Circle().fill(color).frame(width: 8, height: 8)
                .background(Circle().fill(color).scaleEffect(1 + 1.4 * p).opacity(0.6 * (1 - p)))
        }
    }
}

struct Equalizer: View {
    var body: some View { EqualizerLayers().frame(width: 18, height: 14) }
}

/// Four bars animated by Core Animation (no per-frame app work).
struct EqualizerLayers: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView {
        let v = NSView(); v.wantsLayer = true
        let now = CACurrentMediaTime()
        for i in 0..<4 {
            let bar = CALayer()
            bar.backgroundColor = NSColor.white.withAlphaComponent(0.85).cgColor
            bar.cornerRadius = 1.25
            bar.frame = CGRect(x: CGFloat(i) * 5, y: 1, width: 2.5, height: 12)
            bar.anchorPoint = CGPoint(x: 0.5, y: 0.5)
            bar.position = CGPoint(x: CGFloat(i) * 5 + 1.25, y: 7)
            let a = CABasicAnimation(keyPath: "transform.scale.y")
            a.fromValue = 0.3; a.toValue = 1
            a.duration = [0.32, 0.27, 0.36, 0.3][i]
            a.autoreverses = true; a.repeatCount = .infinity
            a.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            a.beginTime = now + Double(i) * 0.11
            bar.add(a, forKey: "eq")
            v.layer?.addSublayer(bar)
        }
        return v
    }
    func updateNSView(_ v: NSView, context: Context) {}
}

struct Artwork: View {
    let image: NSImage?
    let size: CGFloat
    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: size * 0.22, style: .continuous).fill(Color.white.opacity(0.1))
            if let image {
                Image(nsImage: image).resizable().aspectRatio(contentMode: .fill)
            } else {
                Image(systemName: "music.note").font(.system(size: size * 0.4, weight: .medium))
                    .foregroundColor(secondary)
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: size * 0.22, style: .continuous))
    }
}
