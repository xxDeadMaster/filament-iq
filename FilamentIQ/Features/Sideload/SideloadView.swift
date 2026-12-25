import SwiftUI

/// A ring that empties as the time runs out, with the days in the middle.
struct SideloadRing: View {
    @Environment(\.accent) private var accent
    let clock: SideloadClock
    let now: Date
    @ScaledMetric(relativeTo: .title) private var size: CGFloat = 72

    var body: some View {
        let left = clock.parts(now: now)
        ZStack {
            Circle().stroke(Palette.field, lineWidth: 8)
            Circle().trim(from: 0, to: clock.share(now: now))
                .stroke(clock.isEndingSoon(now: now) ? Palette.warning : accent.foreground, style: StrokeStyle(lineWidth: 8, lineCap: .round))
                .rotationEffect(.degrees(-90))
            VStack(spacing: 0) {
                Text("\(left.days > 0 ? left.days : left.hours)")
                    .font(.system(.title2, design: .rounded, weight: .bold).monospacedDigit()).foregroundStyle(Palette.textPrimary)
                Text(left.days > 0 ? (left.days == 1 ? "day" : "days") : (left.hours == 1 ? "hour" : "hours"))
                    .font(.caption2).foregroundStyle(Palette.textSecondary)
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

/// The countdown, for the More tab and the dashboard. Shows nothing when the app was not sideloaded.
struct SideloadCard: View {
    @AppStorage(SideloadClock.refreshedKey) private var refreshed = 0.0
    /// On the dashboard it appears only when time is short.
    var onlyWhenSoon = false

    var body: some View {
        TimelineView(.everyMinute) { time in
            if let clock = SideloadClock.current(refreshed: refreshed), !onlyWhenSoon || clock.isEndingSoon(now: time.date) {
                NavigationLink(value: MoreDestination.sideload) {
                    CardView {
                        HStack(spacing: Spacing.l) {
                            SideloadRing(clock: clock, now: time.date)
                            VStack(alignment: .leading, spacing: Spacing.xs) {
                                Text(clock.isOutdated(now: time.date) ? "Restart the countdown" : "Sideload again in")
                                    .font(.subheadline).foregroundStyle(Palette.textSecondary)
                                Text(clock.isOutdated(now: time.date) ? "Tap if you refreshed the app" : clock.timeLeft(now: time.date))
                                    .font(.headline).foregroundStyle(Palette.textPrimary).contentTransition(.numericText())
                                if !clock.isOutdated(now: time.date) {
                                    Text("By \(clock.ends.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day().hour().minute()))")
                                        .font(.footnote).foregroundStyle(Palette.textSecondary)
                                }
                            }
                            .multilineTextAlignment(.leading)
                            Spacer(minLength: 0)
                            Image(systemName: "chevron.right")
                                .font(.footnote.weight(.semibold)).foregroundStyle(Palette.textSecondary).accessibilityHidden(true)
                        }
                    }
                    .contentShape(.rect)
                }
                .buttonStyle(PressableStyle())
                .accessibilityIdentifier("sideload.card")
            }
        }
    }
}

struct SideloadView: View {
    @Environment(AppLaunch.self) private var launch
    @AppStorage(SideloadClock.reminderKey) private var reminds = false
    @State private var clock = SideloadClock.current()
    @State private var problem: String?
    @State private var asksRefresh = false

    var body: some View {
        ScreenBackground {
            ScrollView {
                VStack(spacing: Spacing.l) {
                    if let clock {
                        TimelineView(.periodic(from: .now, by: 1)) { time in countdown(clock, time.date) }
                        CardView {
                            Toggle("Remind me before it ends", isOn: $reminds)
                                .foregroundStyle(Palette.textPrimary).accessibilityIdentifier("sideload.reminder")
                            Text("You get a reminder one day before, and again three hours before.")
                                .font(.footnote).foregroundStyle(Palette.textSecondary)
                        }
                        CardView {
                            SectionTitle(text: "Used AltStore or SideStore?")
                            Text("They can refresh the app without the app noticing. Tap this after a refresh. With Sideloadly, the countdown restarts by itself.")
                                .font(.subheadline).foregroundStyle(Palette.textSecondary)
                            Button("I refreshed it") { asksRefresh = true }
                                .buttonStyle(SecondaryButtonStyle()).accessibilityIdentifier("sideload.refreshed")
                        }
                    } else {
                        EmptyStateView(
                            symbol: "checkmark.seal", title: "No countdown needed",
                            message: "This copy of the app has no sideloading end date."
                        )
                    }
                    CardView {
                        SectionTitle(text: "How to sideload again")
                        step(1, "Save a backup first: More, then Backup and data.")
                        step(2, "Open your sideloading app and refresh Filament IQ, or install the .ipa file again.")
                        step(3, "Install over the app. Do not delete it, because that deletes your records.")
                        if let link = URL(string: "https://github.com/xxDeadMaster/filament-iq/releases") {
                            Link(destination: link) { Label("Get the newest version", systemImage: "arrow.down.circle") }
                                .font(.subheadline).frame(minHeight: 44)
                        }
                    }
                }
                .padding(Spacing.l)
            }
        }
        .navigationTitle("Sideload countdown")
        .navigationBarTitleDisplayMode(.inline)
        .onChange(of: reminds) { updateReminder() }
        .confirmationDialog("Restart the countdown?", isPresented: $asksRefresh, titleVisibility: .visible) {
            Button("Restart from now") {
                SideloadClock.markRefreshed()
                clock = .current()
                Task { await launch.updateReminders() }
            }
        } message: {
            Text("Only do this right after a refresh. The app cannot check it.")
        }
        .failureAlert("Reminders are off", message: $problem)
    }

    private func countdown(_ clock: SideloadClock, _ now: Date) -> some View {
        CardView {
            VStack(spacing: Spacing.m) {
                if clock.isOutdated(now: now) {
                    Text("The end date has passed, but the app still opens").font(.headline).foregroundStyle(Palette.textPrimary)
                    Text("It was probably refreshed. Tap \u{201C}I refreshed it\u{201D} to restart the countdown.")
                        .font(.subheadline).foregroundStyle(Palette.textSecondary)
                } else {
                    Text("Sideload again in").font(.subheadline).foregroundStyle(Palette.textSecondary)
                    let left = clock.parts(now: now)
                    let seconds = max(0, Int(clock.ends.timeIntervalSince(now))) % 60
                    HStack(alignment: .top, spacing: Spacing.m) {
                        unit(left.days, "days"); unit(left.hours, "hours"); unit(left.minutes, "min"); unit(seconds, "sec")
                    }
                    ProgressView(value: clock.share(now: now)).tint(clock.isEndingSoon(now: now) ? Palette.warning : nil)
                    Text("The app stops opening on \(clock.ends.formatted(date: .complete, time: .shortened)). Your records stay on the iPhone.")
                        .font(.footnote).foregroundStyle(Palette.textSecondary)
                }
            }
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(clock.isOutdated(now: now) ? "The end date has passed" : "Sideload again in \(clock.timeLeft(now: now))")
        .accessibilityIdentifier("sideload.countdown")
    }

    private func unit(_ value: Int, _ name: String) -> some View {
        VStack(spacing: 2) {
            Text(value.formatted(.number.precision(.integerLength(2...))))
                .font(.system(.largeTitle, design: .rounded, weight: .bold).monospacedDigit()).foregroundStyle(Palette.textPrimary)
                .lineLimit(1).minimumScaleFactor(0.5)
            Text(name).font(.caption).foregroundStyle(Palette.textSecondary).lineLimit(1).minimumScaleFactor(0.6)
        }
        .frame(maxWidth: .infinity)
    }

    private func step(_ number: Int, _ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: Spacing.m) {
            Text("\(number)").font(.subheadline.weight(.bold)).foregroundStyle(Palette.textPrimary)
            Text(text).font(.subheadline).foregroundStyle(Palette.textSecondary)
        }
        .accessibilityElement(children: .combine)
    }

    private func updateReminder() {
        Task {
            if reminds, await !NotificationService.shared.requestPermission() {
                reminds = false
                problem = "Notifications are turned off for Filament IQ. You can turn them on in the iPhone's Settings app."
            }
            await launch.updateReminders()
        }
    }
}
