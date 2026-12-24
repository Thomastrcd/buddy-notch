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

struct MusicMiniWidget: View {
    @ObservedObject var m: IslandModel
    var body: some View {
        WidgetBox(width: 112, padding: 8) {
            ZStack {
                if let img = m.music.artwork {
                    Image(nsImage: img).resizable().aspectRatio(contentMode: .fill)
                } else {
                    LinearGradient(colors: [Color(red: 1, green: 0.3, blue: 0.45), Color(red: 0.55, green: 0.2, blue: 0.9)],
                                   startPoint: .topLeading, endPoint: .bottomTrailing)
                    Image(systemName: "music.note").font(.system(size: 30, weight: .semibold)).foregroundColor(.white.opacity(0.8))
                }
                LinearGradient(colors: [.clear, .black.opacity(0.65)], startPoint: .center, endPoint: .bottom)
            }
        } content: {
            VStack(alignment: .leading) {
                Spacer(minLength: 0)
                HStack(alignment: .bottom) {
                    Text(m.music.title.isEmpty ? "Musique" : m.music.title)
                        .font(.system(size: 10, weight: .semibold)).foregroundColor(.white).lineLimit(2)
                    Spacer(minLength: 2)
                    roundButton(m.music.playing ? "pause.fill" : "play.fill", 28) { m.musicAction?("playpause") }
                }
            }
        }
    }
}

