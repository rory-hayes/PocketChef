import SwiftUI
import AVFoundation
import AudioToolbox

struct BarcodeScannerSheet: View {
    @Environment(\.dismiss) private var dismiss

    let onScanned: (String) -> Void
    @State private var scannerErrorMessage: String?

    var body: some View {
        NavigationStack {
            ZStack(alignment: .bottom) {
                BarcodeScannerRepresentable(
                    onScanned: { code in
                        onScanned(code)
                        dismiss()
                    },
                    onFailure: { message in
                        scannerErrorMessage = message
                    }
                )
                .ignoresSafeArea()

                VStack(spacing: 8) {
                    Text("Align barcode in frame")
                        .font(.headline.weight(.semibold))
                        .foregroundStyle(.white)
                    Text("PocketChef will add the product as an ingredient.")
                        .font(.caption)
                        .foregroundStyle(.white.opacity(0.9))
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
                .background(.black.opacity(0.65))
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                .padding(.bottom, 34)
            }
            .navigationTitle("Scan Barcode")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        dismiss()
                    }
                }
            }
            .alert("Scanner Unavailable", isPresented: Binding(
                get: { scannerErrorMessage != nil },
                set: { newValue in
                    if !newValue {
                        scannerErrorMessage = nil
                    }
                }
            )) {
                Button("OK") {
                    dismiss()
                }
            } message: {
                Text(scannerErrorMessage ?? "Unable to open the camera scanner.")
            }
        }
    }
}

private struct BarcodeScannerRepresentable: UIViewControllerRepresentable {
    let onScanned: (String) -> Void
    let onFailure: (String) -> Void

    func makeUIViewController(context: Context) -> BarcodeScannerViewController {
        BarcodeScannerViewController(onScanned: onScanned, onFailure: onFailure)
    }

    func updateUIViewController(_ uiViewController: BarcodeScannerViewController, context: Context) {
        _ = uiViewController
        _ = context
    }
}

private final class BarcodeScannerViewController: UIViewController, AVCaptureMetadataOutputObjectsDelegate {
    private let onScanned: (String) -> Void
    private let onFailure: (String) -> Void
    private let captureSession = AVCaptureSession()
    private var previewLayer: AVCaptureVideoPreviewLayer?
    private var didEmitBarcode = false

    init(onScanned: @escaping (String) -> Void, onFailure: @escaping (String) -> Void) {
        self.onScanned = onScanned
        self.onFailure = onFailure
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black
        configureSession()
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        previewLayer?.frame = view.bounds
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        didEmitBarcode = false
        startSessionIfNeeded()
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        if captureSession.isRunning {
            captureSession.stopRunning()
        }
    }

    private func configureSession() {
        guard let videoDevice = AVCaptureDevice.default(for: .video) else {
            onFailure("Camera is unavailable on this device.")
            return
        }

        do {
            let input = try AVCaptureDeviceInput(device: videoDevice)
            guard captureSession.canAddInput(input) else {
                onFailure("Unable to configure camera input.")
                return
            }
            captureSession.addInput(input)
        } catch {
            onFailure("Unable to access camera input.")
            return
        }

        let metadataOutput = AVCaptureMetadataOutput()
        guard captureSession.canAddOutput(metadataOutput) else {
            onFailure("Unable to configure barcode detection.")
            return
        }

        captureSession.addOutput(metadataOutput)
        metadataOutput.setMetadataObjectsDelegate(self, queue: .main)
        metadataOutput.metadataObjectTypes = [
            .ean8,
            .ean13,
            .upce,
            .code39,
            .code93,
            .code128,
            .itf14,
            .pdf417,
            .aztec,
            .dataMatrix,
            .qr,
        ]

        let preview = AVCaptureVideoPreviewLayer(session: captureSession)
        preview.videoGravity = .resizeAspectFill
        view.layer.addSublayer(preview)
        previewLayer = preview
    }

    private func startSessionIfNeeded() {
        guard !captureSession.isRunning else { return }
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            self?.captureSession.startRunning()
        }
    }

    func metadataOutput(
        _ output: AVCaptureMetadataOutput,
        didOutput metadataObjects: [AVMetadataObject],
        from connection: AVCaptureConnection
    ) {
        _ = output
        _ = connection
        guard !didEmitBarcode else { return }
        guard let metadataObject = metadataObjects.first as? AVMetadataMachineReadableCodeObject,
              let value = metadataObject.stringValue,
              !value.isEmpty else {
            return
        }

        didEmitBarcode = true
        AudioServicesPlaySystemSound(SystemSoundID(kSystemSoundID_Vibrate))
        onScanned(value)
    }
}
