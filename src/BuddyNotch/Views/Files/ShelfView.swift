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

struct DropZoneView: View {
    var body: some View {
        RoundedRectangle(cornerRadius: 16, style: .continuous)
            .strokeBorder(style: StrokeStyle(lineWidth: 1.5, dash: [6, 5]))
            .foregroundColor(Color.white.opacity(0.5))
            .overlay(
                VStack(spacing: 6) {
                    Image(systemName: "tray.and.arrow.down.fill").font(.system(size: 22)).foregroundColor(.white)
                    Text("Dépose ici pour l'étagère").font(.system(size: 12, weight: .semibold)).foregroundColor(.white)
                })
            .padding(.horizontal, 18).padding(.bottom, 14)
    }
}

struct ShelfView: View {
    @ObservedObject var m: IslandModel
    var body: some View {
        if m.shelf.isEmpty {
            VStack(spacing: 6) {
                Image(systemName: "tray").font(.system(size: 20)).foregroundColor(tertiary)
                Text("Glisse des fichiers sur l'encoche pour les garder ici")
                    .font(.system(size: 12)).foregroundColor(secondary)
            }
            .frame(maxWidth: .infinity).frame(height: 112)
        } else {
            HStack(spacing: 8) {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(m.shelf, id: \.self) { url in
                            VStack(spacing: 5) {
                                Image(nsImage: NSWorkspace.shared.icon(forFile: url.path))
                                    .resizable().frame(width: 44, height: 44)
                                Text(url.lastPathComponent).font(.system(size: 10)).foregroundColor(.white)
                                    .lineLimit(2).multilineTextAlignment(.center)
                            }
                            .padding(8)
                            .frame(width: 96, height: 112)
                            .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Color.white.opacity(0.06)))
                            .onDrag { NSItemProvider(contentsOf: url) ?? NSItemProvider() }
                            .onTapGesture(count: 2) { NSWorkspace.shared.open(url) }
                            .contextMenu {
                                Button("Ouvrir") { NSWorkspace.shared.open(url) }
                                Button("Envoyer par AirDrop") { m.airDrop([url]) }
                                Button("Afficher dans le Finder") { NSWorkspace.shared.activateFileViewerSelecting([url]) }
                                Divider()
                                Button("Retirer de l'étagère") { m.shelf.removeAll { $0 == url } }
                            }
                            .help("Glisse vers une app · double-clic pour ouvrir · clic droit pour plus")
                        }
                    }
                    .padding(.leading, 14)
                }
                VStack(spacing: 6) {
                    side("AirDrop", "airplayaudio") { m.airDrop(m.shelf) }
                    side("Tout retirer", "xmark") { m.shelf.removeAll() }
                }
                .padding(.trailing, 14)
            }
            .frame(height: 112)
        }
    }
    private func side(_ t: String, _ sym: String, _ a: @escaping () -> Void) -> some View {
        Button(action: a) {
            Label(t, systemImage: sym).font(.system(size: 11, weight: .semibold)).foregroundColor(.white)
                .frame(width: 104, height: 30)
                .background(Capsule().fill(Color.white.opacity(0.1)))
        }
        .buttonStyle(.plain)
    }
}
