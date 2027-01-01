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

/// iPhone-like page dots; click to switch, hover shows the name.
struct PageDots: View {
    @ObservedObject var m: IslandModel
    var body: some View {
        HStack(spacing: 7) {
            ForEach(Array(m.pages.enumerated()), id: \.element.id) { i, p in
                Circle().fill(i == m.pageIndex ? Color.white : Color.white.opacity(0.3))
                    .frame(width: 6, height: 6)
                    .padding(3).contentShape(Rectangle())
                    .onTapGesture { withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) { m.pageIndex = i } }
                    .help(p.name)
            }
        }
        .padding(.horizontal, 6).padding(.vertical, 3)
        .background(Capsule().fill(Color.white.opacity(0.06)))
        // Swiping over the dots turns the page (over the widgets, it scrolls the page's row).
        .padding(4).contentShape(Rectangle())
        .onHover { m.overDots = $0 }
        .onDisappear { m.overDots = false }
    }
}
