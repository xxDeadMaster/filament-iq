import FilamentIQCore
import UIKit
import Vision

/// Reads printed words from a picture, on the iPhone.
enum LabelScanner {
    enum ScanError: LocalizedError {
        case unreadable

        var errorDescription: String? { "That picture could not be read. Try another one." }
    }

    static func lines(in image: UIImage) async throws -> [String] {
        guard let picture = image.cgImage else { throw ScanError.unreadable }
        let orientation = CGImagePropertyOrientation(image.imageOrientation)
        return try await Task.detached(priority: .userInitiated) {
            let request = VNRecognizeTextRequest()
            request.recognitionLevel = .accurate
            // Correction would "fix" product names and codes into ordinary words.
            request.usesLanguageCorrection = false
            try VNImageRequestHandler(cgImage: picture, orientation: orientation).perform([request])
            // Vision measures from the bottom, so the highest line comes first.
            return (request.results ?? [])
                .sorted { $0.boundingBox.midY > $1.boundingBox.midY }
                .compactMap { $0.topCandidates(1).first?.string }
        }.value
    }
}

private extension CGImagePropertyOrientation {
    init(_ orientation: UIImage.Orientation) {
        self = switch orientation {
        case .up: .up
        case .down: .down
        case .left: .left
        case .right: .right
        case .upMirrored: .upMirrored
        case .downMirrored: .downMirrored
        case .leftMirrored: .leftMirrored
        case .rightMirrored: .rightMirrored
        @unknown default: .up
        }
    }
}

/// A material form filled in from a label, plus where each value came from.
struct LabelPrefill {
    struct Finding: Identifiable, Equatable {
        let label: String
        let value: String?
        let source: String
        let isUncertain: Bool
        var id: String { label }
    }

    var draft: MaterialDraft
    var stock: PurchaseDraft
    var findings: [Finding]

    /// Values that are not on the label stay empty, so the user has to fill them in.
    init(_ reading: LabelReading, photo: Data?, typicalDensity: (String) -> Int?, locale: Locale = .current) {
        func text(_ value: Decimal) -> String { DecimalInput.text(for: value, locale: locale) }
        func finding<Value>(_ label: String, _ value: LabelValue<Value>?, _ show: (Value) -> String) -> Finding {
            Finding(label: label, value: value.map { show($0.value) }, source: value?.source ?? "", isUncertain: value?.isUncertain ?? false)
        }
        let isResin = reading.isResin?.value ?? (reading.milliliters != nil)

        var draft = MaterialDraft(locale: locale)
        draft.technology = isResin ? .resin : .fdm
        draft.brand = reading.brand?.value ?? ""
        draft.colorName = reading.color?.value ?? ""
        draft.photo = photo
        draft.typeName = reading.materialType?.value ?? ""
        // Without a type on the label, the form opens on an empty custom type instead of a guess.
        draft.isCustomType = reading.materialType == nil
        draft.density = reading.density.map { text($0.value) }
            ?? reading.materialType.flatMap { typicalDensity($0.value) }.map { FormText.micros($0, locale: locale) } ?? ""
        draft.diameter = reading.diameter.map { text($0.value) } ?? ""
        self.draft = draft

        var stock = PurchaseDraft()
        stock.amount = (isResin ? reading.milliliters : reading.grams).map { text($0.value) } ?? ""
        self.stock = stock

        findings = [
            finding("Brand", reading.brand) { $0 },
            finding("Material", reading.materialType) { $0 },
            finding("Color", reading.color) { $0 },
            isResin ? finding("Volume", reading.milliliters) { "\(text($0)) ml" } : finding("Weight", reading.grams) { "\(text($0)) g" }
        ]
        if !isResin { findings.append(finding("Diameter", reading.diameter) { "\(text($0)) mm" }) }
        if reading.density != nil { findings.append(finding("Density", reading.density) { "\(text($0)) g/cm³" }) }
    }
}
