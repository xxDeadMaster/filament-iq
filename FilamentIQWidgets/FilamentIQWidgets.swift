import ActivityKit
import FilamentIQCore
import SwiftUI
import WidgetKit

@main
struct FilamentIQWidgets: WidgetBundle {
    var body: some Widget { PrintActivityWidget() }
}

/// The running print on the Lock Screen and in the Dynamic Island. The time counts down by itself.
struct PrintActivityWidget: Widget {
    private let accent = Color(red: 0.65, green: 0.55, blue: 0.98)

    var body: some WidgetConfiguration {
        ActivityConfiguration(for: PrintActivityAttributes.self) { context in
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Label(context.attributes.printer, systemImage: "printer.fill").font(.subheadline.weight(.semibold))
                    Spacer()
                    countdown(context.state).font(.title2.weight(.bold).monospacedDigit()).multilineTextAlignment(.trailing).frame(maxWidth: 130, alignment: .trailing)
                }
                Text(context.state.title).font(.footnote).foregroundStyle(.secondary).lineLimit(1)
                bar(context.state)
            }
            .padding()
            .foregroundStyle(.white)
            .activityBackgroundTint(Color(red: 0.05, green: 0.07, blue: 0.14))
            .activitySystemActionForegroundColor(.white)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) { Label(context.attributes.printer, systemImage: "printer.fill").font(.subheadline).lineLimit(1) }
                DynamicIslandExpandedRegion(.trailing) {
                    countdown(context.state).font(.headline.monospacedDigit()).multilineTextAlignment(.trailing).frame(maxWidth: 90, alignment: .trailing)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    VStack(alignment: .leading) {
                        Text(context.state.title).font(.footnote).foregroundStyle(.secondary).lineLimit(1)
                        bar(context.state)
                    }
                }
            } compactLeading: {
                Image(systemName: "printer.fill").foregroundStyle(accent)
            } compactTrailing: {
                countdown(context.state).monospacedDigit().multilineTextAlignment(.trailing).frame(maxWidth: 52)
            } minimal: {
                Image(systemName: "printer.fill").foregroundStyle(accent)
            }
        }
    }

    @ViewBuilder
    private func countdown(_ state: PrintActivityAttributes.ContentState) -> some View {
        if state.isPaused {
            Text("Paused")
        } else if state.end <= .now {
            Text("Done")
        } else {
            Text(timerInterval: state.start...state.end, countsDown: true)
        }
    }

    @ViewBuilder
    private func bar(_ state: PrintActivityAttributes.ContentState) -> some View {
        if state.isPaused || state.end <= state.start {
            ProgressView(value: 0.5).tint(.gray)
        } else {
            ProgressView(timerInterval: state.start...state.end, countsDown: false, label: { EmptyView() }, currentValueLabel: { EmptyView() }).tint(accent)
        }
    }
}