struct MusicArtWidget: View {
    @ObservedObject var m: IslandModel
    var body: some View {
        WidgetBox(width: 300) {
            ZStack {
                if let img = m.music.artwork {
                    Image(nsImage: img).resizable().aspectRatio(contentMode: .fill).blur(radius: 24).scaleEffect(1.3)
                } else {
                    LinearGradient(colors: [Color(red: 0.3, green: 0.1, blue: 0.5), Color(red: 0.1, green: 0.3, blue: 0.6)],
                                   startPoint: .topLeading, endPoint: .bottomTrailing)
                }
                Color.black.opacity(0.35)
            }
        } content: {
            HStack(spacing: 12) {
                Artwork(image: m.music.artwork, size: 86).shadow(color: .black.opacity(0.4), radius: 8, y: 4)
                VStack(alignment: .leading, spacing: 2) {
                    Text(m.music.title.isEmpty ? "Rien en lecture" : m.music.title)
                        .font(.system(size: 14, weight: .bold)).foregroundColor(.white).lineLimit(2)
                    Text(m.music.artist).font(.system(size: 11, weight: .medium)).foregroundColor(.white.opacity(0.75)).lineLimit(1)
                    Spacer(minLength: 0)
                    HStack(spacing: 14) {
                        plain("backward.fill") { m.musicAction?("previous track") }
                        roundButton(m.music.playing ? "pause.fill" : "play.fill", 32) { m.musicAction?("playpause") }
                        plain("forward.fill") { m.musicAction?("next track") }
                    }
                }
            }
        }
    }
    private func plain(_ s: String, _ a: @escaping () -> Void) -> some View {
        Button(action: a) {
            Image(systemName: s).font(.system(size: 14, weight: .semibold)).foregroundColor(.white)
                .frame(width: 26, height: 26).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

struct MusicDetail: View {
    @ObservedObject var m: IslandModel
    var body: some View {
        let mu = m.music
        HStack(alignment: .top, spacing: 18) {
            Artwork(image: mu.artwork, size: 150)
                .shadow(color: .black.opacity(0.5), radius: 12, y: 6)
            VStack(alignment: .leading, spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(mu.title.isEmpty ? "Rien en lecture" : mu.title)
                        .font(.system(size: 18, weight: .bold)).foregroundColor(.white).lineLimit(2)
                    Text(mu.artist).font(.system(size: 13, weight: .medium)).foregroundColor(secondary).lineLimit(1)
                    if !mu.album.isEmpty {
                        Text(mu.album).font(.system(size: 11)).foregroundColor(tertiary).lineLimit(1)
                    }
                }
                Spacer(minLength: 0)
                MusicTimeline(m: m)
                HStack(spacing: 34) {
                    big("backward.fill", 18) { m.musicAction?("previous track") }
                    big(mu.playing ? "pause.fill" : "play.fill", 26) { m.musicAction?("playpause") }
                    big("forward.fill", 18) { m.musicAction?("next track") }
                }
                .frame(maxWidth: .infinity)
                HStack(spacing: 8) {
                    Image(systemName: "speaker.fill").font(.system(size: 10)).foregroundColor(secondary)
                    Slider(value: Binding(get: { max(0, m.music.volume) },
                                          set: { m.music.volume = $0; m.musicVolume?($0) }), in: 0...100)
                        .controlSize(.mini).disabled(mu.volume < 0)
                    Image(systemName: "speaker.wave.3.fill").font(.system(size: 10)).foregroundColor(secondary)
                    Button { openBundle(mu.app == "Spotify" ? "com.spotify.client" : "com.apple.Music") } label: {
                        Label("Ouvrir \(mu.app == "Spotify" ? "Spotify" : "Musique")", systemImage: "arrow.up.forward.app")
                            .font(.system(size: 11, weight: .medium)).foregroundColor(secondary)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .padding(.top, 4)
    }
    private func big(_ s: String, _ size: CGFloat, _ a: @escaping () -> Void) -> some View {
        Button(action: a) {
            Image(systemName: s).font(.system(size: size, weight: .semibold)).foregroundColor(.white)
                .frame(width: 40, height: 34).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// Music progress: click or drag anywhere on the bar to seek.
struct MusicTimeline: View {
    @ObservedObject var m: IslandModel
    var body: some View {
        let mu = m.music
        TimelineView(.periodic(from: .now, by: 0.5)) { ctx in
            let dur = mu.duration
            let frac = m.scrub ?? (dur > 0 ? mu.elapsed(ctx.date) / dur : 0)
            VStack(spacing: 1) {
                GeometryReader { geo in
                    let w = geo.size.width
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color.white.opacity(0.15)).frame(height: m.scrub == nil ? 4 : 6)
                        Capsule().fill(Color.white).frame(width: max(0, min(1, frac)) * w, height: m.scrub == nil ? 4 : 6)
                        Circle().fill(Color.white).frame(width: 10, height: 10)
                            .offset(x: max(0, min(1, frac)) * w - 5)
                            .opacity(m.scrub == nil ? 0 : 1)
                    }
                    .frame(height: 12)
                    .contentShape(Rectangle())
                    .gesture(DragGesture(minimumDistance: 0)
                        .onChanged { v in
                            guard dur > 0 else { return }
                            m.scrub = max(0, min(1, v.location.x / w))
                        }
                        .onEnded { v in
                            guard dur > 0 else { m.scrub = nil; return }
                            let f = max(0, min(1, v.location.x / w))
                            m.music.position = f * dur; m.music.at = Date()   // optimistic
                            m.scrub = nil
                            m.musicSeek?(f * dur)
                        })
                }
                .frame(height: 12)
                HStack {
                    Text(Self.time(dur > 0 ? frac * dur : mu.elapsed(ctx.date)))
                    Spacer()
                    Text(dur > 0 ? "-" + Self.time(dur - frac * dur) : "")
                }
                .font(.system(size: 9, weight: .medium).monospacedDigit()).foregroundColor(tertiary)
            }
            .animation(.easeOut(duration: 0.15), value: m.scrub == nil)
        }
        .opacity(mu.title.isEmpty ? 0.35 : 1)
        .disabled(mu.title.isEmpty)
    }
    static func time(_ s: Double) -> String {
        let t = Int(max(0, s).rounded())
        return t >= 3600 ? String(format: "%d:%02d:%02d", t / 3600, t / 60 % 60, t % 60) : String(format: "%d:%02d", t / 60, t % 60)
    }
}

/// Standard look of the widget.
struct MusicCard: View {
    @ObservedObject var m: IslandModel
    var body: some View {
        Card(width: 230) {
            VStack(alignment: .leading, spacing: 4) {
                // Artwork + title: click opens the music app.
                Button { m.detail = .music } label: {
                    HStack(alignment: .center, spacing: 9) {
                        Artwork(image: m.music.artwork, size: 46)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(m.music.title.isEmpty ? "Rien en lecture" : m.music.title)
                                .font(.system(size: 12, weight: .semibold)).foregroundColor(.white).lineLimit(1)
                            Text(m.music.artist.isEmpty ? "Musique" : m.music.artist)
                                .font(.system(size: 11)).foregroundColor(secondary).lineLimit(1)
                        }
                        Spacer(minLength: 0)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("Plus de détails")
                Spacer(minLength: 0)
                // Timeline only on the music page (click on the card).
                HStack(spacing: 26) {
                    control("backward.fill", 13) { m.musicAction?("previous track") }
                    control(m.music.playing ? "pause.fill" : "play.fill", 17) { m.musicAction?("playpause") }
                    control("forward.fill", 13) { m.musicAction?("next track") }
                }
                .frame(maxWidth: .infinity)
            }
        }
    }

    private func control(_ symbol: String, _ size: CGFloat, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: size, weight: .semibold)).foregroundColor(.white)
                .frame(width: 28, height: 20).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}


// MARK: - Registration

extension HomeCard { static let music = HomeCard(rawValue: "music") }

extension WidgetSpec {
    static let music = WidgetSpec(.music, "Musique", looks: [(.standard, 230), (.small, 112), (.art, 300)],
        view: { m, st in
            switch st {
            case .small: return AnyView(MusicMiniWidget(m: m))
            case .art: return AnyView(MusicArtWidget(m: m))
            default: return AnyView(MusicCard(m: m))
            }
        },
        detail: { AnyView(MusicDetail(m: $0)) })
}
