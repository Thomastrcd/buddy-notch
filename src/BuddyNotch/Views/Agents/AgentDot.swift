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

/// Agent logo with its state: soft white pulse = working, orange pulse = needs you, green ring + check = done.
struct AgentDot: View {
    let session: AgentSession
    var size: CGFloat = 16
    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 30, paused: session.state == .done)) { ctx in
            let p = ctx.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 1.4) / 1.4
            let ring: Color = session.state == .working ? .white : session.color
            ZStack {
                if session.state != .done {
                    Circle().stroke(ring.opacity(0.7 * (1 - p)), lineWidth: 1.5)
                        .frame(width: size + 2 + 8 * p, height: size + 2 + 8 * p)
                }
                AgentLogo(agent: session.agent, size: size)
                    .opacity(session.state == .working ? 0.75 + 0.25 * (1 - p) : 1)
                if session.state != .working {
                    Circle().stroke(session.color, lineWidth: 1.5).frame(width: size + 4, height: size + 4)
                        .shadow(color: session.color.opacity(0.9), radius: 4)
                }
            }
            .frame(width: size + 6, height: size + 6)
            .overlay(alignment: .bottomTrailing) {
                if session.state == .done {
                    Image(systemName: "checkmark.circle.fill").font(.system(size: size * 0.5))
                        .foregroundColor(.green).background(Circle().fill(Color.black))
                        .offset(x: 2, y: 2)
                }
            }
        }
    }
}

struct Elapsed: View {
    let since: Date
    var body: some View {
        TimelineView(.periodic(from: since, by: 1)) { ctx in
            let s = max(0, Int(ctx.date.timeIntervalSince(since)))
            Text(String(format: "%d:%02d", s / 60, s % 60)).font(.system(size: 11, weight: .medium).monospacedDigit())
        }
    }
}
