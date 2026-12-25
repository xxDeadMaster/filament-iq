import FilamentIQCore
import SwiftUI

/// Lets the user pick a sliced file and hands over what is in it.
struct SlicedFileButton: View {
    let onRead: (_ name: String, _ file: SlicedFile) -> Void
    @State private var isPicking = false
    @State private var failure: String?
    @State private var summary: String?

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.xs) {
            Button { isPicking = true } label: {
                Label("Fill in from a sliced file", systemImage: "doc.badge.arrow.up").font(.subheadline.weight(.semibold)).frame(minHeight: 44)
            }
            .accessibilityIdentifier("sliced.pick")
            Text(summary ?? "G-code or a sliced 3MF. Fills in the print time and the grams.").font(.footnote).foregroundStyle(Palette.textSecondary)
        }
        // iPhones do not know these file types, so every file can be chosen and is checked when opened.
        .fileImporter(isPresented: $isPicking, allowedContentTypes: [.item]) { result in
            do {
                let url = try result.get()
                let file = try SlicedFileReader.read(url)
                var status = PrinterStatus()
                status.fileName = url.lastPathComponent
                onRead(status.title, file)
                summary = "Filled in from \(url.lastPathComponent)."
                    + (file.filaments.isEmpty && file.meters != nil ? " It gives only a length, so check the density and diameter." : "")
            } catch {
                failure = error.localizedDescription
            }
        }
        .failureAlert("Nothing was filled in", message: $failure)
    }
}
