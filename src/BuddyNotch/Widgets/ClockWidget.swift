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

/// Digits that bounce like a spring when they change (Élastique).
struct ElasticDigit: View {
    let digit: Int
    let size: CGFloat
    let t: Double          // seconds into the current second, 0…1 (for the digit that just changed)
    let changed: Bool
    var body: some View {
        // Damped spring: overshoot then settle.
        let k = changed ? exp(-6 * t) * cos(14 * t) : 0
        Text("\(digit)")
            .font(.system(size: size, weight: .bold, design: .rounded).monospacedDigit())
            .foregroundColor(.white)
            .scaleEffect(x: 1 - 0.12 * k, y: 1 + 0.22 * k, anchor: .bottom)
            .offset(y: -size * 0.12 * k)
    }
}

struct ElasticClock: View {
    var size: CGFloat = 34
    var seconds = true
    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 30)) { ctx in
            let d = ctx.date
            let c = Calendar.current.dateComponents([.hour, .minute, .second, .nanosecond], from: d)
            let hh = c.hour ?? 0, mm = c.minute ?? 0, ss = c.second ?? 0
            let frac = Double(c.nanosecond ?? 0) / 1e9
            let digits = [hh / 10, hh % 10, mm / 10, mm % 10, ss / 10, ss % 10]
            // Which digits changed at the start of this second.
            let changed = [ss == 0 && mm == 0 && hh % 10 == 0, ss == 0 && mm == 0, ss == 0 && mm % 10 == 0, ss == 0, ss % 10 == 0, true]
            HStack(alignment: .lastTextBaseline, spacing: 0) {
                ElasticDigit(digit: digits[0], size: size, t: frac, changed: changed[0])
                ElasticDigit(digit: digits[1], size: size, t: frac, changed: changed[1])
                Text(":").font(.system(size: size * 0.8, weight: .bold, design: .rounded)).foregroundColor(.white.opacity(frac < 0.5 ? 0.9 : 0.4))
                ElasticDigit(digit: digits[2], size: size, t: frac, changed: changed[2])
                ElasticDigit(digit: digits[3], size: size, t: frac, changed: changed[3])
                if seconds {
                    HStack(spacing: 0) {
                        ElasticDigit(digit: digits[4], size: size * 0.45, t: frac, changed: changed[4])
                        ElasticDigit(digit: digits[5], size: size * 0.45, t: frac, changed: changed[5])
                    }
                    .opacity(0.6).padding(.leading, 3)
                }
            }
        }
    }
}

struct AnalogClock: View {
    var size: CGFloat = 80
    var accent: Color = .orange
    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 30)) { ctx in
            let c = Calendar.current.dateComponents([.hour, .minute, .second, .nanosecond], from: ctx.date)
            let s = Double(c.second ?? 0) + Double(c.nanosecond ?? 0) / 1e9
            let m = Double(c.minute ?? 0) + s / 60
            let h = Double((c.hour ?? 0) % 12) + m / 60
            ZStack {
                Circle().fill(Color.white.opacity(0.08))
                ForEach(0..<12, id: \.self) { i in
                    Capsule().fill(Color.white.opacity(i % 3 == 0 ? 0.8 : 0.35))
                        .frame(width: i % 3 == 0 ? 2 : 1.2, height: size * 0.07)
                        .offset(y: -size * 0.42).rotationEffect(.degrees(Double(i) * 30))
                }
                hand(width: 3, length: 0.26, angle: h * 30, color: .white)
                hand(width: 2, length: 0.38, angle: m * 6, color: .white)
                hand(width: 1, length: 0.42, angle: s * 6, color: accent)
                Circle().fill(accent).frame(width: 5, height: 5)
            }
            .frame(width: size, height: size)
        }
    }
    private func hand(width: CGFloat, length: CGFloat, angle: Double, color: Color) -> some View {
        Capsule().fill(color).frame(width: width, height: size * length)
            .offset(y: -size * length / 2).rotationEffect(.degrees(angle))
    }
}

func worldTime(_ tz: String) -> String {
    let f = DateFormatter(); f.dateFormat = "HH:mm"; f.timeZone = TimeZone(identifier: tz); return f.string(from: Date())
}
let longDate: DateFormatter = { let f = DateFormatter(); f.locale = Locale(identifier: "fr_FR"); f.dateFormat = "EEEE d MMMM"; return f }()

struct ClockWidget: View {
    let style: WidgetStyle
    @Environment(\.notchTheme) var theme
    var body: some View {
        Card(width: HomeWidget(.clock, style).width) {
            switch style {
            case .small:
                AnalogClock(size: 86, accent: theme.accent == .white ? .orange : theme.accent).frame(maxWidth: .infinity, maxHeight: .infinity)
            case .wide:
                HStack(spacing: 14) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(longDate.string(from: Date()).capitalized).font(.system(size: 11, weight: .semibold)).foregroundColor(secondary)
                        ElasticClock(size: 38)
                    }
                    Spacer(minLength: 0)
                    VStack(alignment: .trailing, spacing: 6) {
                        city("New York", "America/New_York")
                        city("Tokyo", "Asia/Tokyo")
                    }
                }
                .frame(maxHeight: .infinity)
            default:
                VStack(alignment: .leading, spacing: 2) {
                    Text(longDate.string(from: Date()).capitalized).font(.system(size: 10, weight: .semibold)).foregroundColor(secondary).lineLimit(1)
                    Spacer(minLength: 0)
                    ElasticClock(size: 34)
                    Spacer(minLength: 0)
                }
            }
        }
    }
    private func city(_ name: String, _ tz: String) -> some View {
        VStack(alignment: .trailing, spacing: 0) {
            Text(worldTime(tz)).font(.system(size: 15, weight: .bold, design: .rounded).monospacedDigit()).foregroundColor(.white)
            Text(name).font(.system(size: 9)).foregroundColor(tertiary)
        }
    }
}

struct ClockDetail: View {
    var body: some View {
        HStack(spacing: 10) {
            detailPanel {
                VStack(spacing: 10) {
                    AnalogClock(size: 130)
                    Text(longDate.string(from: Date()).capitalized).font(.system(size: 12, weight: .semibold)).foregroundColor(secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .frame(width: 220)
            detailPanel {
                VStack(alignment: .leading, spacing: 10) {
                    ElasticClock(size: 44)
                    Rectangle().fill(Color.white.opacity(0.08)).frame(height: 1)
                    ForEach([("Paris", "Europe/Paris"), ("Londres", "Europe/London"), ("New York", "America/New_York"),
                             ("San Francisco", "America/Los_Angeles"), ("Tokyo", "Asia/Tokyo")], id: \.0) { c in
                        HStack {
                            Text(c.0).font(.system(size: 12)).foregroundColor(.white)
                            Spacer()
                            Text(worldTime(c.1)).font(.system(size: 13, weight: .semibold, design: .rounded).monospacedDigit()).foregroundColor(secondary)
                        }
                    }
                }
            }
        }
    }
}

// MARK: - Registration

extension HomeCard { static let clock = HomeCard(rawValue: "clock") }

extension WidgetSpec {
    static let clock = WidgetSpec(.clock, "Horloge", looks: [(.standard, 170), (.small, 112), (.wide, 300)],
        view: { _, st in AnyView(ClockWidget(style: st)) }, detail: { _ in AnyView(ClockDetail()) })
}
