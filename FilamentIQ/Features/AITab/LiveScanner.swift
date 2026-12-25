import AVFoundation
import SwiftUI
import VisionKit

/// The camera with a live search for barcodes. A button takes a picture of the label instead.
struct LiveScanner: View {
    let onCode: (String) -> Void
    let onPicture: (UIImage) -> Void
    let onCancel: () -> Void
    @State private var camera = CameraHandle()
    @State private var isTaking = false
    @State private var failure: String?

    /// Older iPhones and the simulator have no live scanner.
    @MainActor static var isAvailable: Bool { DataScannerViewController.isSupported && DataScannerViewController.isAvailable }

    var body: some View {
        ZStack(alignment: .bottom) {
            ScannerCamera(handle: camera, onCode: onCode, onFailure: { failure = $0 }).ignoresSafeArea()
            VStack(spacing: Spacing.m) {
                Text("Point at a barcode or a Filament IQ label. It is read by itself.\nNo barcode? Take a picture of the printed label.")
                    .font(.subheadline).foregroundStyle(.white).multilineTextAlignment(.center)
                HStack(spacing: Spacing.m) {
                    Button("Cancel", action: onCancel).buttonStyle(SecondaryButtonStyle())
                    Button(isTaking ? "Reading" : "Read the label", action: takePicture).buttonStyle(PrimaryButtonStyle()).disabled(isTaking)
                }
            }
            .padding(Spacing.l)
            .background(.black.opacity(0.7), in: .rect(cornerRadius: Radius.card))
            .padding(Spacing.l)
        }
        .failureAlert("The camera stopped", message: $failure)
    }

    private func takePicture() {
        isTaking = true
        Task {
            defer { isTaking = false }
            do {
                if let picture = try await camera.scanner?.capturePhoto() { onPicture(picture) }
            } catch {
                failure = "The picture could not be taken. Try again."
            }
        }
    }
}

@MainActor
private final class CameraHandle {
    weak var scanner: DataScannerViewController?
}

private struct ScannerCamera: UIViewControllerRepresentable {
    let handle: CameraHandle
    let onCode: (String) -> Void
    let onFailure: (String) -> Void

    func makeUIViewController(context: Context) -> DataScannerViewController {
        let scanner = DataScannerViewController(
            recognizedDataTypes: [.barcode()], qualityLevel: .balanced, recognizesMultipleItems: false, isHighlightingEnabled: true
        )
        scanner.delegate = context.coordinator
        handle.scanner = scanner
        return scanner
    }

    func updateUIViewController(_ scanner: DataScannerViewController, context: Context) {
        guard !scanner.isScanning, !context.coordinator.isDone else { return }
        do { try scanner.startScanning() } catch { onFailure("The camera could not start. Close other apps that use it, and try again.") }
    }

    static func dismantleUIViewController(_ scanner: DataScannerViewController, coordinator: Coordinator) { scanner.stopScanning() }

    func makeCoordinator() -> Coordinator { Coordinator(onCode: onCode) }

    @MainActor
    final class Coordinator: NSObject, DataScannerViewControllerDelegate {
        let onCode: (String) -> Void
        /// The same code is seen many times a second, but it counts once.
        var isDone = false

        init(onCode: @escaping (String) -> Void) { self.onCode = onCode }

        func dataScanner(_ scanner: DataScannerViewController, didAdd items: [RecognizedItem], allItems: [RecognizedItem]) {
            guard !isDone else { return }
            for case .barcode(let code) in items {
                guard let text = code.payloadStringValue else { continue }
                isDone = true
                scanner.stopScanning()
                onCode(text)
                return
            }
        }
    }
}

/// The ordinary camera, for iPhones without the live scanner.
struct CameraPicker: UIViewControllerRepresentable {
    let onFinish: (UIImage?) -> Void

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        picker.sourceType = .camera
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ picker: UIImagePickerController, context: Context) {}

    func makeCoordinator() -> Coordinator { Coordinator(onFinish: onFinish) }

    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let onFinish: (UIImage?) -> Void

        init(onFinish: @escaping (UIImage?) -> Void) { self.onFinish = onFinish }

        func imagePickerController(_ picker: UIImagePickerController, didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            onFinish(info[.originalImage] as? UIImage)
        }

        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) { onFinish(nil) }
    }
}
