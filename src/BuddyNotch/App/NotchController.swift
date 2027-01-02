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

final class NotchPanel: NSPanel {
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
    // Key only when the search field is clicked (becomesKeyOnlyIfNeeded).
    override var canBecomeKey: Bool { true }
}

final class FirstMouseHostingView<V: View>: NSHostingView<V> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

final class NotchController {
    let model: IslandModel
    private var panel: NotchPanel!
    private var collapseTimer: Timer?
    private var monitors: [Any] = []
    private var observers: [Any] = []          // NotificationCenter tokens
    private var panelW: CGFloat = 760
    private let panelH: CGFloat = 460

    init(model: IslandModel) { self.model = model }

    private var hoverStart: Date?
    /// Area that opened the island (notch or the wider pill): staying in it keeps the island open.
    private var openTrigger = NSRect.zero
    private var cord: NotchPanel!
    private var dragBaseline = NSPasteboard(name: .drag).changeCount
    private var dropClear: Timer?
    private var cordHover = false
    /// Screen the island lives on: the notched one, or the one under the mouse with "all screens".
    private var screen: NSScreen!

    /// An app is full screen on that screen: one of its normal windows covers the whole display, menu bar included.
    /// (Window bounds need no Screen Recording permission, only titles do.)
    /// The mouse went to a screen with a full-screen app: the island stays where it was (checked at most once a second).
    private var fullscreenCache: (frame: NSRect, at: Date, full: Bool)?
    private func fullscreenTarget(_ s: NSScreen) -> Bool {
        guard model.on(.hideFullscreen) else { return false }
        if let c = fullscreenCache, c.frame == s.frame, Date().timeIntervalSince(c.at) < 1 { return c.full }
        let full = fullscreenApp(on: s)
        fullscreenCache = (s.frame, Date(), full)
        return full
    }

    private func fullscreenApp(on s: NSScreen) -> Bool {
        guard let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
                as? [[String: Any]], let mainH = NSScreen.screens.first?.frame.height else { return false }
        let f = s.frame
        let target = CGRect(x: f.minX, y: mainH - f.maxY, width: f.width, height: f.height)   // CG: top-left origin
        let me = ProcessInfo.processInfo.processIdentifier
        return list.contains { w in
            guard (w[kCGWindowLayer as String] as? Int) == 0, (w[kCGWindowOwnerPID as String] as? pid_t) != me,
                  let d = w[kCGWindowBounds as String] as? NSDictionary,
                  let b = CGRect(dictionaryRepresentation: d as CFDictionary) else { return false }
            return b.integral == target.integral
        }
    }
    private var hiddenForFullscreen = false
    private var fullscreenChecked = Date.distantPast

    private func targetScreen() -> NSScreen {
        guard model.on(.allScreens), NSScreen.screens.count > 1 else { return notchedScreen() }
        let p = NSEvent.mouseLocation
        return NSScreen.screens.first { NSMouseInRect(p, $0.frame, false) } ?? screen ?? notchedScreen()
    }

    /// Moves the island (and the screenshot cord) to a screen, with that screen's notch or menu-bar size.
    private func place(_ s: NSScreen) {
        screen = s
        let mt = Self.metrics(s)
        model.notchW = mt.w; model.notchH = mt.h; model.hasNotch = mt.notch
        let f = panelFrame(s)
        panel.setFrame(f, display: true)
        panel.contentView?.frame = NSRect(origin: .zero, size: f.size)
        let cf = cordFrame(s)
        cord.setFrame(cf, display: true)
        cord.contentView?.frame = NSRect(origin: .zero, size: cf.size)
    }

    private func cordFrame(_ screen: NSScreen) -> NSRect {
        let h: CGFloat = 520
        return NSRect(x: screen.frame.maxX - CordView.width, y: screen.frame.midY - h / 2, width: CordView.width, height: h)
    }

    /// Where the cord content actually is (clicks pass through elsewhere).
    private func cordHitRect(_ screen: NSScreen) -> NSRect {
        let f = cordFrame(screen)
        if model.shots.isEmpty { return .zero }
        if model.cordHidden { return NSRect(x: f.maxX - 3, y: f.midY - 60, width: 3, height: 120) }
        if model.cordOpen {
            let h = CGFloat(model.shots.count) * 94 + 24
            return NSRect(x: f.maxX - 145, y: f.midY - h / 2, width: 145, height: h)
        }
        return NSRect(x: f.maxX - 18, y: f.midY - 30, width: 18, height: 60)
    }

