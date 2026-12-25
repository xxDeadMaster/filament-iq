import FilamentIQCore
import SwiftData
import SwiftUI

/// Finds a printer on the Wi-Fi, checks the connection, and adds the printer to the app.
struct ConnectPrinterView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accent) private var accent
    @Environment(\.business) private var business
    @Environment(\.modelContext) private var context
    @Environment(PrinterMonitor.self) private var monitor
    /// Nil adds a new printer.
    let printer: Printer?

    @State private var found: [FoundPrinter] = []
    @State private var progress: Double?
    @State private var search: Task<Void, Never>?
    @State private var address = ""
    @State private var system = PrinterSystem.bambu
    @State private var chosen: PrinterConnection?
    @State private var model = ""
    @State private var name = ""
    @State private var secret = ""
    @State private var isChecking = false
    @State private var failure: String?

    var body: some View {
        NavigationStack {
            ScreenBackground {
                ScrollView {
                    VStack(spacing: Spacing.l) {
                        if let chosen { detailsCard(chosen) } else { searchCard; addressCard; supportCard }
                    }
                    .padding(Spacing.l)
                }
                .scrollDismissesKeyboard(.interactively)
            }
            .navigationTitle(printer == nil ? "Connect a printer" : "Connect \(printer?.name ?? "")")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
            .keyboardDoneButton()
        }
        .tint(accent.foreground)
        .onDisappear { search?.cancel() }
        .failureAlert("Not connected", message: $failure)
    }

    private var searchCard: some View {
        CardView {
            SectionTitle(text: "Find it on your Wi-Fi")
            Text("Turn the printer on, and use the same Wi-Fi on your iPhone. The app asks for permission to use your local network.")
                .font(.subheadline).foregroundStyle(Palette.textSecondary)
            if let progress, progress < 1 {
                ProgressView(value: progress) { Text("Looking for printers").font(.footnote).foregroundStyle(Palette.textSecondary) }
                Button("Stop") { search?.cancel(); self.progress = nil }.buttonStyle(SecondaryButtonStyle())
            } else {
                Button(progress == nil ? "Find my printers" : "Look again", action: startSearch)
                    .buttonStyle(PrimaryButtonStyle()).accessibilityIdentifier("connect.find")
                if progress != nil && found.isEmpty {
                    Text("No printer answered. Check that it is on the same Wi-Fi, or enter its address below.").font(.footnote).foregroundStyle(Palette.warning)
                }
            }
            ForEach(found) { item in
                Button {
                    model = item.model
                    choose(item.connection, name: item.name)
                } label: {
                    RowLabel(title: item.name, detail: "\(item.connection.system.title) · \(item.connection.host)") { IconTile(symbol: "printer", color: accent.foreground) }
                }
                .buttonStyle(PressableStyle())
            }
        }
    }

    private var addressCard: some View {
        CardView {
            SectionTitle(text: "Or enter its address")
            FormRow(label: "Kind of printer") {
                Picker("Kind of printer", selection: $system) { ForEach(PrinterSystem.allCases) { Text($0.title).tag($0) } }.labelsHidden()
            }
            Text(system.detail).font(.footnote).foregroundStyle(Palette.textSecondary)
            InputField(label: "Address", text: $address, keyboard: .URL, capitalization: .never, identifier: "connect.address")
            Text("The printer shows it in its network settings, such as 192.168.1.50.").font(.footnote).foregroundStyle(Palette.textSecondary)
            Button("Next") {
                hideKeyboard()
                guard let parts = PrinterConnection.address(address), PrinterConnection.isLocal(parts.host) else {
                    failure = "Enter an address in your own network, such as 192.168.1.50."
                    return
                }
                model = ""
                choose(PrinterConnection(system: system, host: parts.host, port: parts.port), name: "\(system.title) printer")
            }
            .buttonStyle(SecondaryButtonStyle()).disabled(address.trimmed.isEmpty).accessibilityIdentifier("connect.next")
        }
    }

    private var supportCard: some View {
        CardView {
            SectionTitle(text: "Which printers work")
            ForEach(PrinterSystem.allCases) { DetailRow(label: $0.title, value: $0.detail) }
            Text("Other printers cannot be asked over Wi-Fi. Add them by hand and use the print timer. Filament IQ only reads: it never starts, stops or changes a print.")
                .font(.footnote).foregroundStyle(Palette.textSecondary)
        }
    }

    private func detailsCard(_ connection: PrinterConnection) -> some View {
        CardView {
            SectionTitle(text: "\(connection.system.title) at \(connection.host)")
            if printer == nil { InputField(label: "Name in the app", text: $name, capitalization: .words, identifier: "connect.name") }
            if let secretName = connection.system.secretName {
                InputField(label: secretName, text: $secret, capitalization: .never, identifier: "connect.secret")
                Text(connection.system.secretHelp).font(.footnote).foregroundStyle(Palette.textSecondary)
                Text("The code stays on this iPhone. It is sent only to the printer and is not part of your backups.").font(.footnote).foregroundStyle(Palette.textSecondary)
            }
            Button(isChecking ? "Checking" : "Connect") { connect(connection) }
                .buttonStyle(PrimaryButtonStyle())
                .disabled(isChecking || (connection.system.secretName != nil && secret.trimmed.isEmpty))
                .accessibilityIdentifier("connect.go")
            if isChecking { ProgressView().frame(maxWidth: .infinity) }
            Button("Choose another") { chosen = nil }.buttonStyle(SecondaryButtonStyle()).disabled(isChecking)
        }
    }

    private func startSearch() {
        hideKeyboard()
        guard let network = PrinterFinder.network() else {
            failure = "Your iPhone is not on Wi-Fi. Turn Wi-Fi on, and use the same network as your printer."
            return
        }
        found = []
        progress = 0
        search = Task {
            await PrinterFinder.search(network: network, progress: { progress = $0 }, found: { found.append($0) })
        }
    }

    private func choose(_ connection: PrinterConnection, name: String) {
        search?.cancel()
        progress = nil
        chosen = connection
        self.name = name
        secret = ""
    }

    private func connect(_ start: PrinterConnection) {
        hideKeyboard()
        var connection = start
        connection.secret = secret.trimmed
        isChecking = true
        Task {
            defer { isChecking = false }
            do {
                if connection.system == .bambu, connection.serial.isEmpty {
                    connection.serial = await PrinterLink.bambuSerial(host: connection.host, port: connection.port, timeout: .seconds(8)) ?? ""
                }
                if model.isEmpty, connection.system == .bambu { model = PrinterReport.bambuModel(serial: connection.serial) }
                let status = try await PrinterLink(connection: connection).firstStatus()
                let target = try printer ?? addPrinter(connection)
                try monitor.connect(connection, to: target.id, name: target.name, status: status)
                dismiss()
            } catch {
                failure = error.localizedDescription
            }
        }
    }

    private func addPrinter(_ connection: PrinterConnection) throws -> Printer {
        var draft = PrinterDraft(defaultRateMicros: business.printerRateMicros)
        draft.name = name.trimmed.isEmpty ? "\(connection.system.title) printer" : name.trimmed
        switch connection.system {
        case .bambu: draft.manufacturer = "Bambu Lab"
        case .prusa: draft.manufacturer = "Prusa"
        case .elegoo: draft.manufacturer = "Elegoo"
        case .klipper, .octoPrint: break
        }
        draft.modelName = model
        // Elegoo's connected printers are resin printers, except for the Centauri.
        draft.technology = connection.system == .elegoo && !model.localizedCaseInsensitiveContains("centauri") && !model.isEmpty ? .resin : .fdm
        switch draft.validated(currencyCode: business.currencyCode) {
        case .success(let values): return try PrinterService(context: context).save(values, to: nil, currencyCode: business.currencyCode)
        case .failure(let errors): throw PrinterLinkError.other(errors.messages.values.first ?? "Check the name.")
        }
    }
}
