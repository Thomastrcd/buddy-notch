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

/// Card-like container with a custom background (art, post-it…).
struct WidgetBox<Content: View, Background: View>: View {
    let width: CGFloat
    var padding: CGFloat
    let background: Background
    let content: Content
    @Environment(\.notchTheme) var theme
    init(width: CGFloat, padding: CGFloat = 12, @ViewBuilder background: () -> Background, @ViewBuilder content: () -> Content) {
        self.width = width; self.padding = padding; self.background = background(); self.content = content()
    }
    var body: some View {
        content
            .padding(padding)
            .frame(width: width, height: 112, alignment: .topLeading)
            .background(background)
            .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(theme.stroke, lineWidth: 1))
    }
}

func roundButton(_ symbol: String, _ size: CGFloat, dark: Bool = false, _ action: @escaping () -> Void) -> some View {
    Button(action: action) {
        Image(systemName: symbol).font(.system(size: size * 0.42, weight: .bold))
            .foregroundColor(dark ? .white : .black)
            .frame(width: size, height: size)
            .background(Circle().fill(dark ? Color.black.opacity(0.55) : Color.white))
            .contentShape(Circle())
    }
    .buttonStyle(.plain)
}
