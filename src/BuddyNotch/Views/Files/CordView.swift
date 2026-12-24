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

/// Screenshots hanging on a cord at the right edge of the screen.
struct CordView: View {
    @ObservedObject var m: IslandModel
    static let width: CGFloat = 150
    var body: some View {
        HStack(spacing: 0) {
            Spacer(minLength: 0)
            if m.cordOpen {
                VStack(alignment: .trailing, spacing: 10) {
                    ForEach(Array(m.shots.enumerated()), id: \.element.id) { i, shot in
                        Image(nsImage: shot.thumb).resizable().aspectRatio(contentMode: .fill)
                            .frame(width: 120, height: 76).clipped()
                            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                            .padding(4)
                            .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(Color.white))
                            .shadow(color: .black.opacity(0.35), radius: 6, y: 3)
                            .overlay(alignment: .bottomLeading) {
                                if shot.isVideo {
                                    Image(systemName: "play.circle.fill").font(.system(size: 16)).foregroundColor(.white)
                                        .shadow(radius: 2).padding(9)
                                } else if shot.airdrop {
                                    Image(systemName: "airplayaudio").font(.system(size: 11, weight: .bold)).foregroundColor(.white)
                                        .padding(4).background(Circle().fill(Color.blue)).padding(8)
                                }
                            }
                            .rotationEffect(.degrees(i % 2 == 0 ? -2.5 : 2))
                            .onDrag { NSItemProvider(contentsOf: shot.url) ?? NSItemProvider() }
                            .onTapGesture { NSWorkspace.shared.open(shot.url) }
                            .contextMenu {
                                Button("Copier") {
                                    NSPasteboard.general.clearContents()
                                    NSPasteboard.general.writeObjects([shot.url as NSURL])
                                }
                                Button("Afficher dans le Finder") { NSWorkspace.shared.activateFileViewerSelecting([shot.url]) }
                                Button("Placer dans la corbeille") {
                                    NSWorkspace.shared.recycle([shot.url]) { _, _ in }
                                    m.shots.removeAll { $0.id == shot.id }
                                }
                                Divider()
                                Button("Retirer de la corde") { m.shots.removeAll { $0.id == shot.id } }
                                Button("Tout retirer") { m.shots.removeAll() }
                                Button("Masquer la corde") { m.cordOpen = false; m.cordHidden = true }
                            }
                            .transition(.move(edge: .trailing).combined(with: .opacity))
                    }
                }
                .padding(.vertical, 12).padding(.trailing, 10)
                .background(alignment: .trailing) {
                    // The cord.
                    Capsule().fill(Color.white.opacity(0.7)).frame(width: 2).padding(.trailing, 4)
                }
            } else if !m.shots.isEmpty && m.cordHidden {
                Color.clear.frame(width: 3, height: 120)
            } else if !m.shots.isEmpty {
                // Folded: a thin tab with the count.
                VStack(spacing: 4) {
                    Image(systemName: "camera.viewfinder").font(.system(size: 10, weight: .semibold))
                    Text("\(m.shots.count)").font(.system(size: 10, weight: .bold))
                }
                .foregroundColor(.white)
                .frame(width: 16, height: 54)
                .background(UnevenRoundedRectangle(topLeadingRadius: 8, bottomLeadingRadius: 8).fill(Color.black.opacity(0.85)))
                .contextMenu {
                    Button("Masquer la corde") { m.cordHidden = true }
                    Button("Tout retirer") { m.shots.removeAll() }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .trailing)
        .animation(.spring(response: 0.4, dampingFraction: 0.8), value: m.cordOpen)
        .animation(.spring(response: 0.4, dampingFraction: 0.8), value: m.shots)
        .environment(\.colorScheme, .dark)
    }
}
