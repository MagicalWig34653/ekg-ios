import AVFoundation
import SwiftUI

/** May the app use the camera? The UI tests decide it by launch argument, the simulator has none. */
enum CameraAccess {
    private static let debug = DebugOptions()
    private static var status: AVAuthorizationStatus { AVCaptureDevice.authorizationStatus(for: .video) }

    static var denied: Bool { debug.cameraDenied || (debug.cameraFile == nil && (status == .denied || status == .restricted)) }
    static var unasked: Bool { debug.cameraFile == nil && status == .notDetermined }
    static func ask() async -> Bool { await AVCaptureDevice.requestAccess(for: .video) }
}

/** The live picture of the camera; tells the text of every QR code in it. */
struct CameraPreview: UIViewRepresentable {
    let found: (String) -> Void

    func makeUIView(context: Context) -> CameraBox { CameraBox(found) }
    func updateUIView(_ box: CameraBox, context: Context) {}
    static func dismantleUIView(_ box: CameraBox, coordinator: ()) { box.stop() }
}

final class CameraBox: UIView, AVCaptureMetadataOutputObjectsDelegate {
    private let found: (String) -> Void
    private let session = AVCaptureSession()
    /// Starting takes a moment and must not hold up the screen.
    private let queue = DispatchQueue(label: "ekg.camera")
    private var fake: Timer?

    override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }

    init(_ found: @escaping (String) -> Void) {
        self.found = found
        super.init(frame: .zero)
        let layer = layer as! AVCaptureVideoPreviewLayer
        layer.session = session
        layer.videoGravity = .resizeAspectFill
        if let file = DebugOptions().cameraFile {
            fake = Timer.scheduledTimer(withTimeInterval: 0.3, repeats: true) { _ in
                if let text = try? String(contentsOfFile: file, encoding: .utf8), !text.isEmpty { found(text) }
            }
        } else {
            queue.async { [self] in start() }
        }
    }

    required init?(coder: NSCoder) { fatalError() }

    private func start() {
        guard let camera = AVCaptureDevice.default(for: .video), let input = try? AVCaptureDeviceInput(device: camera), session.canAddInput(input) else { return }
        let output = AVCaptureMetadataOutput()
        session.beginConfiguration()
        session.addInput(input)
        session.addOutput(output)
        output.setMetadataObjectsDelegate(self, queue: .main)
        output.metadataObjectTypes = [.qr]
        session.commitConfiguration()
        // The QR code is only 3 cm wide, and the large cameras are not sharp that close: larger from farther away.
        if camera.minimumFocusDistance > 100, (try? camera.lockForConfiguration()) != nil {
            camera.videoZoomFactor = min(2, camera.maxAvailableVideoZoomFactor)
            camera.unlockForConfiguration()
        }
        session.startRunning()
    }

    func stop() {
        fake?.invalidate()
        queue.async { [session] in session.stopRunning() }
    }

    func metadataOutput(_ output: AVCaptureMetadataOutput, didOutput objects: [AVMetadataObject], from connection: AVCaptureConnection) {
        if let text = (objects.first as? AVMetadataMachineReadableCodeObject)?.stringValue { found(text) }
    }
}