    private func setupCord(_ screen: NSScreen) {
        let c = NotchPanel(contentRect: cordFrame(screen), styleMask: [.borderless, .nonactivatingPanel],
                           backing: .buffered, defer: false)
        c.level = .floating
        c.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        c.isOpaque = false; c.backgroundColor = .clear; c.hasShadow = false
        c.hidesOnDeactivate = false; c.becomesKeyOnlyIfNeeded = true
        c.ignoresMouseEvents = true
        let host = FirstMouseHostingView(rootView: CordView(m: model))
        host.sizingOptions = []
        host.frame = NSRect(origin: .zero, size: c.frame.size)
        c.contentView = host
        c.orderFrontRegardless()
        cord = c
    }

    /// Notch size, or a virtual one under the menu bar on screens without a notch.
    static func metrics(_ screen: NSScreen) -> (w: CGFloat, h: CGFloat, notch: Bool) {
        if screen.safeAreaInsets.top > 0, let l = screen.auxiliaryTopLeftArea, let r = screen.auxiliaryTopRightArea {
            return (max(120, r.minX - l.maxX), screen.safeAreaInsets.top, true)
        }
        let bar = screen.frame.maxY - screen.visibleFrame.maxY
        // No notch: draw one, sized like the MacBook's, in the middle of the menu bar.
        return (185, max(24, min(bar, 40)), false)
    }

    private func panelFrame(_ screen: NSScreen) -> NSRect {
        // Full screen width so the lights can run along the whole menu bar.
        panelW = screen.frame.width
        return NSRect(x: screen.frame.minX, y: screen.frame.maxY - panelH, width: panelW, height: panelH)
    }

    /// Screen plugged / unplugged / resolution changed.
    @objc private func screensChanged() { place(targetScreen()) }

    func setup() {
        let screen = notchedScreen()
        self.screen = screen
        // Fixed frame: only the island inside animates, the window never resizes.
        let frame = panelFrame(screen)
        let p = NotchPanel(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel],
                           backing: .buffered, defer: false)
        p.level = .popUpMenu
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        p.isOpaque = false; p.backgroundColor = .clear; p.hasShadow = false
        p.hidesOnDeactivate = false; p.becomesKeyOnlyIfNeeded = true
        p.ignoresMouseEvents = true

        let host = FirstMouseHostingView(rootView: IslandRoot(m: model))
        host.sizingOptions = []
        host.frame = NSRect(origin: .zero, size: frame.size)
        p.contentView = host
        panel = p
        p.orderFrontRegardless()
        setupCord(screen)
        place(targetScreen())

