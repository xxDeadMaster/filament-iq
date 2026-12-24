import AVFoundation
import FilamentIQCore
import PhotosUI
import SwiftData
import SwiftUI

struct ScannerView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accent) private var accent
    @Query private var profiles: [MaterialProfile]
    @State private var image: UIImage?
    @State private var lines: [String] = []
    @State private var prefill: LabelPrefill?
    @State private var showsEditor = false
    @State private var showsCamera = false
    @State private var selection: PhotosPickerItem?
    @State private var isReading = false
    @State private var failure: String?

    var body: some View {
        if showsEditor, let prefill {
            MaterialEditor(material: nil, prefill: prefill)
        } else {
            scanner
        }
    }

    private var scanner: some View {
        NavigationStack {
            ScreenBackground {
                ScrollView {
                    VStack(spacing: Spacing.l) {
                        sourceCard
                        if let prefill { resultCard(prefill) }
                    }
                    .padding(Spacing.l)
                }
            }
            .navigationTitle("Scan a label")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
        }
        .tint(accent.foreground)
        .fullScreenCover(isPresented: $showsCamera) {
            CameraPicker { picture in
                showsCamera = false
                if let picture { read(picture) }
            }
            .ignoresSafeArea()
        }
        .onChange(of: selection) { _, item in
            guard let item else { return }
            Task {
                defer { selection = nil }
                if let data = try? await item.loadTransferable(type: Data.self), let picture = UIImage(data: data) {
                    read(picture)
                } else {
                    failure = LabelScanner.ScanError.unreadable.localizedDescription
                }
            }
        }
        .failureAlert("Label not read", message: $failure)
    }

    private var sourceCard: some View {
        let pickerTitle = image == nil ? "Choose a picture" : "Choose another picture"
        return CardView {
            if let image {
                Image(uiImage: image).resizable().scaledToFit().frame(maxWidth: .infinity, maxHeight: 220)
                    .clipShape(.rect(cornerRadius: Radius.control)).accessibilityLabel("The label you chose")
            } else {
                Text("Take a sharp, straight photo of the label on the spool, bottle or box.")
                    .foregroundStyle(Palette.textPrimary)
            }
            if UIImagePickerController.isSourceTypeAvailable(.camera) {
                Button(image == nil ? "Take photo" : "Take another photo", action: openCamera).buttonStyle(PrimaryButtonStyle())
            }
            PhotosPicker(selection: $selection, matching: .images) { Text(pickerTitle) }
                .buttonStyle(SecondaryButtonStyle()).accessibilityIdentifier("scanner.choose")
            if isReading { HStack { ProgressView(); Text("Reading the label").foregroundStyle(Palette.textSecondary) } }
            Text("This reads the printed words on your iPhone. It does not look up products, so anything not printed on the label stays empty for you to fill in.")
                .font(.footnote).foregroundStyle(Palette.textSecondary)
        }
    }

    private func resultCard(_ prefill: LabelPrefill) -> some View {
        CardView {
            SectionTitle(text: "Found on the label")
            ForEach(prefill.findings) { FindingRow(finding: $0) }
            Button("Check and add to inventory") { showsEditor = true }.buttonStyle(PrimaryButtonStyle())
            Text("Nothing is saved until you check the form and tap Save.").font(.footnote).foregroundStyle(Palette.textSecondary)
            if !lines.isEmpty {
                DisclosureGroup("All words found") {
                    Text(lines.joined(separator: "\n")).font(.footnote).foregroundStyle(Palette.textSecondary)
                        .textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
                }
                .font(.subheadline)
            }
        }
    }

    private func openCamera() {
        if [.denied, .restricted].contains(AVCaptureDevice.authorizationStatus(for: .video)) {
            failure = "Filament IQ is not allowed to use the camera. Turn it on in the Settings app under Filament IQ, or choose a picture instead."
        } else {
            showsCamera = true
        }
    }

    private func read(_ picture: UIImage) {
        image = picture
        prefill = nil
        lines = []
        isReading = true
        Task {
            defer { isReading = false }
            do {
                lines = try await LabelScanner.lines(in: picture)
                guard !lines.isEmpty else {
                    failure = "No words were found. Try a closer photo with more light."
                    return
                }
                let photo = picture.jpegData(compressionQuality: 0.9).flatMap { PhotoField.prepare($0, keepsTransparency: false) }
                prefill = LabelPrefill(LabelParser.read(lines), photo: photo, typicalDensity: { name in
                    profiles.first { $0.name == name }?.densityMicros
                })
            } catch {
                failure = error.localizedDescription
            }
        }
    }
}

struct FindingRow: View {
    let finding: LabelPrefill.Finding

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.xs) {
            HStack(alignment: .firstTextBaseline) {
                Text(finding.label).foregroundStyle(Palette.textSecondary)
                Spacer(minLength: Spacing.s)
                Text(finding.value ?? "Not found").foregroundStyle(finding.value == nil ? Palette.textSecondary : Palette.textPrimary)
            }
            .font(.subheadline)
            if finding.isUncertain {
                Label("The label shows more than one. Check this.", systemImage: "exclamationmark.triangle.fill")
                    .font(.footnote).foregroundStyle(Palette.warning)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

private struct CameraPicker: UIViewControllerRepresentable {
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
