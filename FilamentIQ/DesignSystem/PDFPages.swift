import PDFKit
import SwiftUI

/// Small pages, such as labels, drawn as pictures. PDFKit's own view can stay white for pages this small.
struct PDFPages: View {
    let url: URL
    @State private var pages: [UIImage] = []

    var body: some View {
        ScrollView {
            VStack(spacing: Spacing.m) {
                ForEach(pages.indices, id: \.self) { index in
                    Image(uiImage: pages[index]).resizable().scaledToFit().clipShape(.rect(cornerRadius: 6)).accessibilityLabel("Page \(index + 1)")
                }
            }
            .frame(maxWidth: .infinity)
        }
        .task(id: url) { pages = Self.pictures(url) }
    }

    static func pictures(_ url: URL, width: CGFloat = 1200) -> [UIImage] {
        guard let document = PDFDocument(url: url) else { return [] }
        // Only the start of a very long list is needed to check the look.
        return (0..<min(document.pageCount, 12)).compactMap { index in
            guard let page = document.page(at: index) else { return nil }
            let box = page.bounds(for: .mediaBox)
            let scale = width / max(box.width, 1)
            let format = UIGraphicsImageRendererFormat()
            format.scale = 1
            return UIGraphicsImageRenderer(size: CGSize(width: width, height: box.height * scale), format: format).image { drawing in
                UIColor.white.setFill()
                drawing.fill(drawing.format.bounds)
                // PDF pages count upwards from the bottom.
                drawing.cgContext.translateBy(x: 0, y: box.height * scale)
                drawing.cgContext.scaleBy(x: scale, y: -scale)
                page.draw(with: .mediaBox, to: drawing.cgContext)
            }
        }
    }
}
