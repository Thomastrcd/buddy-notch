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

/// Full page of a home card, opened by a click on the card.
struct DetailView: View {
    @ObservedObject var m: IslandModel
    let card: HomeCard
    var body: some View {
        Group { card.spec?.detail(m) ?? AnyView(EmptyView()) }
        .padding(.horizontal, 18)
        .frame(height: 222, alignment: .top)
    }
}

func openBundle(_ bundle: String) {
    if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundle) {
        NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration()) { _, _ in }
    }
}

func detailPanel<C: View>(@ViewBuilder _ c: () -> C) -> some View {
    c().padding(12)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Surface(radius: 20))
}
