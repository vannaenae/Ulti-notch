import AppKit
@preconcurrency import AVFoundation
import SwiftUI

/// Live, mirrored camera preview. The camera runs only while the view is on screen.
public struct CameraMirror: NSViewRepresentable {
    public init() {}

    public static var hasAccess: Bool { AVCaptureDevice.authorizationStatus(for: .video) == .authorized }

    @MainActor
    public static func requestAccess() async -> Bool {
        if AVCaptureDevice.authorizationStatus(for: .video) == .denied {
            if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Camera") { NSWorkspace.shared.open(url) }
            return false
        }
        NSApp.activate()
        return await AVCaptureDevice.requestAccess(for: .video)
    }

    public func makeNSView(context: Context) -> NSView {
        let view = NSView()
        view.wantsLayer = true
        let session = context.coordinator.session
        let preview = AVCaptureVideoPreviewLayer(session: session)
        preview.videoGravity = .resizeAspectFill
        view.layer = preview
        context.coordinator.start(preview)
        return view
    }

    public func updateNSView(_ view: NSView, context: Context) {}

    public static func dismantleNSView(_ view: NSView, coordinator: Coordinator) { coordinator.stop() }

    public func makeCoordinator() -> Coordinator { Coordinator() }

    /// Session calls block, so they run on one private queue.
    public final class Coordinator: @unchecked Sendable {
        let session = AVCaptureSession()
        private let queue = DispatchQueue(label: "ultinotch.camera")

        @MainActor
        func start(_ preview: AVCaptureVideoPreviewLayer) {
            queue.async { [session] in
                if session.inputs.isEmpty, let device = AVCaptureDevice.default(for: .video),
                   let input = try? AVCaptureDeviceInput(device: device), session.canAddInput(input) {
                    session.addInput(input)
                }
                session.startRunning()
                DispatchQueue.main.async {
                    // The connection exists only once the session has an input.
                    guard let connection = preview.connection, connection.isVideoMirroringSupported else { return }
                    connection.automaticallyAdjustsVideoMirroring = false
                    connection.isVideoMirrored = true
                }
            }
        }

        func stop() { queue.async { [session] in session.stopRunning() } }
    }
}
