import FilamentIQCore
import SwiftData
import SwiftUI

extension PrinterStatus.State {
    var label: String {
        switch self {
        case .idle: "Ready"
        case .preparing: "Getting ready"
        case .printing: "Printing"
        case .paused: "Paused"
        case .finished: "Finished"
        case .failed: "Stopped or failed"
        case .unknown: "Connected"
        }
    }

    var tone: StatusBadge.Tone {
        switch self {
        case .paused: .warning
        case .failed: .critical
        case .finished, .printing: .good
        default: .neutral
        }
    }
}

/// What one printer is doing now, with a clock that counts down by itself.
struct LivePrinterLines: View {
    @Environment(\.accent) private var accent
    let live: LivePrinter

    var body: some View {
        TimelineView(.periodic(from: .now, by: 10)) { time in
            let status = live.status
            // A timer reaches its end without any news from a printer.
            let state = live.isTimer && (live.ends ?? .distantFuture) <= time.date ? PrinterStatus.State.finished : status.state
            VStack(alignment: .leading, spacing: Spacing.s) {
                HStack(alignment: .firstTextBaseline) {
                    StatusBadge(text: live.problem != nil && !status.isActive ? "Not reachable" : state.label, tone: live.problem != nil && !status.isActive ? .warning : state.tone)
                    Spacer(minLength: Spacing.s)
                    if state == .printing, let ends = live.ends, ends > time.date {
                        Text(timerInterval: time.date...ends, countsDown: true)
                            .font(.title3.weight(.bold).monospacedDigit()).foregroundStyle(Palette.textPrimary).multilineTextAlignment(.trailing)
                    }
                }
                if !status.title.isEmpty && state != .idle {
                    Text(status.title).font(.subheadline).foregroundStyle(Palette.textPrimary).lineLimit(2)
                }
                if [.preparing, .printing, .paused].contains(state) {
                    if let progress = live.progress(now: time.date) {
                        ProgressView(value: progress).tint(state == .paused ? Palette.warning : accent.foreground)
                            .accessibilityLabel("Progress").accessibilityValue(progress.formatted(.percent.precision(.fractionLength(0))))
                    }
                    Text(facts(status, now: time.date)).font(.footnote.monospacedDigit()).foregroundStyle(Palette.textSecondary)
                }
                if live.problem != nil && status.isActive {
                    Text("No answer right now. Showing the last known time.").font(.footnote).foregroundStyle(Palette.warning)
                }
            }
        }
    }

    private func facts(_ status: PrinterStatus, now: Date) -> String {
        var parts: [String] = []
        if let progress = live.progress(now: now) { parts.append(progress.formatted(.percent.precision(.fractionLength(0)))) }
        if let layer = status.layer, let layers = status.layers, layers > 0 { parts.append("layer \(layer) of \(layers)") }
        if let ends = live.ends, ends > now, status.state != .paused {
            let sameDay = Calendar.current.isDate(ends, inSameDayAs: now)
            parts.append("done \(sameDay ? "at" : ends.formatted(.dateTime.weekday(.abbreviated))) \(ends.formatted(date: .omitted, time: .shortened))")
        }
        if let nozzle = status.nozzle { parts.append("nozzle \(Int(nozzle.rounded())) °C") }
        if let bed = status.bed { parts.append("bed \(Int(bed.rounded())) °C") }
        return parts.joined(separator: " · ")
    }
}

/// The live part of a printer's own page.
struct LivePrinterCard: View {
    @Environment(PrinterMonitor.self) private var monitor
    let printer: Printer
    @State private var isConnecting = false
    @State private var isTiming = false
    @State private var isRecording = false
    @State private var confirmsDisconnect = false

    var body: some View {
        let live = monitor.live[printer.id]
        let connection = monitor.connections[printer.id]
        CardView {
            HStack {
                SectionTitle(text: "Now")
                Spacer()
                if let connection {
                    Menu {
                        Button("Disconnect", systemImage: "wifi.slash", role: .destructive) { confirmsDisconnect = true }
                    } label: { MenuLabel(text: connection.system.title, symbol: "wifi") }
                }
            }
            if let live {
                LivePrinterLines(live: live)
                if let problem = live.problem { Text(problem).font(.footnote).foregroundStyle(Palette.textSecondary) }
                if ([.finished, .failed].contains(live.status.state) && !monitor.recorded.contains(printer.id)) || (live.isTimer && (live.ends ?? .distantFuture) <= .now) {
                    Button("Record this print") { isRecording = true }.buttonStyle(PrimaryButtonStyle()).accessibilityIdentifier("printer.record")
                }
                if live.isTimer {
                    Button("Remove the timer") { monitor.cancelTimer(printer.id) }.buttonStyle(SecondaryButtonStyle()).accessibilityIdentifier("printer.stopTimer")
                }
            } else if connection != nil {
                HStack(spacing: Spacing.s) { ProgressView(); Text("Asking the printer").foregroundStyle(Palette.textSecondary) }
            }
            if connection == nil && live == nil {
                Text("Connect it to see what it prints and how long it takes. Or set a timer yourself.").font(.subheadline).foregroundStyle(Palette.textSecondary)
                Button("Connect this printer") { isConnecting = true }.buttonStyle(PrimaryButtonStyle()).accessibilityIdentifier("printer.connect")
                Button("Start a timer") { isTiming = true }.buttonStyle(SecondaryButtonStyle()).accessibilityIdentifier("printer.timer")
            }
        }
        .sheet(isPresented: $isConnecting) { ConnectPrinterView(printer: printer) }
        .sheet(isPresented: $isTiming) { PrintTimerSheet(printer: printer) }
        .sheet(isPresented: $isRecording) { RecordFinishedPrint(printer: printer, status: live?.status ?? PrinterStatus()) }
        .confirmationDialog("Disconnect \(printer.name)?", isPresented: $confirmsDisconnect, titleVisibility: .visible) {
            Button("Disconnect", role: .destructive) { monitor.disconnect(printer.id) }
        } message: {
            Text("Its address and code are removed from this iPhone. The printer and its history stay in the app.")
        }
    }
}

