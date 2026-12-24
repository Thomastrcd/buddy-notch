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

/// Themes page: a mini island per theme.
struct ThemesEditor: View {
    @ObservedObject var m: IslandModel
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                sectionTitle("THÈME DE LA PAGE")
                if m.pages.indices.contains(m.pageIndex) {
                    Label(m.pages[m.pageIndex].name, systemImage: m.pages[m.pageIndex].symbol)
                        .font(.system(size: 10, weight: .semibold)).foregroundColor(.white)
                }
                Spacer()
            }
            .padding(.horizontal, 18)
            ScrollView(showsIndicators: false) {
                LazyVGrid(columns: Array(repeating: GridItem(.fixed(100), spacing: 10), count: 5), spacing: 10) {
                    ForEach(ThemeID.allCases) { t in tile(t) }
                }
                .padding(.horizontal, 18).padding(.bottom, 6)
            }
        }
    }

    private func tile(_ t: ThemeID) -> some View {
        let on = m.theme == t
        let tk = t.tokens
        return Button { choose(t) } label: {
            VStack(spacing: 4) {
                ZStack(alignment: .top) {
                    ThemeBackdrop(theme: t, photo: m.homePhoto, band: 8)
                    if t == .photo && m.homePhoto == nil {
                        Image(systemName: "photo.on.rectangle").font(.system(size: 16)).foregroundColor(secondary)
                            .frame(maxHeight: .infinity)
                    }
                    // Notch + two tiny cards + accent dot.
                    Capsule().fill(Color.black).frame(width: 28, height: 6).offset(y: -1)
                    HStack(spacing: 4) {
                        RoundedRectangle(cornerRadius: 5, style: .continuous).fill(tk.surface)
                            .overlay(RoundedRectangle(cornerRadius: 5, style: .continuous).strokeBorder(tk.stroke, lineWidth: 0.8))
                            .overlay(alignment: .topLeading) { Circle().fill(tk.accent).frame(width: 5, height: 5).padding(4) }
                        RoundedRectangle(cornerRadius: 5, style: .continuous).fill(tk.surface)
                            .overlay(RoundedRectangle(cornerRadius: 5, style: .continuous).strokeBorder(tk.stroke, lineWidth: 0.8))
                    }
                    .padding(.horizontal, 8).padding(.top, 14).padding(.bottom, 7)
                }
                .frame(width: 100, height: 56)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(on ? tk.accent : Color.white.opacity(0.1), lineWidth: on ? 2 : 1))
                Text(t == .photo ? (m.homePhoto == nil ? "Photo…" : "Photo") : t.animated ? "\(t.title) ✦" : t.title)
                    .font(.system(size: 10, weight: on ? .bold : .medium)).foregroundColor(on ? .white : secondary)
            }
        }
        .buttonStyle(.plain)
        .contextMenu {
            if t == .photo { Button("Choisir une autre photo…") { pickPhoto() } }
        }
    }

    private func choose(_ t: ThemeID) {
        if t == .photo && m.homePhoto == nil { pickPhoto(); return }
        withAnimation(.easeOut(duration: 0.25)) { m.theme = t }
    }

    private func pickPhoto() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image]
        panel.allowsMultipleSelection = false
        panel.message = "Choisis une photo pour le thème de l'encoche"
        NSApp.activate(ignoringOtherApps: true)
        panel.begin { resp in
            guard resp == .OK, let url = panel.url, let img = NSImage(contentsOf: url) else { return }
            IslandModel.defaults.set(url.path, forKey: "homePhoto")
            m.homePhoto = img
            m.theme = .photo
        }
    }
}
