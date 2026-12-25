import FilamentIQCore
import Foundation
import Network
import PDFKit
import SwiftData
import Testing
@testable import FilamentIQ

/// A pretend printer on this device. It answers each message with the given bytes.
private final class PretendPrinter: @unchecked Sendable {
    let port: Int
    private let listener: NWListener
    private let lock = NSLock()
    private var heard = Data()

    init(_ answer: @escaping @Sendable (Data) -> Data?) async throws {
        let listener = try NWListener(using: .tcp, on: .any)
        self.listener = listener
        let queue = DispatchQueue(label: "pretend.printer")
        let (ports, feed) = AsyncStream<Int>.makeStream()
        listener.stateUpdateHandler = { if case .ready = $0 { feed.yield(Int(listener.port?.rawValue ?? 0)) } }
        let box = Handler()
        listener.newConnectionHandler = { connection in
            connection.start(queue: queue)
            box.read?(connection)
        }
        listener.start(queue: queue)
        var first = 0
        for await value in ports { first = value; break }
        port = first
        box.read = { [weak self] connection in self?.read(connection, answer) }
    }

    private final class Handler: @unchecked Sendable { var read: ((NWConnection) -> Void)? }

    deinit { listener.cancel() }

    var log: Data { lock.withLock { heard } }

    private func read(_ connection: NWConnection, _ answer: @escaping @Sendable (Data) -> Data?) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 65_536) { [weak self] data, _, isDone, error in
            guard let self, let data, !data.isEmpty else { return }
            lock.withLock { heard.append(data) }
            if let reply = answer(data) { connection.send(content: reply, completion: .idempotent) }
            if !isDone && error == nil { read(connection, answer) }
        }
    }
}

private func web(_ body: String, status: String = "200 OK") -> Data {
    Data("HTTP/1.1 \(status)\r\nContent-Type: application/json\r\nContent-Length: \(body.utf8.count)\r\nConnection: close\r\n\r\n\(body)".utf8)
}

