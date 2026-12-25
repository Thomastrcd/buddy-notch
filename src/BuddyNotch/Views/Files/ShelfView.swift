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

enum DropTarget { case shelf, airdrop }

/// Reads the file URLs of dropped items, then calls back on the main thread.
func loadFileURLs(_ providers: [NSItemProvider], _ done: @escaping ([URL]) -> Void) {
    let group = DispatchGroup(); var urls: [URL] = []; let lock = NSLock()
    for p in providers where p.canLoadObject(ofClass: NSURL.self) {
        group.enter()
        _ = p.loadObject(ofClass: NSURL.self) { obj, _ in
            if let u = obj as? NSURL as URL? { lock.lock(); urls.append(u); lock.unlock() }
            group.leave()
        }
    }
    group.notify(queue: .main) { if !urls.isEmpty { done(urls) } }
}

/// Opens as soon as a file is picked up anywhere: drop on the shelf, or straight to AirDrop.
struct DropZoneView: View {
    @ObservedObject var m: IslandModel
    var body: some View {
        HStack(spacing: 10) {
            zone(.shelf, "tray.and.arrow.down.fill", "Étagère", "Garder sous la main") { m.addToShelf($0) }
            zone(.airdrop, "dot.radiowaves.left.and.right", "AirDrop", "Envoyer à un appareil") { m.airDrop($0) }
        }
        .padding(.horizontal, 18).padding(.bottom, 14)
    }
    private func zone(_ t: DropTarget, _ sym: String, _ title: String, _ sub: String, _ action: @escaping ([URL]) -> Void) -> some View {
        let on = m.dropTarget == t
        return RoundedRectangle(cornerRadius: 16, style: .continuous)
            .fill(Color.white.opacity(on ? 0.16 : 0.05))
            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(style: StrokeStyle(lineWidth: 1.5, dash: on ? [] : [6, 5]))
                .foregroundColor(on ? (t == .airdrop ? Color.blue : .white) : Color.white.opacity(0.4)))
            .overlay(
                VStack(spacing: 4) {
                    Image(systemName: sym).font(.system(size: 22, weight: .semibold))
                        .foregroundColor(t == .airdrop ? Color(red: 0.35, green: 0.7, blue: 1) : .white)
                        .scaleEffect(on ? 1.15 : 1)
                    Text(title).font(.system(size: 12, weight: .semibold)).foregroundColor(.white)
                    Text(sub).font(.system(size: 10)).foregroundColor(secondary)
                })
            .animation(.spring(response: 0.25, dampingFraction: 0.7), value: on)
            .onDrop(of: [.fileURL], isTargeted: Binding(get: { m.dropTarget == t },
                                                         set: { m.dropTarget = $0 ? t : (m.dropTarget == t ? nil : m.dropTarget) })) { providers in
                loadFileURLs(providers) { urls in m.dropReady = false; m.dropTarget = nil; action(urls) }
                return true
            }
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
                            .onDrag { m.draggingFromShelf = true; return NSItemProvider(contentsOf: url) ?? NSItemProvider() }
                            .onTapGesture(count: 2) { NSWorkspace.shared.open(url) }
                            .contextMenu {
                                Button("Ouvrir") { NSWorkspace.shared.open(url) }
                                Button("Envoyer par AirDrop") { m.airDrop([url]) }
                                Button("Partager…") { m.share?([url]) }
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
                    side("AirDrop", "dot.radiowaves.left.and.right") { m.airDrop(m.shelf) }
                    side("Partager…", "square.and.arrow.up") { m.share?(m.shelf) }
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
                .frame(width: 104, height: 26)
                .background(Capsule().fill(Color.white.opacity(0.1)))
        }
        .buttonStyle(.plain)
    }
}
