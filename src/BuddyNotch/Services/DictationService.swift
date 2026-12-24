import AppKit
import AVFoundation
import Speech
import SwiftUI

/// Live dictation shown in the notch. Kept out of `IslandModel` so audio-rate updates redraw only the pill.
final class DictationState: ObservableObject {
    @Published var text = ""
    @Published var levels: [CGFloat] = Array(repeating: 0, count: 28)   // waveform, newest last
    @Published var finishing = false
    @Published var language = ""                                        // short code shown in the pill
    func reset() { text = ""; levels = Array(repeating: 0, count: 28); finishing = false }
}

/// Hold right ⌥, speak, release: on-device speech recognition, then the text is pasted at the cursor.
final class DictationService: NotchService {
    private let model: IslandModel
    private var tap: CFMachPort?
    private var holdTimer: Timer?
    private var optionDown = false
    private var running = false
    private var gotFinal = false
    private var text = ""
    private let engine = AVAudioEngine()
    private var recognizer: SFSpeechRecognizer?
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var task: SFSpeechRecognitionTask?
    private var finishWork: DispatchWorkItem?
    private var lastLevel: CFAbsoluteTime = 0       // audio thread: throttles waveform updates to ~15 Hz

    private static let rightOption: Int64 = 61, escape: Int64 = 53
    private static let rightOptionFlag: UInt64 = 0x40              // NX_DEVICERALTKEYMASK
    private static let transient = NSPasteboard.PasteboardType("org.nspasteboard.TransientType")

    init(model: IslandModel) { self.model = model }

    func start() {
        Repeating.every(3) { [weak self] in self?.installTap() }
        installTap()
    }

    /// Languages offered in the settings ("" = the Mac's language), kept to those the Mac can recognize.
    static var languages: [(id: String, title: String)] {
        let supported = Set(SFSpeechRecognizer.supportedLocales().map { $0.identifier.replacingOccurrences(of: "_", with: "-") })
        let all: [(String, String)] = [("fr-FR", "Français"), ("en-US", "English (US)"), ("en-GB", "English (UK)"),
                                       ("es-ES", "Español"), ("de-DE", "Deutsch"), ("it-IT", "Italiano"), ("pt-BR", "Português (BR)")]
        let sys = Locale.current.localizedString(forIdentifier: Locale.current.identifier) ?? Locale.current.identifier
        return [("", "Langue du Mac (\(sys))")] + all.filter { supported.contains($0.0) }.map { (id: $0.0, title: $0.1) }
    }

    /// Recognizer for the chosen language, rebuilt when the setting changes.
    private func currentRecognizer() -> SFSpeechRecognizer? {
        let id = model.dictationLocale
        let locale = id.isEmpty ? Locale.current : Locale(identifier: id)
        if recognizer?.locale.identifier != locale.identifier {
            recognizer = SFSpeechRecognizer(locale: locale) ?? SFSpeechRecognizer(locale: Locale(identifier: "fr-FR"))
        }
        return recognizer
    }

    // MARK: Access

    static var micGranted: Bool { AVCaptureDevice.authorizationStatus(for: .audio) == .authorized }
    static var speechGranted: Bool { SFSpeechRecognizer.authorizationStatus() == .authorized }
    static var canAsk: Bool {
        AVCaptureDevice.authorizationStatus(for: .audio) == .notDetermined || SFSpeechRecognizer.authorizationStatus() == .notDetermined
    }
    static func askAccess(_ done: @escaping () -> Void = {}) {
        AVCaptureDevice.requestAccess(for: .audio) { _ in
            SFSpeechRecognizer.requestAuthorization { _ in DispatchQueue.main.async(execute: done) }
        }
    }

    // MARK: Key

