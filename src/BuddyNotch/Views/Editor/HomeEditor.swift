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

/// Editor header: page switch + "Terminé".
struct EditorHeader: View {
    @ObservedObject var m: IslandModel
    var body: some View {
        HStack {
            Text("Personnaliser").font(.system(size: 13, weight: .bold)).foregroundColor(.white)
            Spacer()
            Button { withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) { m.editingHome = false } } label: {
                Text(m.jiggle ? "Retour" : "Terminé").font(.system(size: 11, weight: .semibold)).foregroundColor(.black)
                    .padding(.horizontal, 12).padding(.vertical, 4)
                    .background(Capsule().fill(Color.white))
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 18)
    }
}

/// One place for everything: pages on the left, the selected page's widgets or theme on the right.
struct HomeEditor: View {
    @ObservedObject var m: IslandModel
    var body: some View {
        HStack(alignment: .top, spacing: 0) {
            PagesSidebar(m: m).frame(width: 180)
            Rectangle().fill(Color.white.opacity(0.08)).frame(width: 1).padding(.vertical, 4)
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 2) {
                    seg(.widgets, "square.grid.2x2.fill", "Widgets")
                    seg(.themes, "paintpalette.fill", "Thème")
                }
                .padding(2)
                .background(Capsule().fill(Color.white.opacity(0.06)))
                .padding(.horizontal, 18)
                Group {
                    switch m.editorPage {
                    case .widgets: WidgetsEditor(m: m)
                    case .themes: ThemesEditor(m: m)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(height: 222, alignment: .top)
    }
    private func seg(_ p: IslandModel.EditorPage, _ symbol: String, _ title: String) -> some View {
        let on = m.editorPage == p
        return Button { withAnimation(.easeOut(duration: 0.2)) { m.editorPage = p } } label: {
            Label(title, systemImage: symbol).font(.system(size: 11, weight: .semibold))
                .foregroundColor(on ? .white : secondary)
                .padding(.horizontal, 10).padding(.vertical, 3)
                .background(Capsule().fill(on ? m.theme.tokens.accent.opacity(m.theme == .night ? 0.16 : 0.28) : .clear))
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }
}
