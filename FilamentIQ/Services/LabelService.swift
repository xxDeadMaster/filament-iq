import CoreImage.CIFilterBuiltins
import UIKit

/// Everything printed on one spool label, so that it is useful even without the app.
struct SpoolLabel: Equatable {
    let title: String
    let color: String
    let details: String
    let hint: String
    let colorHex: String
    let code: String

    @MainActor
    init?(_ purchase: MaterialPurchase) {
        guard let material = purchase.material else { return nil }
        let grams = Decimal(purchase.originalMicros) / 1_000_000
        let size = material.technology == .fdm
            ? (grams >= 1000 ? "\((grams / 1000).formatted()) kg" : "\(grams.formatted()) g") : "\(grams.formatted()) ml"
        let diameter = material.diameterMicros > 0 ? "\((Decimal(material.diameterMicros) / 1_000_000).formatted()) mm" : ""
        title = material.displayName
        color = material.colorName
        details = [material.typeName, size, diameter].filter { !$0.isEmpty }.joined(separator: " · ")
        hint = material.printHint ?? ""
        colorHex = material.colorHex
        code = SpoolLink.url(for: purchase)
    }
}

@MainActor
enum LabelService {
    enum Paper: String, CaseIterable {
        case small = "Label printer", sheet = "Normal paper"

        var detail: String {
            switch self {
            case .small: "One label per page, 2.25 × 1.25 inches (57 × 32 mm)."
            case .sheet: "30 labels on US Letter, 2.625 × 1 inch each. Fits Avery 5160 sheets. Print at 100%."
            }
        }

        /// In points, 72 to the inch.
        var page: CGRect { self == .small ? CGRect(x: 0, y: 0, width: 162, height: 90) : CGRect(x: 0, y: 0, width: 612, height: 792) }

        var places: [CGRect] {
            switch self {
            case .small: [page]
            case .sheet:
                (0..<30).map { CGRect(x: 13.5 + Double($0 % 3) * 198, y: 36 + Double($0 / 3) * 72, width: 189, height: 72) }
            }
        }
    }

    static func data(for labels: [SpoolLabel], paper: Paper) -> Data {
        UIGraphicsPDFRenderer(bounds: paper.page).pdfData { context in
            for start in stride(from: 0, to: labels.count, by: paper.places.count) {
                context.beginPage()
                for (label, place) in zip(labels[start...], paper.places) { draw(label, in: place.insetBy(dx: 6, dy: 6)) }
            }
        }
    }

    static func file(for labels: [SpoolLabel], paper: Paper) throws -> URL {
        let url = URL.temporaryDirectory.appending(path: paper == .small ? "Spool labels.pdf" : "Spool labels sheet.pdf")
        try data(for: labels, paper: paper).write(to: url, options: .atomic)
        return url
    }

    /// Black dots on white, one pixel each. Larger sizes repeat pixels, so the edges stay sharp.
    static func qrCode(_ text: String) -> CGImage? {
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(text.utf8)
        filter.correctionLevel = "M"
        guard let output = filter.outputImage else { return nil }
        let large = output.transformed(by: CGAffineTransform(scaleX: 12, y: 12))
        return CIContext().createCGImage(large, from: large.extent)
    }

    private static func draw(_ label: SpoolLabel, in area: CGRect) {
        guard let context = UIGraphicsGetCurrentContext() else { return }
        let side = min(area.height, area.width * 0.42)
        if let code = qrCode(label.code) {
            context.saveGState()
            context.interpolationQuality = .none
            UIImage(cgImage: code).draw(in: CGRect(x: area.minX, y: area.midY - side / 2, width: side, height: side))
            context.restoreGState()
        }
        let left = area.minX + side + 6
        let width = area.maxX - left
        var top = area.minY
        func write(_ text: String, _ size: CGFloat, _ weight: UIFont.Weight, lines: CGFloat = 1) {
            guard !text.isEmpty else { return }
            let font = UIFont.systemFont(ofSize: size, weight: weight)
            let style = NSMutableParagraphStyle()
            style.lineBreakMode = lines > 1 ? .byWordWrapping : .byTruncatingTail
            let attributes: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: UIColor.black, .paragraphStyle: style]
            let limit = CGSize(width: width, height: font.lineHeight * lines + 1)
            let options: NSStringDrawingOptions = [.usesLineFragmentOrigin, .truncatesLastVisibleLine]
            let height = min((text as NSString).boundingRect(with: limit, options: options, attributes: attributes, context: nil).height.rounded(.up), limit.height)
            (text as NSString).draw(with: CGRect(x: left, y: top, width: width, height: height), options: options, attributes: attributes, context: nil)
            top += height + 1.5
        }
        write(label.color, 11, .bold, lines: 2)
        write(label.title, 8, .semibold, lines: 2)
        write(label.details, 7.5, .regular)
        write(label.hint, 6, .regular, lines: 2)
    }
}
