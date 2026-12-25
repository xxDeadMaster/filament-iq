import SwiftUI

extension URL: @retroactive Identifiable {
    public var id: String { absoluteString }
}

struct ReportPreview: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accent) private var accent
    let file: URL

    var body: some View {
        NavigationStack {
            ScreenBackground {
                VStack(spacing: Spacing.m) {
                    PDFPreview(url: file).accessibilityIdentifier("report.preview")
                    ShareLink(item: file) { Label("Share or print", systemImage: "square.and.arrow.up") }
                        .buttonStyle(PrimaryButtonStyle()).padding(.horizontal, Spacing.l).padding(.bottom, Spacing.m)
                        .accessibilityIdentifier("report.share")
                }
            }
            .navigationTitle("Report")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } } }
        }
        .tint(accent.foreground)
    }
}
