import SwiftUI
import UIKit

/// The logos that come with the app. The name is the one iOS knows the icon by.
enum AppLogo: String, CaseIterable, Identifiable {
    case spoolQ = "SpoolQ", layerCube = "LayerCube", risingPrint = "RisingPrint", letters = "Letters", layeredDrop = "LayeredDrop"
    var id: Self { self }

    var title: String {
        switch self {
        case .spoolQ: "Spool Q"
        case .layerCube: "Layer Cube"
        case .risingPrint: "Rising Print"
        case .letters: "IQ Letters"
        case .layeredDrop: "Layered Drop"
        }
    }

    /// Nothing means the standard icon.
    var iconName: String? { self == .spoolQ ? nil : "AppIcon" + rawValue }
    var imageName: String { "Logo" + rawValue }

    @MainActor static var current: AppLogo { allCases.first { $0.iconName == UIApplication.shared.alternateIconName } ?? .spoolQ }
}

struct AppIconPicker: View {
    @Environment(\.accent) private var accent
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var current = AppLogo.current
    @State private var problem: String?

    var body: some View {
        CardView {
            SectionTitle(text: "App icon")
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), alignment: .top), count: typeSize.isAccessibilitySize ? 2 : 3), spacing: Spacing.l) {
                ForEach(AppLogo.allCases) { logo in
                    Button { choose(logo) } label: {
                        VStack(spacing: Spacing.s) {
                            Image(logo.imageName).resizable().scaledToFit()
                                .frame(width: 68, height: 68).clipShape(.rect(cornerRadius: 15))
                                .padding(4)
                                .overlay { RoundedRectangle(cornerRadius: 19).strokeBorder(logo == current ? accent.foreground : .clear, lineWidth: 3) }
                            Text(logo.title).font(.caption).multilineTextAlignment(.center)
                                .foregroundStyle(logo == current ? Palette.textPrimary : Palette.textSecondary)
                        }
                        .frame(maxWidth: .infinity).contentShape(.rect)
                    }
                    .buttonStyle(PressableStyle())
                    .accessibilityLabel(logo.title)
                    .accessibilityAddTraits(logo == current ? .isSelected : [])
                    .accessibilityIdentifier("icon.\(logo.rawValue)")
                }
            }
            Text("The icon on your Home Screen changes right away.").font(.footnote).foregroundStyle(Palette.textSecondary)
        }
        .failureAlert("The icon was not changed", message: $problem)
    }

    private func choose(_ logo: AppLogo) {
        guard logo != current else { return }
        Task {
            do {
                try await UIApplication.shared.setAlternateIconName(logo.iconName)
                current = logo
            } catch {
                problem = error.localizedDescription
            }
        }
    }
}
