import SwiftData
import SwiftUI
import UniformTypeIdentifiers

struct ExportDocument: FileDocument {
    static let readableContentTypes: [UTType] = [.json, .commaSeparatedText]
    var data = Data()

    init(data: Data) { self.data = data }

    init(configuration: ReadConfiguration) throws { data = configuration.file.regularFileContents ?? Data() }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper { FileWrapper(regularFileWithContents: data) }
}

struct BackupView: View {
    private struct Candidate {
        let data: Data
        let file: BackupFile
    }

    private struct Export {
        let document: ExportDocument
        let type: UTType
        let name: String
        let isBackup: Bool
    }

    @Environment(AppLaunch.self) private var launch
    @Environment(\.modelContext) private var context
    @State private var export: Export?
    @State private var isImporting = false
    @State private var candidate: Candidate?
    @State private var confirmsSwap = false
    @State private var failure: String?
    @State private var isWorking = false

    var body: some View {
        ScreenBackground {
            ScrollView {
                VStack(spacing: Spacing.l) {
                    if launch.library.isDemo {
                        demoCard
                    } else {
                        backupCard
                        restoreCard
                        spreadsheetCard
                        demoCard
                    }
                }
                .padding(Spacing.l)
            }
            .disabled(isWorking)
            if isWorking { ProgressView().controlSize(.large) }
        }
        .navigationTitle("Backup and data")
        .navigationBarTitleDisplayMode(.inline)
        .fileExporter(
            isPresented: Binding(get: { export != nil }, set: { if !$0 { export = nil } }),
            document: export?.document, contentType: export?.type ?? .json, defaultFilename: export?.name
        ) { result in
            switch result {
            // Only a file that was really saved counts as a backup.
            case .success: if export?.isBackup ?? true { launch.markBackedUp() }
            case .failure(let error): failure = error.localizedDescription
            }
        }
        .fileImporter(isPresented: $isImporting, allowedContentTypes: [.json]) { result in
            attempt {
                let url = try result.get()
                let isScoped = url.startAccessingSecurityScopedResource()
                defer { if isScoped { url.stopAccessingSecurityScopedResource() } }
                let data = try Data(contentsOf: url)
                candidate = Candidate(data: data, file: try BackupService.decode(data))
            }
        }
        .confirmationDialog(
            "Replace your records with this backup?", isPresented: Binding(get: { candidate != nil }, set: { if !$0 { candidate = nil } }),
            titleVisibility: .visible, presenting: candidate
        ) { candidate in
            Button("Restore this backup", role: .destructive) { work { try launch.restore(candidate.data) } }
        } message: { candidate in
            let file = candidate.file
            Text(
                "Made \(DisplayFormat.date(file.createdAt)): \(file.count("Material")) materials, \(file.count("Project")) projects, "
                    + "\(file.count("Quote")) quotes, \(file.count("RevenueRecord")) payments. "
                    + "The records you have now are kept, so you can go back."
            )
        }
        .confirmationDialog("Go back to your earlier records?", isPresented: $confirmsSwap, titleVisibility: .visible) {
            Button("Go back") { work { try launch.swapWithPrevious() } }
        } message: {
            Text("This shows the records from before the last restore. You can switch again at any time.")
        }
        .failureAlert("That did not work", message: $failure)
    }

    private var backupCard: some View {
        CardView {
            SectionTitle(text: "Backup")
            DetailRow(label: "Last backup", value: launch.lastBackup.map(DisplayFormat.date) ?? "Never")
            Text("Saves everything, including photos, to one file. Keep it somewhere other than this iPhone, such as iCloud Drive. Anyone with the file can read it.")
                .font(.footnote).foregroundStyle(Palette.textSecondary)
            Button("Back up now") {
                attempt {
                    let file = try BackupService.makeFile(from: context)
                    export = Export(
                        document: ExportDocument(data: try BackupService.encode(file)), type: .json,
                        name: "Filament IQ backup \(stamp)", isBackup: true
                    )
                }
            }
            .buttonStyle(PrimaryButtonStyle()).accessibilityIdentifier("backup.now")
        }
    }

    private var restoreCard: some View {
        CardView {
            SectionTitle(text: "Restore")
            Text("Replaces what you see with a backup file. Your current records are kept aside in case you want them back.")
                .font(.footnote).foregroundStyle(Palette.textSecondary)
            Button("Choose a backup file") { isImporting = true }.buttonStyle(SecondaryButtonStyle())
            if launch.library.previous != nil {
                Button("Go back to earlier records") { confirmsSwap = true }
                    .buttonStyle(SecondaryButtonStyle())
            }
        }
    }

    private var spreadsheetCard: some View {
        CardView {
            SectionTitle(text: "Spreadsheet")
            Text("Payments, expenses, material purchases and maintenance as a CSV file, for a spreadsheet or your accountant.")
                .font(.footnote).foregroundStyle(Palette.textSecondary)
            Button("Export transactions") {
                attempt {
                    let text = TransactionExport.csv(
                        payments: try context.fetch(FetchDescriptor<RevenueRecord>()), expenses: try context.fetch(FetchDescriptor<Expense>()),
                        purchases: try context.fetch(FetchDescriptor<MaterialPurchase>()), maintenance: try context.fetch(FetchDescriptor<PrinterMaintenance>())
                    )
                    // The mark at the start tells Excel that the text is UTF-8.
                    export = Export(
                        document: ExportDocument(data: Data([0xEF, 0xBB, 0xBF]) + Data(text.utf8)), type: .commaSeparatedText,
                        name: "Filament IQ transactions \(stamp)", isBackup: false
                    )
                }
            }
            .buttonStyle(SecondaryButtonStyle())
        }
    }

    private var demoCard: some View {
        CardView {
            SectionTitle(text: "Sample data")
            if launch.library.isDemo {
                Text("You are looking at made-up records. Your own records are safe and unchanged. Anything you add here is deleted when you leave.")
                    .font(.subheadline).foregroundStyle(Palette.textSecondary)
                Button("Leave sample data") { work { try launch.endDemo() } }
                    .buttonStyle(PrimaryButtonStyle()).accessibilityIdentifier("demo.end")
            } else {
                Text("Look around with made-up records. They are kept completely apart from yours.")
                    .font(.footnote).foregroundStyle(Palette.textSecondary)
                Button("Try sample data") { work { try launch.startDemo() } }
                    .buttonStyle(SecondaryButtonStyle()).accessibilityIdentifier("demo.start")
            }
        }
    }

    private var stamp: String { Date.now.formatted(Date.ISO8601FormatStyle(timeZone: .current).year().month().day()) }

    private func attempt(_ action: () throws -> Void) {
        do { try action() } catch { failure = error.localizedDescription }
    }

    /// Lets the progress indicator appear before slower work starts.
    private func work(_ action: @escaping () throws -> Void) {
        isWorking = true
        Task {
            try? await Task.sleep(for: .milliseconds(50))
            attempt(action)
            isWorking = false
        }
    }
}