    private func installTap() {
        guard tap == nil, model.on(.dictation), CGPreflightListenEventAccess() else { return }
        let mask = (1 << CGEventType.flagsChanged.rawValue) | (1 << CGEventType.keyDown.rawValue)
        let info = Unmanaged.passUnretained(self).toOpaque()
        guard let t = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .tailAppendEventTap, options: .listenOnly,
                                        eventsOfInterest: CGEventMask(mask), callback: { _, type, event, info in
            Unmanaged<DictationService>.fromOpaque(info!).takeUnretainedValue().handle(type, event)
            return Unmanaged.passUnretained(event)
        }, userInfo: info) else { notchLog("dictation: tap failed"); return }
        CFRunLoopAddSource(CFRunLoopGetMain(), CFMachPortCreateRunLoopSource(nil, t, 0), .commonModes)
        CGEvent.tapEnable(tap: t, enable: true)
        tap = t
        notchLog("dictation: ready (hold right option)")
    }

    private func handle(_ type: CGEventType, _ e: CGEvent) {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if let t = tap { CGEvent.tapEnable(tap: t, enable: true) }
            return
        }
        let code = e.getIntegerValueField(.keyboardEventKeycode)
        if type == .keyDown {
            if running { if code == Self.escape { cancel() } }
            else if optionDown { holdTimer?.invalidate(); holdTimer = nil }   // ⌥ + key: a shortcut or a character
            return
        }
        guard code == Self.rightOption else {
            if optionDown && !running { holdTimer?.invalidate(); holdTimer = nil }   // another modifier joined
            return
        }
        let down = e.flags.rawValue & Self.rightOptionFlag != 0
        if down && !optionDown {
            optionDown = true
            guard model.on(.dictation) else { return }
            let t = Timer(timeInterval: 0.35, repeats: false) { [weak self] _ in self?.begin() }
            RunLoop.main.add(t, forMode: .common); holdTimer = t
        } else if !down && optionDown {
            optionDown = false
            holdTimer?.invalidate(); holdTimer = nil
            if running { finish() }
        }
    }

    // MARK: Recognition

    private func begin() {
        holdTimer = nil
        guard !running, model.request == nil else { return }
        guard Self.micGranted, Self.speechGranted else {
            if Self.canAsk { Self.askAccess() }
            model.showLevel(LevelHUD(kind: .command, value: 1, muted: false, label: "Dictée : autorise le micro",
                                     icon: "mic.slash.fill", color: .orange), duration: 2)
            return
        }
        guard let rec = currentRecognizer(), rec.isAvailable else { notchLog("dictation: recognizer unavailable"); return }
        let req = SFSpeechAudioBufferRecognitionRequest()
        req.shouldReportPartialResults = true
        req.addsPunctuation = true
        if rec.supportsOnDeviceRecognition { req.requiresOnDeviceRecognition = true }
        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0 else { notchLog("dictation: no input device"); return }
        let state = model.dictationState
        input.removeTap(onBus: 0)
        input.installTap(onBus: 0, bufferSize: 1024, format: format) { [weak self] buf, _ in
            req.append(buf)
            guard let self else { return }
            let now = CFAbsoluteTimeGetCurrent()
            guard now - self.lastLevel > 0.066 else { return }
            self.lastLevel = now
            let level = Self.level(buf)
            DispatchQueue.main.async { state.levels.removeFirst(); state.levels.append(level) }
        }
        engine.prepare()
        do { try engine.start() } catch {
            input.removeTap(onBus: 0); notchLog("dictation: audio \(error.localizedDescription)"); return
        }
        request = req; text = ""; gotFinal = false; running = true
        state.reset()
        state.language = (rec.locale.language.languageCode?.identifier ?? "").uppercased()
        model.dictating = true
        task = rec.recognitionTask(with: req) { [weak self] result, error in
            DispatchQueue.main.async {
                guard let self, self.running else { return }
                if let r = result {
                    self.text = r.bestTranscription.formattedString
                    state.text = self.text
                    if r.isFinal { self.gotFinal = true; if state.finishing { self.insertAndClose() } }
                } else if error != nil, state.finishing { self.insertAndClose() }
            }
        }
        notchLog("dictation: listening \(rec.locale.identifier) (on-device \(rec.supportsOnDeviceRecognition))")
    }

    private func stopAudio() {
        if engine.isRunning { engine.stop() }
        engine.inputNode.removeTap(onBus: 0)
    }

    private func finish() {
        guard running else { return }
        stopAudio()
        request?.endAudio()
        model.dictationState.finishing = true
        if gotFinal { insertAndClose(); return }
        let w = DispatchWorkItem { [weak self] in self?.insertAndClose() }   // the final result may never come
        finishWork = w
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5, execute: w)
    }

    private func insertAndClose() {
        guard running else { return }
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        close()
        if !t.isEmpty { paste(t) }
        notchLog("dictation: done (\(t.count) chars)")
    }

    private func cancel() {
        guard running else { return }
        stopAudio()
        close()
        notchLog("dictation: cancelled")
    }

    private func close() {
        finishWork?.cancel(); finishWork = nil
        task?.cancel(); task = nil; request = nil
        running = false
        model.dictating = false
    }

    // MARK: Insert

    /// Paste at the cursor and give the pasteboard back; both writes are marked transient (no clipboard history).
    private func paste(_ t: String) {
        if !CGPreflightPostEventAccess() { _ = CGRequestPostEventAccess() }
        let pb = NSPasteboard.general
        let saved: [NSPasteboardItem] = (pb.pasteboardItems ?? []).map { item in
            let copy = NSPasteboardItem()
            for type in item.types { if let d = item.data(forType: type) { copy.setData(d, forType: type) } }
            return copy
        }
        pb.clearContents()
        pb.declareTypes([.string, Self.transient], owner: nil)
        pb.setString(t, forType: .string); pb.setData(Data(), forType: Self.transient)
        model.dictationPasting = true
        let src = CGEventSource(stateID: .combinedSessionState)
        for down in [true, false] {
            let ev = CGEvent(keyboardEventSource: src, virtualKey: 9, keyDown: down)   // V
            ev?.flags = .maskCommand
            ev?.post(tap: .cghidEventTap)
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [weak self] in
            pb.clearContents()
            if !saved.isEmpty {
                saved.first?.setData(Data(), forType: Self.transient)
                pb.writeObjects(saved)
            }
            self?.model.dictationPasting = false
        }
    }

    /// Input loudness 0…1 for the waveform.
    private static func level(_ b: AVAudioPCMBuffer) -> CGFloat {
        guard let ch = b.floatChannelData?[0], b.frameLength > 0 else { return 0 }
        let n = Int(b.frameLength)
        var sum: Float = 0
        for i in 0..<n { sum += ch[i] * ch[i] }
        return CGFloat(min(1, sqrt(sum / Float(n)) * 14))
    }
}
