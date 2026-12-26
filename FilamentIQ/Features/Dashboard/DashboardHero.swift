import SwiftUI

/// The top of the dashboard: the material in use, and what the period brought in.
struct DashboardHero<Stepper: View>: View {
    @Environment(\.business) private var business
    @ScaledMetric(relativeTo: .largeTitle) private var numberSize: CGFloat = 60
    let material: Material?
    let report: AnalyticsReport
    let period: Stepper

    var body: some View {
        VStack(spacing: 0) {
            period
            if let material {
                NavigationLink(value: material) { SpoolPicture(material, height: 264).contentShape(.rect) }
                    .buttonStyle(PressableStyle())
                    .accessibilityLabel("\(material.displayName), \(material.colorName)")
                    .accessibilityIdentifier("dashboard.material")
            } else {
                SpoolPicture(hex: "", technology: .fdm, level: 1, height: 264)
            }
            VStack(spacing: 2) {
                Text("Profit").foregroundStyle(Palette.textSecondary)
                Text(money(report.profitMinor))
                    .font(.system(size: numberSize, weight: .semibold)).tracking(-2.5).monospacedDigit()
                    .foregroundStyle(Palette.textPrimary)
                    .lineLimit(1).minimumScaleFactor(0.4)
                    .contentTransition(.numericText())
                Text("\(money(report.revenueMinor)) earned, \(money(report.costMinor)) spent")
                    .foregroundStyle(Palette.textSecondary).multilineTextAlignment(.center)
            }
            .padding(.top, Spacing.l)
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("dashboard.profit")
        }
        .padding(.bottom, Spacing.s)
    }

    private func money(_ minor: Int) -> String { DisplayFormat.money(minor: minor, currencyCode: business.currencyCode) }
}