        model.onFinished = { [weak self] in self?.model.hovering = false }
        NotificationCenter.default.addObserver(self, selector: #selector(screensChanged),
                                               name: NSApplication.didChangeScreenParametersNotification, object: nil)
        startMonitors()
    }

    private func notchRect(_ screen: NSScreen) -> NSRect {
        let top = model.notchH
        if !model.hasNotch {
            // No notch: the empty middle of the menu bar is the trigger.
            return NSRect(x: screen.frame.midX - model.notchW / 2, y: screen.frame.maxY - top, width: model.notchW, height: top)
        }
        if let l = screen.auxiliaryTopLeftArea, let r = screen.auxiliaryTopRightArea {
            return NSRect(x: l.maxX, y: screen.frame.maxY - top, width: r.minX - l.maxX, height: top)
        }
        return NSRect(x: screen.frame.midX - model.notchW / 2, y: screen.frame.maxY - top,
                      width: model.notchW, height: top)
    }

    /// Current island rect in screen coordinates (target of the animation).
    private func islandRect(_ screen: NSScreen) -> NSRect {
        let mode = model.mode
        let size = model.size(mode)
        let w = size.width + 2 * model.shoulder(mode)
        return NSRect(x: screen.frame.midX - w / 2, y: screen.frame.maxY - model.topInset - size.height,
                      width: w, height: size.height)
    }

    private func startMonitors() {
        // .common so it still fires while a menu is open or the mouse is dragging.
        Repeating.every(0.05) { [weak self] in self?.tick() }

        // Right-click menu open: the pointer goes down into it, off the island. Keep the island open meanwhile.
        for (name, on) in [(NSMenu.didBeginTrackingNotification, true), (NSMenu.didEndTrackingNotification, false)] {
            let o = NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                guard let self else { return }
                self.menuTracking = on
                // Menu closed with the pointer down in it: stay open until the pointer comes back (or a click
                // elsewhere / Esc), so a chosen item (the inventory…) is there to see.
                if !on && self.model.hovering { self.heldByMenu = true }
            }
            observers.append(o)
        }

        // A click in another app closes the island, except while a permission waits.
        if let m = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown], handler: { [weak self] _ in
            guard let self, self.model.request == nil else { return }
            self.setHover(false)
        }) { monitors.append(m) }

        // Esc: close; on a permission, hand it back to the terminal. Needs Accessibility, else no-op.
        if let m = NSEvent.addGlobalMonitorForEvents(matching: .keyDown, handler: { [weak self] e in
            guard e.keyCode == 53, let self else { return }
            if self.model.request != nil { self.model.terminal() }
            else if self.model.prompterPlaying { self.model.prompterToggle() }
            else { self.setHover(false) }
        }) { monitors.append(m) }

        // Esc while typing in the search field (panel is key, global monitors don't see it).
        if let m = NSEvent.addLocalMonitorForEvents(matching: .keyDown, handler: { [weak self] e in
            guard e.keyCode == 53, let self else { return e }
            self.setHover(false)
            return nil
        }) { monitors.append(m) }

        // Click and drag on the home page (mouse users): scroll the row, then the pages past its ends.
        if let m = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .leftMouseDragged, .leftMouseUp], handler: { [weak self] e in
            self?.mouseDrag(e) ?? e
        }) { monitors.append(m) }

        // Two-finger swipe on the trackpad: pages follow the fingers, then snap (like the iPhone home screen).
        if let m = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel, handler: { [weak self] e in
            self?.pageSwipe(e) ?? e
        }) { monitors.append(m) }

        Repeating.every(1) { [weak self] in self?.model.pruneSessions() }
    }

    private var swipeAxis: Bool?          // true = horizontal (row scroll / page swipe), false = let it scroll
    private var swipeVelocity: CGFloat = 0
    private var lastSwipe = Date.distantPast
    private var lastFlip = Date.distantPast
    private var lastWheelEvent = Date.distantPast
    private var burstAtStart = true, burstAtEnd = true
    private var wheelPressure: CGFloat = 0
    private var edgeSince: Date?
    private var wheelPulling = false
    /// Share of the width a page must be pulled to flip when the gesture ends (the wheel asks for more).
    private var settleMin: CGFloat = 0.15
    private var wheelX: CGFloat = 0

    /// Safety net: if the gesture's "ended" never arrives (island closed, focus change…), settle the page anyway.
    private func settleSwipe() {
        guard model.pageDrag != 0, !dragging else { return }
        if wheelPulling {
            // Wheel at rest: spring back, never flip (flipping happens on enough pressure).
            // A real page waits a moment for the next notch; the rubber band at the first / last page doesn't.
            let rubber = (model.pageDrag > 0 && model.pageIndex == 0) || (model.pageDrag < 0 && model.pageIndex == model.pages.count - 1)
            guard Date().timeIntervalSince(lastSwipe) > (rubber ? 0.2 : 0.9) else { return }
            wheelPulling = false; wheelPressure = 0
            withAnimation(.spring(response: 0.38, dampingFraction: 0.86)) { model.pageDrag = 0 }
            return
        }
        guard Date().timeIntervalSince(lastSwipe) > 0.3 else { return }
        finishSwipe()
    }

    private func finishSwipe() {
        let m = model
        let width = m.size(.expanded).width
        var target = m.pageIndex
        if m.pageDrag < -width * settleMin || (m.pageDrag < -20 && swipeVelocity < -6) { target += 1 }
        if m.pageDrag > width * settleMin || (m.pageDrag > 20 && swipeVelocity > 6) { target -= 1 }
        settleMin = 0.15
        target = max(0, min(m.pages.count - 1, target))
        let back = target < m.pageIndex
        swipeVelocity = 0
        withAnimation(.spring(response: 0.38, dampingFraction: 0.86)) {
            m.pageIndex = target
            m.pageDrag = 0
            // Going back: land at the end of the previous page's row, like one continuous strip.
            if back {
                m.rowScroll = ScrollPosition(edge: .trailing)
                // That row was already at its end, so no scroll-geometry change will report it: set it here,
                // or the next wheel step starts from 0 and the row teleports to its start.
                m.rowX = m.rowOverflow(target, visible: width - 28)
                m.rowAtEnd = true
                m.rowAtStart = m.rowOverflow(target, visible: width - 28) <= 1
            }
        }
    }

    private var dragFrom: NSPoint?
    private var dragRowX: CGFloat = 0
    private var dragging = false
    private func mouseDrag(_ e: NSEvent) -> NSEvent? {
        let m = model
        switch e.type {
        case .leftMouseDown:
            // Arranging the scenery: a drag moves a prop, not the pages.
            let ok = m.mode == .expanded && m.tab == .home && !m.editingHome && !m.jiggle && m.detail == nil && !m.showSetup
                && !m.arrangingScenery
            dragFrom = ok ? NSEvent.mouseLocation : nil
            dragRowX = m.rowX; dragging = false
            return e
        case .leftMouseDragged:
            guard let from = dragFrom else { return e }
            let p = NSEvent.mouseLocation
            let dx = p.x - from.x, dy = p.y - from.y
            if !dragging {
                guard abs(dx) > 6, abs(dx) > abs(dy) else { return e }
                dragging = true
            }
            let width = m.size(.expanded).width
            let overflow = m.rowOverflow(m.pageIndex, visible: width - 28)
            let want = dragRowX - dx                       // content follows the pointer
            let x = min(max(want, 0), overflow)
            if abs(x - m.rowX) > 0.5 { m.rowScroll.scrollTo(x: x); m.rowX = x }
            var past = x - want                            // > 0: pulled past the start → previous page
            let atStart = m.pageIndex == 0 && past > 0, atEnd = m.pageIndex == m.pages.count - 1 && past < 0
            if atStart || atEnd { past *= 0.3 }
            swipeVelocity = e.deltaX
            lastSwipe = Date()
            m.pageDrag = past
            return nil
        case .leftMouseUp:
            let was = dragging
            dragFrom = nil; dragging = false
            guard was else { return e }
            m.dragScrolled = true
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { m.dragScrolled = false }
            if m.pageDrag != 0 { finishSwipe() }
            return e
        default: return e
        }
    }

    private var owning = false             // this gesture drives the page (not the row's scroll view)
    /// Scrolls the current row by `step` (> 0: towards its end), gliding for wheel notches. With `pages`,
    /// what the row can't take pulls the next / previous page, which flips past 22 % of the width.
    private func rowScroll(by step: CGFloat, glide: Bool, pages: Bool) {
        let m = model
        guard abs(step) > 0.01, Date().timeIntervalSince(lastFlip) > 0.45 else { return }
        let width = m.size(.expanded).width
        let overflow = m.rowOverflow(m.pageIndex, visible: width - 28)
        // A burst starts after a pause: aim from the live offset, and note which end the row already rests on.
        // Only a burst that starts at an end may turn the page, so one fast spin never scrolls the row
        // to its end *and* switches page.
        if Date().timeIntervalSince(lastWheelEvent) > 0.35 {
            wheelX = m.rowX
            burstAtStart = m.rowX <= 1; burstAtEnd = m.rowX >= overflow - 1
        }
        lastWheelEvent = Date()
        var x = wheelX
        let want = x + max(-160, min(160, step))          // a free spin scrolls fast, but never jumps across the row
        x = min(max(want, 0), overflow)
        // At an end, the wheel builds up pressure instead (kept across notches): the next page peeks in more
        // and more, and flips once the pressure is enough. A pause lets it spring back.
        if want == x && wheelPressure == 0 { edgeSince = nil }   // inside the row: not at an end
        if pages && (want != x || wheelPressure != 0) {
            // Resting at that end before this burst, or reached it at least 0.25 s ago in this one.
            if edgeSince == nil { edgeSince = Date() }
            let dwelt = Date().timeIntervalSince(edgeSince!) > 0.25
            let mayTurn = wheelPressure != 0 || dwelt || (step > 0 && burstAtEnd) || (step < 0 && burstAtStart)
            if wheelPressure != 0 && (step > 0) != (wheelPressure > 0) {
                wheelPressure = 0                          // turned back: let go of the page at once
            } else if mayTurn {
                // Each event counts 20–40 pt whatever the device's step size, so a few notches turn the page
                // with any wheel, and no single huge free-spin event decides alone.
                wheelPressure += (step > 0 ? 1 : -1) * min(40, max(20, abs(step)))
                // No page on that side (first / last): only a small rubber band, nothing to build up.
                let none = (wheelPressure < 0 && m.pageIndex == 0) || (wheelPressure > 0 && m.pageIndex == m.pages.count - 1)
                if none { wheelPressure = max(-40, min(40, wheelPressure)) }
            }
        }
        if abs(x - wheelX) > 0.5 {
            wheelX = x
            // Every wheel event glides toward the running target: mixing instant moves with a glide in flight
            // made the row teleport (smooth-scroll mice send tiny steps and huge free-spin ones together).
            if glide { withAnimation(.easeOut(duration: 0.2)) { m.rowScroll.scrollTo(x: x) } }
            else { m.rowScroll.scrollTo(x: x) }
        }
        var past = wheelPressure * 0.7
        let atStart = m.pageIndex == 0 && past < 0, atEnd = m.pageIndex == m.pages.count - 1 && past > 0
        if atStart || atEnd { past = max(-40, min(40, past)) }   // nothing there: small rubber band
        swipeVelocity = 0
        lastSwipe = Date()
        if -past != m.pageDrag {
            withAnimation(.interactiveSpring(response: 0.18, dampingFraction: 0.9)) { m.pageDrag = -past }
        }
        // Enough pressure: flip now. Otherwise the page only springs back when the wheel rests.
        wheelPulling = past != 0
        if abs(wheelPressure) > width * 0.2 && !(atStart || atEnd) {
            settleMin = 0.01; wheelPressure = 0; wheelPulling = false
            finishSwipe(); lastFlip = Date()
        }
    }

    /// Wheel (or a vertical swipe) over the page dots: enough of it turns one page, once per burst.
    private var dotsPush: CGFloat = 0
    private func dotsTurn(_ step: CGFloat) {
        let m = model
        if Date().timeIntervalSince(lastWheelEvent) > 0.35 { dotsPush = 0 }
        lastWheelEvent = Date()
        guard Date().timeIntervalSince(lastFlip) > 0.45 else { return }
        if dotsPush != 0 && (step > 0) != (dotsPush > 0) { dotsPush = 0 }
        dotsPush += (step > 0 ? 1 : -1) * min(40, max(10, abs(step)))
        guard abs(dotsPush) > 40 else { return }
        let next = dotsPush > 0
        dotsPush = 0
        guard m.pages.indices.contains(m.pageIndex + (next ? 1 : -1)) else { return }
        lastFlip = Date()
        settleMin = 0.01; swipeVelocity = 0
        m.pageDrag = next ? -1 : 1                       // as if dragged that way: finishSwipe turns the page
        finishSwipe()
    }

    private func pageSwipe(_ e: NSEvent) -> NSEvent? {
        let m = model
        guard m.mode == .expanded, m.tab == .home, !m.editingHome, !m.jiggle, m.detail == nil, !m.showSetup else { return e }
        // Mouse wheel (no gesture phases, unlike a trackpad): it scrolls the row sideways, and pushing on
        // past the row's end pulls the next page in, which snaps like a trackpad swipe once the wheel stops.
        // Shift + wheel still goes to the native scroll view.
        if e.phase == [] && e.momentumPhase == [] {
            if e.modifierFlags.contains(.shift) { return e }
            let raw = abs(e.scrollingDeltaY) >= abs(e.scrollingDeltaX) ? e.scrollingDeltaY : e.scrollingDeltaX
            let d = e.isDirectionInvertedFromDevice ? -raw : raw      // physical direction, whatever "natural scrolling" says
            guard abs(d) > 0.01 else { return nil }
            let step = -(e.hasPreciseScrollingDeltas ? d : d * 48)
            if m.overDots { dotsTurn(step) } else { rowScroll(by: step, glide: true, pages: false) }
            return nil
        }
        // Vertical gestures (smooth-scrolling mice like Logitech's, or two fingers up / down): same as the wheel,
        // following the content like a list would. Their inertia scrolls the row but never turns the page.
        if e.phase == .began || e.phase == .mayBegin { swipeAxis = nil; owning = false; swipeVelocity = 0 }
        if swipeAxis == nil, e.phase == .changed || e.phase == .began || e.momentumPhase != [] {
            let dx = abs(e.scrollingDeltaX), dy = abs(e.scrollingDeltaY)
            if dx + dy > 0.5 { swipeAxis = dx > dy * 1.2 }
        }
        if swipeAxis == false {
            if e.modifierFlags.contains(.shift) { return e }
            if m.overDots || owning { owning = true; if e.momentumPhase == [] { dotsTurn(-e.scrollingDeltaY) }; return nil }
            rowScroll(by: -e.scrollingDeltaY, glide: false, pages: false)
            return nil
        }
        if e.momentumPhase != [] { return owning ? nil : e }   // inertia: the row keeps it, never switches page
        guard swipeAxis == true else { return e }
        lastSwipe = Date()
        if e.phase == .changed || e.phase == .began {
            let d = e.scrollingDeltaX            // > 0: fingers move right → towards the previous page
            if !owning {
                // Over the widgets the row scrolls natively (and stops at its ends); over the page dots, the
                // swipe turns the page.
                guard m.overDots, m.pages.count > 1 else { return e }
                owning = true
            }
            swipeVelocity = d
            let atStart = m.pageIndex == 0 && m.pageDrag + d > 0
            let atEnd = m.pageIndex == m.pages.count - 1 && m.pageDrag + d < 0
            m.pageDrag += (atStart || atEnd) ? d * 0.3 : d
            return nil
        }
        if e.phase == .ended || e.phase == .cancelled {
            if owning { finishSwipe(); return nil }
        }
        return owning ? nil : e
    }

    /// Debug: for 90 s, demo agents join (two working, one waiting for you) and the buddies play every
    /// interaction in turn, named under them, open or closed; then the demo agents leave.
    func togetherDemo() {
        let now = Date()
        func demo(_ agent: String, _ st: AgentState) -> AgentSession {
            AgentSession(id: "demo-" + agent, agent: agent, project: "démo", state: st, message: "", since: now, updated: now)
        }
        model.sessions.removeAll { $0.id.hasPrefix("demo-") }
        model.sessions += [demo("copilot", .working), demo("codex", .working), demo("cursor", .attention)]
        LumiHost.togetherDemoStep = 0; LumiHost.togetherDemoNext = 0
        LumiHost.togetherDemoUntil = now.addingTimeInterval(90)
        // The island is left to the user (open it to see the passes): holding it open would block the hover.
        DispatchQueue.main.asyncAfter(deadline: .now() + 90) { [weak self] in
            LumiHost.togetherDemoUntil = .distantPast
            self?.model.sessions.removeAll { $0.id.hasPrefix("demo-") }
        }
    }

    /// Debug: open the island, then close it and save frames of the closing animation.
    func debugCloseCapture() {
        debugHold = true
        panel.ignoresMouseEvents = true
        setHover(true)
        for n in 0..<10 {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.07 * Double(n)) { [weak self] in
                guard let v = self?.panel.contentView, let rep = v.bitmapImageRepForCachingDisplay(in: v.bounds) else { return }
                v.cacheDisplay(in: v.bounds, to: rep)
                if let png = rep.representation(using: .png, properties: [:]) { writeDebugPNG(png, "notch-open-\(n).png") }
            }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { [weak self] in
            guard let self else { return }
            self.setHover(false)
            for n in 0..<10 {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.07 * Double(n)) {
                    guard let v = self.panel.contentView, let rep = v.bitmapImageRepForCachingDisplay(in: v.bounds) else { return }
                    v.cacheDisplay(in: v.bounds, to: rep)
                    if let png = rep.representation(using: .png, properties: [:]) { writeDebugPNG(png, "notch-close-\(n).png") }
                }
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) { self.debugHold = false; self.panel.ignoresMouseEvents = false }
        }
    }

    /// Debug: open the island on page 0, scroll its row / drag the page, and save what the real window draws.
    func debugCapture() {
        let m = model
        let keep = (m.pageIndex, m.hovering)
        m.pageIndex = 0
        debugHold = true
        panel.ignoresMouseEvents = true
        setHover(true)
        let steps: [(CGFloat, CGFloat, String)] = [(0, 0, "a"), (120, 0, "b"), (0, -60, "c"), (0, 60, "d")]
        for (n, st) in steps.enumerated() {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.9 * Double(n + 1)) { [weak self] in
                guard let self else { return }
                m.rowOffset = min(st.0, m.rowOverflow(0, visible: m.size(.expanded).width - 28)); m.pageDrag = st.1
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) {
                    guard let v = self.panel.contentView, let rep = v.bitmapImageRepForCachingDisplay(in: v.bounds) else { return }
                    v.cacheDisplay(in: v.bounds, to: rep)
                    if let png = rep.representation(using: .png, properties: [:]) {
                        writeDebugPNG(png, "notch-win-\(st.2).png")
                    }
                }
            }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.9 * Double(steps.count + 1)) { [weak self] in
            m.rowOffset = 0; m.pageDrag = 0; m.pageIndex = keep.0
            self?.debugHold = false
            self?.setHover(keep.1)
            notchLog("debug capture written")
        }
    }

    private func setHover(_ on: Bool) {
        collapseTimer?.invalidate(); collapseTimer = nil
        if !on { heldByMenu = false }
        if !on && model.hovering && model.notice != nil { model.dismissNotice() }   // read: done
        if model.hovering != on { model.hovering = on }
        // Give the keyboard back to the previous app after a search.
        if !on, panel.isKeyWindow {
            panel.resignKey()
            panel.orderOut(nil)
            panel.orderFrontRegardless()
        }
    }

    private var debugHold = false
    private var menuTracking = false
    private var heldByMenu = false
    private func tick() {
        if debugHold { return }
        if menuTracking && model.hovering { collapseTimer?.invalidate(); collapseTimer = nil; return }
        // "All screens": follow the mouse, but never while the island is open or something is dragged.
        if model.on(.allScreens) || screen.frame != notchedScreen().frame,
           !model.hovering, NSEvent.pressedMouseButtons == 0, !model.prompterPlaying {
            let t = targetScreen()
            if t.frame != screen.frame, !fullscreenTarget(t) { place(t) }
        }
        let screen = self.screen!
        // Full-screen app on this display: stay out of the way (a waiting permission still shows).
        if Date().timeIntervalSince(fullscreenChecked) > 0.5 {
            fullscreenChecked = Date()
            let hide = model.on(.hideFullscreen) && !model.hovering && fullscreenApp(on: screen)
            if hide != hiddenForFullscreen { hiddenForFullscreen = hide }
        }
        let hidden = hiddenForFullscreen && model.request == nil
        let alpha: CGFloat = hidden ? 0 : 1
        if panel.alphaValue != alpha { panel.alphaValue = alpha; cord.alphaValue = alpha }
        if hidden {
            if !panel.ignoresMouseEvents { panel.ignoresMouseEvents = true }
            if !cord.ignoresMouseEvents { cord.ignoresMouseEvents = true }
            return
        }
        var mouse = NSEvent.mouseLocation
        // A cursor pushed to the top of the screen sits on y == frame.maxY, which NSRect.contains
        // excludes (top edge is open): pull it just inside so the notch and island still hit.
        if mouse.y == screen.frame.maxY, NSMouseInRect(mouse, screen.frame, false) { mouse.y -= 0.5 }
        let notch = notchRect(screen)
        // Hover target: the notch, or the whole visible pill when something runs (compact, echo, level…).
        let pill: Set<IslandMode> = [.compact, .echo, .level, .recap, .arrival, .notice, .noticeFull]
        let trigger = !model.hovering && pill.contains(model.mode) ? islandRect(screen).union(notch) : notch
        if !model.hovering { openTrigger = trigger }

        if model.request == nil {
            if model.prompterPlaying {
                // Teleprompter owns the island: no hover opening.
            } else if !model.hovering {
                if trigger.contains(mouse) {
                    switch model.openMode {
                    case .instant: setHover(true)
                    case .delay:
                        if let t = hoverStart { if Date().timeIntervalSince(t) >= 0.35 { setHover(true) } }
                        else { hoverStart = Date() }
                    case .click: break   // opened by a click on the island
                    }
                } else {
                    hoverStart = nil
                }
            } else {
                hoverStart = nil
                let rect = islandRect(screen)
                if heldByMenu && !rect.contains(mouse) {
                    collapseTimer?.invalidate(); collapseTimer = nil   // just chose a menu item: wait for the pointer
                } else if panel.isKeyWindow {
                    collapseTimer?.invalidate(); collapseTimer = nil   // typing: close by click elsewhere / Esc only
                } else if mouse.y >= notch.minY && !openTrigger.contains(mouse) && !rect.contains(mouse) {
                    setHover(false)                          // left along the menu bar, past the island: heading for a menu item
                } else if rect.contains(mouse) {
                    heldByMenu = false                       // back on the island: normal hover again
                    collapseTimer?.invalidate(); collapseTimer = nil
                } else if mouse.y < rect.minY {
                    setHover(false)                          // went below the island
                } else if collapseTimer == nil {
                    collapseTimer = Timer.scheduledTimer(withTimeInterval: 0.3, repeats: false) { [weak self] _ in
                        self?.setHover(false)
                    }
                }
            }
        }

        // File drag heading for the notch → drop zone.
        let pressed = NSEvent.pressedMouseButtons & 1 != 0
        let dragPB = NSPasteboard(name: .drag)
        if !pressed {
            dragBaseline = dragPB.changeCount
            model.draggingFromShelf = false
            if model.dropTarget != nil { model.dropTarget = nil }
            if model.dragCard != nil || model.dragPage != nil {   // dropped outside the editor's zones
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in
                    if NSEvent.pressedMouseButtons & 1 == 0 { self?.model.dragCard = nil; self?.model.dragPage = nil }
                }
            }
            if model.dropReady && dropClear == nil {
                dropClear = Timer.scheduledTimer(withTimeInterval: 0.4, repeats: false) { [weak self] _ in
                    self?.model.dropReady = false; self?.dropClear = nil
                }
            }
        } else if dragPB.changeCount != dragBaseline, dragPB.types?.contains(.fileURL) == true {
            // A file was picked up anywhere: open the drop tray right away (not for files leaving the shelf).
            let show = model.on(.shelfDrop) && !model.draggingFromShelf
            if show { dropClear?.invalidate(); dropClear = nil }
            if show != model.dropReady { model.dropReady = show }
        }

        settleSwipe()
        // Only the island takes clicks; the transparent rest of the panel lets them through.
        let take = islandRect(screen).contains(mouse)
        if panel.ignoresMouseEvents == take { panel.ignoresMouseEvents = !take }

        // Screenshot cord: hover unfolds it; only its content takes clicks.
        let onCord = cordHitRect(screen).contains(mouse)
        if cord.ignoresMouseEvents == onCord { cord.ignoresMouseEvents = !onCord }
        if onCord != cordHover {
            cordHover = onCord
            if onCord && model.cordHidden { model.cordHidden = false }
            model.holdCord(onCord)   // hover unfolds; leaving folds after 0.5 s
        }
    }

    /// System share sheet under the island.
    func share(_ urls: [URL]) {
        guard !urls.isEmpty, let v = panel.contentView, let screen = panel.screen ?? NSScreen.main else { return }
        let r = islandRect(screen)
        let local = v.convert(panel.convertFromScreen(r), from: nil)
        NSApp.activate(ignoringOtherApps: true)
        NSSharingServicePicker(items: urls).show(relativeTo: NSRect(x: local.midX - 1, y: local.minY, width: 2, height: 2), of: v, preferredEdge: .minY)
    }

    func showPermission(_ req: PermissionRequest, respond: @escaping RespondFn) {
        setHover(false)
        model.begin(req, respond: respond)
        if !model.quiet && model.on(.sounds) { NSSound(named: "Glass")?.play() }
    }
}