/// All printers that are connected or have a timer, for the dashboard.
struct PrintersNowCard: View {
    @Environment(PrinterMonitor.self) private var monitor
    let printers: [Printer]

    var body: some View {
        let shown = printers.filter { !$0.isArchived && (monitor.live[$0.id] != nil || monitor.connections[$0.id] != nil) }.sorted { $0.name < $1.name }
        if !shown.isEmpty {
            CardView {
                SectionTitle(text: "Printers now")
                ForEach(shown) { printer in
                    NavigationLink(value: printer) {
                        VStack(alignment: .leading, spacing: Spacing.s) {
                            HStack {
                                Text(printer.name).font(.headline).foregroundStyle(Palette.textPrimary)
                                Spacer()
                                Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(Palette.textSecondary).accessibilityHidden(true)
                            }
                            if let live = monitor.live[printer.id] { LivePrinterLines(live: live) } else { Text("Asking the printer").font(.footnote).foregroundStyle(Palette.textSecondary) }
                        }
                        .contentShape(.rect)
                    }
                    .buttonStyle(PressableStyle())
                    if printer.id != shown.last?.id { Divider().overlay(Palette.border) }
                }
            }
            .accessibilityIdentifier("dashboard.printersNow")
        }
    }
}

struct PrintTimerSheet: View {
    @Environment(PrinterMonitor.self) private var monitor
    let printer: Printer
    @State private var title = ""
    @State private var hours = ""
    @State private var minutes = ""
    @State private var error: String?

    var body: some View {
        EditorSheet(title: "Print timer", hasChanges: !hours.isEmpty || !minutes.isEmpty, onSave: start) {
            CardView {
                Text("Enter the time your slicer or printer shows. You get a notification when it should be done, and the time is on your Lock Screen.")
                    .font(.subheadline).foregroundStyle(Palette.textSecondary)
                InputField(label: "What is printing (optional)", text: $title, identifier: "timer.title")
                InputField(label: "Hours", text: $hours, unit: "h", error: error, keyboard: .numberPad, identifier: "timer.hours")
                InputField(label: "Minutes", text: $minutes, unit: "min", keyboard: .numberPad, identifier: "timer.minutes")
            }
        }
    }

    private func start() throws -> Bool {
        let whole = Int(hours.trimmed) ?? 0, part = Int(minutes.trimmed) ?? 0
        guard (0...500).contains(whole), (0...59).contains(part), whole * 60 + part > 0 else {
            error = "Enter the time, up to 500 hours and 59 minutes."
            return false
        }
        monitor.startTimer(printer.id, name: printer.name, title: title.trimmed, seconds: (whole * 60 + part) * 60)
        return true
    }
}

/// Puts a finished print into a project, with the values that are already known.
private struct RecordFinishedPrint: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accent) private var accent
    @Environment(PrinterMonitor.self) private var monitor
    @Query private var jobs: [PrintJob]
    let printer: Printer
    let status: PrinterStatus
    @State private var chosen: PrintJob?

    var body: some View {
        if let chosen {
            RunEditor(job: chosen, printer: printer, status: status) { monitor.markRecorded(printer.id) }
        } else {
            NavigationStack {
                ScreenBackground {
                    ScrollView {
                        CardView {
                            SectionTitle(text: "Which job was it?")
                            if open.isEmpty {
                                Text("There are no open print jobs. Add one to a project first, and then record the print there.").foregroundStyle(Palette.textSecondary)
                            }
                            ForEach(open) { job in
                                Button { chosen = job } label: {
                                    RowLabel(title: job.name, detail: job.part?.project?.name) { IconTile(symbol: "square.stack.3d.up", color: accent.foreground) }
                                }
                                .buttonStyle(PressableStyle())
                            }
                        }
                        .padding(Spacing.l)
                    }
                }
                .navigationTitle("Record a print")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
            }
            .tint(accent.foreground)
        }
    }

    /// Jobs planned on this printer come first.
    private var open: [PrintJob] {
        jobs.filter { ($0.status == .queued || $0.status == .printing) && $0.part?.project?.isActive == true }
            .sorted { ($0.printer?.id == printer.id ? 0 : 1, $0.name) < ($1.printer?.id == printer.id ? 0 : 1, $1.name) }
    }
}
