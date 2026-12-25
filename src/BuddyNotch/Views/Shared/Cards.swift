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

struct Card<Content: View>: View {
    let width: CGFloat
    let content: Content
    @Environment(\.notchTheme) var theme
    init(width: CGFloat, @ViewBuilder content: () -> Content) { self.width = width; self.content = content() }
    var body: some View {
        content
            .padding(12)
            .frame(width: width, height: 112, alignment: .topLeading)
            .background(Surface(radius: 20))
    }
}

/// Themed card background (fill + hairline, or outline for Néon).
struct Surface: View {
    var radius: CGFloat = 20
    @Environment(\.notchTheme) var theme
    var body: some View {
        if theme.glass {
            // Clear glass pebble on the glass island: refracts what is behind, light rim on top.
            // Frosted plate on the glass island: light fill, top sheen and a specular rim.
            RoundedRectangle(cornerRadius: radius, style: .continuous)
                .fill(LinearGradient(colors: [.white.opacity(0.13), .white.opacity(0.05)], startPoint: .top, endPoint: .bottom))
                .overlay(RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .strokeBorder(LinearGradient(colors: [.white.opacity(0.55), .white.opacity(0.05), .white.opacity(0.05), .white.opacity(0.28)],
                                                 startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 1))
        } else {
            RoundedRectangle(cornerRadius: radius, style: .continuous).fill(theme.surface)
                .overlay(RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .strokeBorder(theme.stroke, lineWidth: theme.outlined ? 1.2 : 1))
        }
    }
}

/// Icon + title at the top of a widget, icon in the theme accent.
struct WidgetHeader: View {
    let symbol: String
    let title: String
    var tint: Color? = nil
    @Environment(\.notchTheme) var theme
    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: symbol).font(.system(size: 10, weight: .bold)).foregroundColor(tint ?? theme.accent)
            Text(title).font(.system(size: 11, weight: .semibold)).foregroundColor(secondary)
        }
    }
}
