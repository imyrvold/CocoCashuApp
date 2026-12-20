import SwiftUI
import AVFoundation

#if os(iOS)
/// The QR scanner screen: the camera, a Cancel button, and an explanation
/// instead of a black screen when the camera cannot be used.
struct QRScannerView: View {
    @Binding var isPresenting: Bool
    var foundCode: (String) -> Void
    /// Continuous mode, for ANIMATED (multi-part BC-UR) QR codes: called for
    /// every distinct frame; return true to finish (vibrate + dismiss), false to
    /// keep scanning. When nil (default), the scanner is single-shot: the first
    /// code is delivered to `foundCode` and the scanner closes.
    var processFrame: ((String) -> Bool)? = nil

    private enum Access { case checking, granted, denied, noCamera }
    @State private var access = Access.checking

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            switch access {
            case .checking:
                ProgressView().tint(.white)
            case .granted:
                CameraScanner(isPresenting: $isPresenting, foundCode: foundCode, processFrame: processFrame)
                    .ignoresSafeArea()
            case .denied:
                explanation(
                    "Camera access is off",
                    "Scanning needs the camera. Allow it for this app in Settings, or paste the code instead.",
                    showSettings: true)
            case .noCamera:
                explanation("No camera available", "Paste the code instead.", showSettings: false)
            }
        }
        .overlay(alignment: .topLeading) {
            Button("Cancel") { isPresenting = false }
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .background(.black.opacity(0.55), in: Capsule())
                .foregroundStyle(.white)
                .padding()
        }
        .task { access = await Self.resolveAccess() }
    }

    private func explanation(_ title: String, _ detail: String, showSettings: Bool) -> some View {
        VStack(spacing: 12) {
            Image(systemName: "camera.fill")
                .font(.largeTitle)
                .accessibilityHidden(true)
            Text(title).font(.headline)
            Text(detail)
                .font(.callout)
                .multilineTextAlignment(.center)
            if showSettings, let settings = URL(string: UIApplication.openSettingsURLString) {
                Button("Open Settings") { UIApplication.shared.open(settings) }
                    .buttonStyle(.borderedProminent)
                    .padding(.top, 4)
            }
        }
        .foregroundStyle(.white)
        .padding(32)
    }

    private static func resolveAccess() async -> Access {
        guard AVCaptureDevice.default(for: .video) != nil else { return .noCamera }
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized: return .granted
        case .notDetermined: return await AVCaptureDevice.requestAccess(for: .video) ? .granted : .denied
        default: return .denied
        }
    }
}

/// The camera itself. Only created once camera access has been granted.
private struct CameraScanner: UIViewControllerRepresentable {
    @Binding var isPresenting: Bool
    var foundCode: (String) -> Void
    var processFrame: ((String) -> Bool)?

    func makeCoordinator() -> Coordinator {
        Coordinator(parent: self)
    }

    func makeUIViewController(context: Context) -> ScannerViewController {
        let controller = ScannerViewController()
        controller.delegate = context.coordinator
        return controller
    }

    func updateUIViewController(_ uiViewController: ScannerViewController, context: Context) {}
    
    // MARK: - Coordinator (The Bridge)
    class Coordinator: NSObject, AVCaptureMetadataOutputObjectsDelegate {
        let parent: CameraScanner
        // The delegate fires once per camera frame; without this the same code
        // would be delivered many times, invoking the caller's handler (e.g.
        // claimToken) repeatedly — a duplicate claim that races the first.
        private var didFind = false

        init(parent: CameraScanner) {
            self.parent = parent
        }

        // Last frame delivered in continuous mode, to skip identical repeats
        // (the camera reports the same on-screen frame many times per second).
        private var lastFrame: String?

        func metadataOutput(_ output: AVCaptureMetadataOutput, didOutput metadataObjects: [AVMetadataObject], from connection: AVCaptureConnection) {
            guard !didFind else { return }
            if let metadataObject = metadataObjects.first {
                guard let readableObject = metadataObject as? AVMetadataMachineReadableCodeObject else { return }
                guard let stringValue = readableObject.stringValue else { return }

                if let processFrame = parent.processFrame {
                    // Continuous (animated QR) mode.
                    guard stringValue != lastFrame else { return }
                    lastFrame = stringValue
                    if processFrame(stringValue) {
                        didFind = true
                        AudioServicesPlaySystemSound(SystemSoundID(kSystemSoundID_Vibrate))
                        parent.isPresenting = false
                    }
                    return
                }

                didFind = true

                // Found a code! Audio feedback
                AudioServicesPlaySystemSound(SystemSoundID(kSystemSoundID_Vibrate))

                // Stop scanning and pass back
                parent.foundCode(stringValue)
                parent.isPresenting = false
            }
        }
    }
}

// MARK: - UIViewController (The Camera Engine)
class ScannerViewController: UIViewController {
    var captureSession: AVCaptureSession!
    var previewLayer: AVCaptureVideoPreviewLayer!
    weak var delegate: AVCaptureMetadataOutputObjectsDelegate?

    override func viewDidLoad() {
        super.viewDidLoad()

        captureSession = AVCaptureSession()

        guard let videoCaptureDevice = AVCaptureDevice.default(for: .video) else { return }
        let videoInput: AVCaptureDeviceInput

        do {
            videoInput = try AVCaptureDeviceInput(device: videoCaptureDevice)
        } catch { return }

        if (captureSession.canAddInput(videoInput)) {
            captureSession.addInput(videoInput)
        } else { return }

        let metadataOutput = AVCaptureMetadataOutput()

        if (captureSession.canAddOutput(metadataOutput)) {
            captureSession.addOutput(metadataOutput)

            metadataOutput.setMetadataObjectsDelegate(delegate, queue: DispatchQueue.main)
            metadataOutput.metadataObjectTypes = [.qr]
        } else { return }

        previewLayer = AVCaptureVideoPreviewLayer(session: captureSession)
        previewLayer.frame = view.layer.bounds
        previewLayer.videoGravity = .resizeAspectFill
        view.layer.addSublayer(previewLayer)

        // Start running on background thread to avoid UI lag
        DispatchQueue.global(qos: .background).async {
            self.captureSession.startRunning()
        }
    }

    override func viewWillLayoutSubviews() {
        super.viewWillLayoutSubviews()
        if let connection = previewLayer?.connection {
            // Keep the preview upright as the interface rotates (back camera).
            let angle: CGFloat
            switch view.window?.windowScene?.effectiveGeometry.interfaceOrientation ?? .portrait {
            case .landscapeLeft: angle = 180
            case .landscapeRight: angle = 0
            case .portraitUpsideDown: angle = 270
            default: angle = 90
            }
            if connection.isVideoRotationAngleSupported(angle) {
                connection.videoRotationAngle = angle
            }
        }
        previewLayer?.frame = view.layer.bounds
    }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        if (captureSession?.isRunning == true) {
            captureSession.stopRunning()
        }
    }
}
#endif
