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

struct CompactView: View {
    @ObservedObject var m: IslandModel
    var body: some View {
        HStack(spacing: 0) {
            left.frame(width: IslandModel.ear)
            Spacer(minLength: m.notchW)
            right.frame(width: IslandModel.ear)
        }
        .frame(height: m.notchH)
    }

    /// The notch and the right ear in the buddy row's coordinates (the row is centred in the left ear).
    private var sneakGeometry: BuddySneak {
        let n = CGFloat(max(1, LumiRow.buddies(m.sessions, subagents: m.subagents).count))
        let rowW = max(13 * 4.6, n * 13 * 2.2)
        let notchStart = IslandModel.ear - (IslandModel.ear - rowW) / 2
        return BuddySneak(notch: notchStart...(notchStart + m.notchW),
                          ear: (notchStart + m.notchW)...(notchStart + m.notchW + IslandModel.ear))
    }

    private var meetingFirst: CalEvent? {
        guard m.agent == .idle, !m.sessions.contains(where: { $0.state == .attention }) else { return nil }
        return m.meetingSoon
    }

    @ViewBuilder private var left: some View {
        if let e = meetingFirst {
            HStack(spacing: 4) {
                RoundedRectangle(cornerRadius: 1.5).fill(e.color).frame(width: 3, height: 14)
                Image(systemName: "video.fill").font(.system(size: 11, weight: .semibold)).foregroundColor(.white)
            }
            .help(e.title)
        } else {
            agentLeft
        }
    }

    @ViewBuilder private var agentLeft: some View {
        switch m.agent {
        case .approved:  Image(systemName: "checkmark.circle.fill").foregroundColor(.green).font(.system(size: 15))
        case .denied:    Image(systemName: "xmark.circle.fill").foregroundColor(.red).font(.system(size: 15))
        case .idle:
            if !m.sessions.isEmpty {
                LumiRow(sessions: m.sessions, subagents: m.subagents, size: 13, music: m.music.playing, sneak: sneakGeometry)
            } else {
                Artwork(image: m.music.artwork, size: 20)
            }
        }
    }

    @ViewBuilder private var right: some View {
        let label: (String, Color)? = {
            switch m.agent {
            case .approved: return ("Autorisé", .green)
            case .denied:   return ("Refusé", .red)
            case .idle:
                if m.sessions.contains(where: { $0.state == .attention }) { return ("attend", .orange) }
                if m.sessions.contains(where: { $0.state == .done }) { return ("fini", .green) }
                return nil
            }
        }()
        if let e = meetingFirst {
            let mins = Int((e.start.timeIntervalSince(m.clock) / 60).rounded(.up))
            Text(mins <= 0 ? "maintenant" : "dans \(mins) min")
                .font(.system(size: 11, weight: .semibold)).foregroundColor(mins <= 1 ? .orange : .white)
                .lineLimit(1).minimumScaleFactor(0.8)
        } else if m.agent == .idle, let waiting = m.sessions.first(where: { $0.state == .attention }) {
            // Say who is waiting: logo + "attend".
            HStack(spacing: 4) {
                AgentLogo(agent: waiting.agent, size: 12)
                Text("attend").font(.system(size: 11, weight: .semibold)).foregroundColor(.orange)
            }
        } else if let label {
            Text(label.0).font(.system(size: 11, weight: .semibold)).foregroundColor(label.1)
        } else if let w = m.sessions.first(where: { $0.state == .working }) {
            // Same clock as the agent: from the prompt (turn start), not from the last state change.
            Elapsed(since: w.turnStart ?? w.since).foregroundColor(secondary)
        } else if m.music.playing {
            Equalizer()
        }
    }
}