@Suite struct PrinterLinkTests {
    @Test func asksKlipperAndPrusa() async throws {
        let klipper = try await PretendPrinter { request in
            String(decoding: request, as: UTF8.self).contains("/server/files/metadata")
                ? web(#"{"result":{"estimated_time":7200,"filament_weight_total":50}}"#)
                : web(#"{"result":{"status":{"print_stats":{"state":"printing","filename":"Vase & lid.gcode","print_duration":3600},"virtual_sdcard":{"progress":0.5}}}}"#)
        }
        let status = try await PrinterLink(connection: PrinterConnection(system: .klipper, host: "127.0.0.1", port: klipper.port)).firstStatus()
        #expect(status.state == .printing && status.title == "Vase & lid" && status.secondsLeft == 3600)
        #expect(String(decoding: klipper.log, as: UTF8.self).contains("Vase%20%26%20lid.gcode"), "A name with signs must arrive whole")

        let prusa = try await PretendPrinter { request in
            let text = String(decoding: request, as: UTF8.self)
            guard text.lowercased().contains("x-api-key: secret") else { return web("{}", status: "401 Unauthorized") }
            return text.contains("/api/v1/job") ? web(#"{"file":{"display_name":"Bracket.gcode"}}"#)
                : web(#"{"job":{"progress":10,"time_remaining":600,"time_printing":60},"printer":{"state":"PRINTING"}}"#)
        }
        let right = try await PrinterLink(connection: PrinterConnection(system: .prusa, host: "127.0.0.1", port: prusa.port, secret: "secret")).firstStatus()
        #expect(right.title == "Bracket" && right.secondsLeft == 600)
        await #expect(throws: PrinterLinkError.wrongCode) {
            try await PrinterLink(connection: PrinterConnection(system: .prusa, host: "127.0.0.1", port: prusa.port, secret: "wrong")).firstStatus()
        }
        let page = try await PretendPrinter { _ in web("<html>") }
        await #expect(throws: PrinterLinkError.notThisSystem) {
            try await PrinterLink(connection: PrinterConnection(system: .octoPrint, host: "127.0.0.1", port: page.port)).firstStatus()
        }
    }

    @Test func listensToBambu() async throws {
        let printer = try await PretendPrinter { message in
            switch message.first.map({ $0 >> 4 }) {
            // The answer to a login says yes or no.
            case 1: Data([0x20, 2, 0, message.range(of: Data("12345678".utf8)) == nil ? 5 : 0])
            // A subscription and the request for everything may arrive together.
            case 8: Data([0x90, 3, 0, 1, 0])
                + MQTTMessage.publish(#"{"print":{"gcode_state":"RUNNING","mc_percent":25,"mc_remaining_time":90,"subtask_name":"Dragon"}}"#, to: "device/01P00A000000001/report")
            default: nil
            }
        }
        var connection = PrinterConnection(system: .bambu, host: "127.0.0.1", port: printer.port, secret: "12345678", serial: "01P00A000000001")
        let status = try await PrinterLink(connection: connection, usesTLS: false).firstStatus()
        #expect(status.state == .printing && status.title == "Dragon" && status.secondsLeft == 5400)
        #expect(printer.log.range(of: Data("device/01P00A000000001/report".utf8)) != nil)
        connection.secret = "87654321"
        await #expect(throws: PrinterLinkError.wrongCode) { try await PrinterLink(connection: connection, usesTLS: false).firstStatus() }
    }

    @Test func givesUpWhenNobodyAnswers() async throws {
        await #expect(throws: PrinterLinkError.unreachable) {
            try await PrinterLink(connection: PrinterConnection(system: .klipper, host: "127.0.0.1", port: 1)).firstStatus(timeout: .seconds(5))
        }
        let silent = try await PretendPrinter { _ in nil }
        await #expect(throws: PrinterLinkError.unreachable) {
            try await PrinterLink(connection: PrinterConnection(system: .bambu, host: "127.0.0.1", port: silent.port, secret: "x", serial: "y"), usesTLS: false)
                .firstStatus(timeout: .seconds(2))
        }
    }

    @Test func acceptsOnlyLocalAddresses() async throws {
        #expect(PrinterConnection.address("http://192.168.1.50:5000/")?.port == 5000)
        #expect(PrinterConnection.address(" 192.168.1.50 ")?.host == "192.168.1.50")
        #expect(PrinterConnection.address("") == nil)
        for host in ["192.168.1.5", "10.0.0.2", "172.20.1.1", "mk4.local", "octopi"] { #expect(PrinterConnection.isLocal(host), "\(host)") }
        for host in ["8.8.8.8", "172.32.0.1", "example.com", "192.168.1", "192.168.1.300"] { #expect(!PrinterConnection.isLocal(host), "\(host)") }
        await #expect(throws: PrinterLinkError.self) {
            try await PrinterLink(connection: PrinterConnection(system: .klipper, host: "example.com")).firstStatus()
        }
    }
}

@MainActor
@Suite(.serialized) struct PrinterMonitorTests {
    @Test func keepsASteadyClock() throws {
        let id = UUID(), monitor = PrinterMonitor(), now = Date.now
        defer { monitor.disconnect(id) }
        var status = PrinterStatus(state: .printing)
        status.secondsLeft = 3600
        status.secondsPrinted = 600
        // Port 1 never answers, so only the values below count.
        try monitor.connect(PrinterConnection(system: .klipper, host: "127.0.0.1", port: 1, secret: "code"), to: id, name: "Test", status: status)
        monitor.update(id, status, now: now)
        #expect(ConnectionStore.load(id)?.secret == "code")
        let first = try #require(monitor.live[id]?.ends)
        #expect(abs(first.timeIntervalSince(now) - 3600) < 46)
        status.secondsLeft = 3600 - 10
        monitor.update(id, status, now: now.addingTimeInterval(20))
        #expect(monitor.live[id]?.ends == first, "A few seconds more or less must not move the clock")
        status.secondsLeft = 7200
        monitor.update(id, status, now: now)
        #expect(monitor.live[id]?.ends != first)
        status.state = .finished
        monitor.update(id, status, now: now)
        #expect(monitor.live[id]?.ends == nil)
        monitor.markRecorded(id)
        #expect(monitor.recorded.contains(id))
        monitor.disconnect(id)
        #expect(ConnectionStore.load(id) == nil && monitor.live[id] == nil)
    }

    @Test func timersSurviveARestart() throws {
        let id = UUID(), monitor = PrinterMonitor()
        monitor.startTimer(id, name: "Resin", title: "Knight", seconds: 3600)
        let again = PrinterMonitor()
        again.start([(id, "Resin")])
        let live = try #require(again.live[id])
        #expect(live.isTimer && live.status.title == "Knight")
        #expect(try #require(live.progress(now: live.started!.addingTimeInterval(1800))) == 0.5)
        again.cancelTimer(id)
        #expect(again.live[id] == nil)
        let last = PrinterMonitor()
        last.start([(id, "Resin")])
        #expect(last.live[id] == nil)
    }
}

@MainActor
@Suite struct SlicedImportTests {
    private func file(_ name: String, _ data: Data) throws -> URL {
        let folder = URL.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appending(path: name)
        try data.write(to: url)
        return url
    }

    @Test func readsLargeGcodeAndFillsTheForms() throws {
        let us = Locale(identifier: "en_US")
        let moves = String(repeating: "G1 X10 Y10 E1\n", count: 150_000)
        let facts = "; filament used [g] = 12.345, 3\n; estimated printing time (normal mode) = 1h 30m 0s\n; filament_type = PLA;PETG\n"
        let sliced = try SlicedFileReader.read(try file("Vase.gcode", Data((moves + facts).utf8)))
        #expect(sliced.seconds == 5400)
        var draft = CalculatorDraft(technology: .fdm, business: BusinessContext(), locale: us)
        draft.basis = .perPiece
        sliced.apply(to: &draft, name: "Vase", locale: us)
        #expect(draft.name == "Vase" && draft.basis == .wholeJob && draft.numbers[.printingHours] == "1.5")
        #expect(draft.materials.map(\.name) == ["PLA", "PETG"] && draft.materials[1].amount == "3")
        #expect(throws: SlicedFileReader.Problem.self) { try SlicedFileReader.read(try file("Empty.gcode", Data("G28".utf8))) }
        #expect(throws: SlicedFileReader.Problem.self) { try SlicedFileReader.read(try file("Fake.3mf", Data("no".utf8))) }
    }

    @Test func readsASlicedArchive() throws {
        // Made by Python's zipfile, compressed like the files of Bambu Studio.
        let archive = try #require(Data(base64Encoded: "UEsDBBQAAAAAAAAAIQDPyHlWCAAAAAgAAAAQAAAAM0QvM2Rtb2RlbC5tb2RlbDxtb2RlbC8+UEsDBBQAAAAIAAAAIQDrZk0yhwAAAAUBAAAaAAAATWV0YWRhdGEvc2xpY2VfaW5mby5jb25maWeNj00KwjAQha8S5gBN4h8ukoJ7F95AhmZaBpO06FTs7SUQBKULlw++x/ee68bc89C6KaJQ6xIJBhRUN1o8cA70AvXEOJMHC/oXmO4UuBMe84faHowpYM8RE2VRHEpVyTKRh8v5BGp+ULgmD7vG1jB4sJtmX3q6LlkdtOKzx/98RWG+FbqefwNQSwECFAMUAAAAAAAAACEAz8h5VggAAAAIAAAAEAAAAAAAAAAAAAAAgAEAAAAAM0QvM2Rtb2RlbC5tb2RlbFBLAQIUAxQAAAAIAAAAIQDrZk0yhwAAAAUBAAAaAAAAAAAAAAAAAACAATYAAABNZXRhZGF0YS9zbGljZV9pbmZvLmNvbmZpZ1BLBQYAAAAAAgACAIYAAAD1AAAAAAA="))
        let sliced = try SlicedFileReader.read(try file("Dragon.gcode.3mf", archive))
        #expect(sliced.seconds == 5400 && sliced.totalGrams == 23)
    }

    @Test func theReportFitsOnePage() throws {
        let container = try AppDatabase.makeContainer(at: .inMemory)
        let context = container.mainContext
        try DemoData.fill(context)
        let records = ReportRecords(
            materials: try context.fetch(FetchDescriptor()), printers: try context.fetch(FetchDescriptor()), projects: try context.fetch(FetchDescriptor()),
            quotes: try context.fetch(FetchDescriptor()), runs: try context.fetch(FetchDescriptor()), revenue: try context.fetch(FetchDescriptor()),
            expenses: try context.fetch(FetchDescriptor())
        )
        let year = try #require(ReportPeriod.year.interval(containing: .now))
        let report = AnalyticsReport(records, interval: year, currencyCode: "USD")
        let before = PeriodComparison(records, before: year, period: .year, currencyCode: "USD")
        var business = BusinessContext()
        business.currencyCode = "USD"
        let document = ReportDocument(report, before: before, beforeName: "last year", records: records, settings: nil, period: "2026", business: business)
        #expect(!document.sellers.isEmpty && document.sellers.count <= 6 && document.costs.count <= 7)
        #expect(document.costs.first { $0.name == "Material in prints" } != nil)
        let data = ReportPDF.data(for: document, pageSize: CGSize(width: 612, height: 792))
        let pdf = try #require(PDFDocument(data: data))
        #expect(pdf.pageCount == 1)
        let text = try #require(pdf.string)
        for word in ["Best sellers", "Where the money went", DisplayFormat.money(minor: report.profitMinor, currencyCode: "USD")] {
            #expect(text.contains(word), "\(word)")
        }
        Attachment.record([UInt8](data), named: "report.pdf")
    }
}
