import AppKit
import SwiftUI
import AVFoundation

/// Front camera as a mirror. Off until asked (camera light only when you look), stops when the island closes.
final class MirrorCamera: ObservableObject {
    static let shared = MirrorCamera()
    @Published private(set) var running = false
    @Published private(set) var denied = false
    let session = AVCaptureSession()
    private let queue = DispatchQueue(label: "buddy.mirror")
    private var configured = false
    private var users = 0

    func start() {
        users += 1
        guard users == 1 else { return }
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized: run()
        case .notDetermined:
            AVCaptureDevice.requestAccess(for: .video) { ok in
                DispatchQueue.main.async { if ok { self.run() } else { self.denied = true; self.users = 0 } }
            }
        default: denied = true; users = 0
        }
    }
    func stop() {
        users = max(0, users - 1)
        guard users == 0 else { return }
        queue.async { if self.session.isRunning { self.session.stopRunning() } }
        running = false
    }
    private func run() {
        queue.async {
            if !self.configured {
                self.session.beginConfiguration()
                self.session.sessionPreset = .high
                let dev = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .front)
                    ?? AVCaptureDevice.default(for: .video)
                if let dev, let input = try? AVCaptureDeviceInput(device: dev), self.session.canAddInput(input) {
                    self.session.addInput(input)
                }
                self.session.commitConfiguration()
                self.configured = true
            }
            guard self.users > 0, !self.session.inputs.isEmpty else { return }
            self.session.startRunning()
            DispatchQueue.main.async { self.running = self.session.isRunning }
        }
    }
}

/// Live, mirrored camera image filling its frame.
struct MirrorPreview: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView {
        let v = NSView(); v.wantsLayer = true
        let l = AVCaptureVideoPreviewLayer(session: MirrorCamera.shared.session)
        l.videoGravity = .resizeAspectFill
        if let c = l.connection, c.isVideoMirroringSupported { c.automaticallyAdjustsVideoMirroring = false; c.isVideoMirrored = true }
        l.autoresizingMask = [.layerWidthSizable, .layerHeightSizable]
        v.layer = l
        return v
    }
    func updateNSView(_ v: NSView, context: Context) {
        if let c = (v.layer as? AVCaptureVideoPreviewLayer)?.connection, c.isVideoMirroringSupported, !c.isVideoMirrored {
            c.automaticallyAdjustsVideoMirroring = false; c.isVideoMirrored = true
        }
    }
}

/// Starts the camera while this view is on screen.
private struct MirrorLive: View {
    @ObservedObject var cam = MirrorCamera.shared
    var body: some View {
        MirrorPreview()
            .onAppear { cam.start() }
            .onDisappear { cam.stop() }
    }
}

struct MirrorWidget: View {
    @ObservedObject var m: IslandModel
    var style: WidgetStyle = .standard
    @ObservedObject var cam = MirrorCamera.shared
    var body: some View {
        WidgetBox(width: HomeWidget(.mirror, style).width, padding: 10) {
            ZStack {
                LinearGradient(colors: [Color(white: 0.22), Color(white: 0.1)], startPoint: .top, endPoint: .bottom)
                if m.mirrorOn { MirrorLive() }
            }
        } content: {
            if m.mirrorOn {
                HStack {
                    Spacer()
                    Button { m.mirrorOn = false } label: {
                        Image(systemName: "xmark").font(.system(size: 9, weight: .bold)).foregroundColor(.white)
                            .frame(width: 20, height: 20).background(Circle().fill(Color.black.opacity(0.45)))
                    }
                    .buttonStyle(.plain).help("Éteindre le miroir")
                }
            } else {
                Button { m.mirrorOn = true } label: {
                    VStack(spacing: 6) {
                        Image(systemName: cam.denied ? "video.slash.fill" : "person.crop.square.fill")
                            .font(.system(size: style == .small ? 22 : 26)).foregroundColor(.white.opacity(0.85))
                        Text(cam.denied ? "Caméra refusée" : "Miroir").font(.system(size: 11, weight: .semibold)).foregroundColor(.white)
                        if style != .small && !cam.denied {
                            Text("Clic pour te voir").font(.system(size: 9)).foregroundColor(.white.opacity(0.6))
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
    }
}

/// Large mirror with an optional ring light (bright frame that lights the face in the dark).
struct MirrorDetail: View {
    @ObservedObject var m: IslandModel
    var body: some View {
        HStack(spacing: 12) {
            MirrorLive()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .strokeBorder(Color.white.opacity(m.mirrorRing ? 0.95 : 0.12), lineWidth: m.mirrorRing ? 10 : 1))
                .shadow(color: .white.opacity(m.mirrorRing ? 0.7 : 0), radius: 18)
            VStack(spacing: 8) {
                Button { m.mirrorRing.toggle() } label: {
                    Label("Lumière", systemImage: m.mirrorRing ? "lightbulb.fill" : "lightbulb")
                        .font(.system(size: 11, weight: .semibold)).foregroundColor(m.mirrorRing ? .black : .white)
                        .frame(width: 96, height: 28)
                        .background(Capsule().fill(m.mirrorRing ? Color.white : Color.white.opacity(0.1)))
                }
                .buttonStyle(.plain).help("Cadre lumineux pour éclairer ton visage")
                Text("La caméra s'éteint quand l'encoche se ferme.").font(.system(size: 9)).foregroundColor(tertiary)
                    .multilineTextAlignment(.center).frame(width: 96)
            }
        }
        .frame(height: 230)
        .padding(.horizontal, 4)
    }
}

// MARK: - Registration

extension HomeCard { static let mirror = HomeCard(rawValue: "mirror") }

extension WidgetSpec {
    static let mirror = WidgetSpec(.mirror, "Miroir", looks: [(.standard, 150), (.small, 112), (.wide, 300)],
        view: { AnyView(MirrorWidget(m: $0, style: $1)) }, detail: { AnyView(MirrorDetail(m: $0)) })
}
