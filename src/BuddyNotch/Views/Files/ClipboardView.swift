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

let relativeFormatter: RelativeDateTimeFormatter = {
    let f = RelativeDateTimeFormatter()
    f.locale = Locale(identifier: "fr_FR"); f.unitsStyle = .short
    return f
}()

struct ClipboardView: View {
    @ObservedObject var m: IslandModel

    var body: some View {
        if m.filteredClips.isEmpty {
            VStack(spacing: 6) {
                Image(systemName: m.clips.isEmpty ? "doc.on.clipboard" : "magnifyingglass")
                    .font(.system(size: 20)).foregroundColor(tertiary)
                Text(m.clips.isEmpty ? "Rien de copié pour l'instant" : "Aucun résultat")
                    .font(.system(size: 12)).foregroundColor(secondary)
            }
            .frame(maxWidth: .infinity).frame(height: 112)
        } else {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(m.filteredClips) { item in
                        ClipCard(item: item, copied: m.copiedID == item.id)
                            .onTapGesture { m.clipRestore?(item) }
                            .contextMenu {
                                Button("Copier") { m.clipRestore?(item) }
                                Button("Supprimer") { m.clipDelete?(item) }
                            }
                    }
                }
                .padding(.horizontal, 14)
            }
            .frame(height: 112)
        }
    }
}

struct ClipCard: View {
    let item: ClipItem
    let copied: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            content.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            HStack(spacing: 4) {
                Image(systemName: icon).font(.system(size: 9, weight: .semibold))
                Text(relativeFormatter.localizedString(for: item.date, relativeTo: Date()))
                    .font(.system(size: 10)).lineLimit(1)
            }
            .foregroundColor(tertiary)
        }
        .padding(10)
        .frame(width: 124, height: 112)
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Color.white.opacity(0.06)))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous)
            .strokeBorder(Color.white.opacity(copied ? 0.7 : 0.06), lineWidth: copied ? 1.5 : 1))
        .overlay {
            if copied {
                Label("Copié", systemImage: "checkmark")
                    .font(.system(size: 11, weight: .semibold)).foregroundColor(.black)
                    .padding(.horizontal, 10).padding(.vertical, 5)
                    .background(Capsule().fill(Color.white))
                    .transition(.scale(scale: 0.8).combined(with: .opacity))
            }
        }
        .animation(.spring(response: 0.3, dampingFraction: 0.7), value: copied)
        .contentShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private var icon: String {
        switch item.kind {
        case .text: return "text.alignleft"
        case .image: return "photo"
        case .files: return "doc"
        }
    }

    @ViewBuilder private var content: some View {
        switch item.kind {
        case .text:
            Text(item.preview).font(.system(size: 11)).foregroundColor(.white).lineLimit(5)
        case .image(let thumb, _):
            Image(nsImage: thumb).resizable().aspectRatio(contentMode: .fill)
                .frame(width: 104, height: 66)
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        case .files(let urls):
            VStack(alignment: .leading, spacing: 4) {
                Image(nsImage: NSWorkspace.shared.icon(forFile: urls[0].path)).resizable().frame(width: 34, height: 34)
                Text(item.preview).font(.system(size: 11)).foregroundColor(.white).lineLimit(2)
            }
        }
    }
}
