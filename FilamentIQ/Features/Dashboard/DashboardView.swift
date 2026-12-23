import SwiftData
import SwiftUI

struct DashboardView: View {
    @Environment(AppRouter.self) private var router
    @Query private var allSettings: [BusinessSettings]
    @Query(DashboardView.recentActivity) private var activity: [ActivityEvent]

    private static var recentActivity: FetchDescriptor<ActivityEvent> {
        var request = FetchDescriptor<ActivityEvent>(sortBy: [SortDescriptor(\.date, order: .reverse)])
        request.fetchLimit = 5
        return request
    }

    var body: some View {
        ScreenBackground {
            ScrollView {
                VStack(spacing: Spacing.l) {
                    if let settings = allSettings.first, !settings.businessName.isEmpty {
                        businessCard(settings)
                        ratesCard(settings)
                        activityCard
                    } else {
                        CardView {
                            EmptyStateView(
                                symbol: "building.2",
                                title: "Set up your business",
                                message: "Add your business name, currency and default rates. "
                                    + "Your calculations and quotes will start from them.",
                                actionTitle: "Set up business",
                                action: router.openSettings
                            )
                        }
                    }
                }
                .padding(Spacing.l)
            }
        }
        .navigationTitle("Dashboard")
    }

    private func businessCard(_ settings: BusinessSettings) -> some View {
        CardView {
            Text(settings.businessName)
                .font(.title2.weight(.semibold))
                .foregroundStyle(Palette.textPrimary)
                .accessibilityIdentifier("dashboard.businessName")
            if hasAllRates(settings) {
                StatusBadge(text: "Default rates set", tone: .good)
            } else {
                StatusBadge(text: "Some rates are not set", tone: .warning)
            }
        }
    }

    private func ratesCard(_ settings: BusinessSettings) -> some View {
        CardView {
            SectionTitle(text: "Default rates")
            Grid(horizontalSpacing: Spacing.l, verticalSpacing: Spacing.l) {
                GridRow {
                    MetricTile(
                        label: "Electricity", value: rate(settings.electricityRateMicros, settings), unit: "per kWh"
                    )
                    MetricTile(label: "Labor", value: rate(settings.laborRateMicros, settings), unit: "per hour")
                }
                GridRow {
                    MetricTile(label: "Printer", value: rate(settings.printerRateMicros, settings), unit: "per hour")
                    MetricTile(
                        label: "Markup", value: DisplayFormat.percent(micros: settings.markupMicros), unit: "on cost"
                    )
                }
            }
            Button("Edit rates", action: router.openSettings)
                .buttonStyle(SecondaryButtonStyle())
        }
    }

    private var activityCard: some View {
        CardView {
            SectionTitle(text: "Recent activity")
            ForEach(activity) { event in
                HStack(alignment: .firstTextBaseline, spacing: Spacing.m) {
                    Text(event.message)
                        .foregroundStyle(Palette.textPrimary)
                    Spacer(minLength: Spacing.s)
                    Text(event.date, format: .dateTime.month(.abbreviated).day().hour().minute())
                        .font(.footnote.monospacedDigit())
                        .foregroundStyle(Palette.textSecondary)
                }
                .font(.subheadline)
                .accessibilityElement(children: .combine)
            }
        }
    }

    private func rate(_ micros: Int, _ settings: BusinessSettings) -> String {
        micros == 0 ? "Not set" : DisplayFormat.rate(micros: micros, currencyCode: settings.currencyCode)
    }

    private func hasAllRates(_ settings: BusinessSettings) -> Bool {
        settings.electricityRateMicros > 0 && settings.laborRateMicros > 0
            && settings.printerRateMicros > 0 && settings.markupMicros > 0
    }
}
