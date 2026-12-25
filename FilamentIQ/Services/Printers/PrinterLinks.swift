import FilamentIQCore
import Foundation
import Network
import Security

/// Talks to one printer and only ever asks it questions. It never starts, stops or changes a print.
struct PrinterLink: Sendable {
    let connection: PrinterConnection
    /// Tests use a printer without encryption.
    var usesTLS = true
    var pause: Duration = .seconds(8)

    /// Runs until it fails or is cancelled, and reports each new status.
    func watch(_ report: @escaping @MainActor @Sendable (PrinterStatus) -> Void) async throws {
        guard PrinterConnection.isLocal(connection.host) else { throw PrinterLinkError.other("Use an address in your own network, such as 192.168.1.50.") }
        switch connection.system {
        case .bambu: try await watchBambu(report)
        case .elegoo: try await watchElegoo(report)
        case .klipper, .octoPrint, .prusa:
            while true {
                await report(try await ask())
                try await Task.sleep(for: pause)
            }
        }
    }

    /// One answer, to check a new connection.
    func firstStatus(timeout: Duration = .seconds(12)) async throws -> PrinterStatus {
        try await withThrowingTaskGroup(of: PrinterStatus.self) { group in
            group.addTask {
                let (statuses, feed) = AsyncThrowingStream<PrinterStatus, Error>.makeStream()
                let work = Task {
                    do { try await watch { feed.yield($0) } } catch { feed.finish(throwing: error) }
                }
                defer { work.cancel() }
                for try await status in statuses { return status }
                throw PrinterLinkError.unreachable
            }
            group.addTask {
                try await Task.sleep(for: timeout)
                throw PrinterLinkError.unreachable
            }
            defer { group.cancelAll() }
            guard let status = try await group.next() else { throw PrinterLinkError.unreachable }
            return status
        }
    }

    // MARK: - Printers that answer web requests

    private func ask() async throws -> PrinterStatus {
        switch connection.system {
        case .klipper:
            let data = try await get("/printer/objects/query?print_stats&virtual_sdcard&display_status&extruder&heater_bed")
            guard var status = PrinterReport.moonraker(data) else { throw PrinterLinkError.notThisSystem }
            if status.isActive, !status.fileName.isEmpty {
                var query = URLComponents()
                query.queryItems = [URLQueryItem(name: "filename", value: status.fileName)]
                // Without the file's facts the time is still estimated from the progress.
                if let file = try? await get("/server/files/metadata?" + (query.percentEncodedQuery ?? "")) {
                    PrinterReport.moonrakerFile(file, into: &status)
                }
            }
            return status
        case .octoPrint:
            guard let status = PrinterReport.octoPrint(try await get("/api/job")) else { throw PrinterLinkError.notThisSystem }
            return status
        default:
            guard var status = PrinterReport.prusaLink(try await get("/api/v1/status")) else { throw PrinterLinkError.notThisSystem }
            if status.isActive, let job = try? await get("/api/v1/job") { status.fileName = PrinterReport.prusaFileName(job) ?? "" }
            return status
        }
    }

    private func get(_ path: String) async throws -> Data {
        guard let url = URL(string: "http://\(connection.host):\(connection.port)\(path)") else { throw PrinterLinkError.unreachable }
        var request = URLRequest(url: url, timeoutInterval: 6)
        if !connection.secret.isEmpty { request.setValue(connection.secret, forHTTPHeaderField: "X-Api-Key") }
        let answer: (data: Data, response: URLResponse)
        do {
            answer = try await PrinterWeb.session.data(for: request, delegate: PrinterLogin(password: connection.secret))
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            if Task.isCancelled { throw CancellationError() }
            throw PrinterLinkError.unreachable
        }
        switch (answer.response as? HTTPURLResponse)?.statusCode ?? 0 {
        case 200, 204: return answer.data
        case 401, 403: throw PrinterLinkError.wrongCode
        // OctoPrint answers 409 while its printer is switched off.
        case 409: throw PrinterLinkError.other("The printer behind OctoPrint is switched off or not connected.")
        default: throw PrinterLinkError.notThisSystem
        }
    }

    // MARK: - Bambu Lab

    private func watchBambu(_ report: @escaping @MainActor @Sendable (PrinterStatus) -> Void) async throws {
        let identity = CertificateName()
        let wire = Wire(host: connection.host, port: connection.port, parameters: usesTLS ? identity.parameters() : .tcp)
        try await wire.open()
        defer { wire.close() }
        // The printer's certificate carries its serial number, which is also part of every topic.
        let serial = identity.name ?? connection.serial
        guard !serial.isEmpty else { throw PrinterLinkError.notThisSystem }
        if !connection.serial.isEmpty, connection.serial != serial { throw PrinterLinkError.wrongPrinter }

        try await wire.send(MQTTMessage.connect(clientID: "filamentiq-\(UUID().uuidString.prefix(8))", user: "bblp", password: connection.secret))
        var buffer = Data()
        var status = PrinterStatus()
        let ping = Task {
            while !Task.isCancelled {
                try await Task.sleep(for: .seconds(30))
                try await wire.send(MQTTMessage.ping)
            }
        }
        defer { ping.cancel() }
        while true {
            buffer.append(try await wire.receive())
            while let message = MQTTMessage.next(from: &buffer) {
                switch message {
                case .connected(let code):
                    guard code == 0 else { throw PrinterLinkError.wrongCode }
                    try await wire.send(MQTTMessage.subscribe("device/\(serial)/report"))
                    // Asks for everything once. After that the printer sends changes by itself.
                    try await wire.send(MQTTMessage.publish(#"{"pushing":{"sequence_id":"0","command":"pushall"}}"#, to: "device/\(serial)/request"))
                case .subscribed(let accepted):
                    if !accepted { throw PrinterLinkError.wrongCode }
                case .message(_, let body):
                    if PrinterReport.bambu(body, into: &status), status.state != .unknown { await report(status) }
                case .other: break
                }
            }
        }
    }

    /// Reads the serial number of a Bambu printer without logging in.
    static func bambuSerial(host: String, port: Int = 8883, timeout: Duration = .seconds(3)) async -> String? {
        let identity = CertificateName()
        let wire = Wire(host: host, port: port, parameters: identity.parameters())
        defer { wire.close() }
        guard (try? await wire.open(timeout: timeout)) != nil else { return nil }
        return identity.name
    }

    // MARK: - Elegoo

    private func watchElegoo(_ report: @escaping @MainActor @Sendable (PrinterStatus) -> Void) async throws {
        let board = await Self.elegooIdentity(host: connection.host)?.board ?? connection.serial
        guard let url = URL(string: "ws://\(connection.host):\(connection.port)/websocket") else { throw PrinterLinkError.unreachable }
        let socket = PrinterWeb.session.webSocketTask(with: url)
        socket.resume()
        defer { socket.cancel(with: .goingAway, reason: nil) }
        let asking = Task {
            while !Task.isCancelled {
                let id = UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased()
                let question: [String: Any] = [
                    "Id": id, "Topic": "sdcp/request/\(board)",
                    "Data": ["Cmd": 0, "Data": [String: String](), "RequestID": id, "MainboardID": board, "TimeStamp": Int(Date.now.timeIntervalSince1970), "From": 1]
                ]
                if let text = (try? JSONSerialization.data(withJSONObject: question)).flatMap({ String(data: $0, encoding: .utf8) }) {
                    try await socket.send(.string(text))
                }
                try await Task.sleep(for: pause)
            }
        }
        defer { asking.cancel() }
        do {
            while true {
                try Task.checkCancellation()
                let data: Data = switch try await socket.receive() {
                case .string(let text): Data(text.utf8)
                case .data(let data): data
                @unknown default: Data()
                }
                if let status = PrinterReport.elegoo(data) { await report(status) }
            }
        } catch let error as PrinterLinkError {
            throw error
        } catch {
            if Task.isCancelled { throw CancellationError() }
            throw PrinterLinkError.unreachable
        }
    }

    /// Elegoo printers introduce themselves when they are asked with this fixed word.
    static func elegooIdentity(host: String) async -> (board: String, name: String)? {
        let wire = Wire(host: host, port: 3000, parameters: .udp)
        defer { wire.close() }
        guard (try? await wire.open(timeout: .seconds(2))) != nil, (try? await wire.send(Data("M99999".utf8))) != nil else { return nil }
        // An answer can get lost, so the wait has an end.
        let stop = Task { try await Task.sleep(for: .seconds(2)); wire.close() }
        defer { stop.cancel() }
        return (try? await wire.receiveMessage()).flatMap(PrinterReport.elegooIdentity)
    }
}

enum PrinterWeb {
    /// Keeps nothing on disk.
    static let session: URLSession = {
        let settings = URLSessionConfiguration.ephemeral
        settings.waitsForConnectivity = false
        settings.allowsCellularAccess = false
        settings.timeoutIntervalForRequest = 60
        return URLSession(configuration: settings)
    }()
}

/// PrusaLink on some models asks for a user name and a password instead of a key.
private final class PrinterLogin: NSObject, URLSessionTaskDelegate {
    private let password: String

    init(password: String) { self.password = password }

    func urlSession(_ session: URLSession, task: URLSessionTask, didReceive challenge: URLAuthenticationChallenge) async
        -> (URLSession.AuthChallengeDisposition, URLCredential?) {
        guard challenge.protectionSpace.authenticationMethod == NSURLAuthenticationMethodHTTPDigest, challenge.previousFailureCount == 0,
              !password.isEmpty else { return (.performDefaultHandling, nil) }
        return (.useCredential, URLCredential(user: "maker", password: password, persistence: .none))
    }

    /// A printer has no reason to send the app, and its code, somewhere else.
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest) async
        -> URLRequest? { nil }
}

/// Printers sign their own certificates, so the usual check fails. The name inside is kept and
/// compared with the one from the first connection instead.
private final class CertificateName: @unchecked Sendable {
    private let lock = NSLock()
    private var found: String?
    var name: String? { lock.withLock { found } }

    func parameters() -> NWParameters {
        let tls = NWProtocolTLS.Options()
        sec_protocol_options_set_verify_block(tls.securityProtocolOptions, { [self] _, trust, complete in
            let chain = SecTrustCopyCertificateChain(sec_trust_copy_ref(trust).takeRetainedValue()) as? [SecCertificate]
            let subject = chain?.first.flatMap { SecCertificateCopySubjectSummary($0) as String? }
            lock.withLock { found = subject }
            complete(true)
        }, DispatchQueue(label: "printer.certificate"))
        return NWParameters(tls: tls)
    }
}

/// A plain network connection with async calls.
final class Wire: Sendable {
    private let connection: NWConnection

    init(host: String, port: Int, parameters: NWParameters) {
        parameters.prohibitedInterfaceTypes = [.cellular]
        connection = NWConnection(
            host: NWEndpoint.Host(host), port: NWEndpoint.Port(rawValue: UInt16(clamping: port)) ?? 80, using: parameters
        )
    }

    func open(timeout: Duration = .seconds(6)) async throws {
        let (states, feed) = AsyncStream<NWConnection.State>.makeStream()
        connection.stateUpdateHandler = { feed.yield($0) }
        connection.start(queue: DispatchQueue(label: "printer.wire"))
        let limit = Task { try await Task.sleep(for: timeout); connection.cancel() }
        defer { limit.cancel() }
        for await state in states {
            switch state {
            case .ready: return
            // "Waiting" means refused or no route. It could recover, but the next try comes soon anyway.
            case .failed, .cancelled, .waiting:
                connection.cancel()
                if Task.isCancelled { throw CancellationError() }
                throw PrinterLinkError.unreachable
            default: break
            }
        }
        // The stream ends early only when the surrounding task was cancelled.
        connection.cancel()
        throw CancellationError()
    }

    func close() { connection.cancel() }

    func send(_ data: Data) async throws {
        try await withCheckedThrowingContinuation { (done: CheckedContinuation<Void, Error>) in
            connection.send(content: data, completion: .contentProcessed { error in
                if error == nil { done.resume() } else { done.resume(throwing: PrinterLinkError.unreachable) }
            })
        }
    }

    func receive() async throws -> Data {
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (done: CheckedContinuation<Data, Error>) in
                connection.receive(minimumIncompleteLength: 1, maximumLength: 65_536) { data, _, _, _ in
                    if let data, !data.isEmpty { done.resume(returning: data) } else { done.resume(throwing: PrinterLinkError.unreachable) }
                }
            }
        } onCancel: { connection.cancel() }
    }

    /// For UDP, where each answer is one message.
    func receiveMessage() async throws -> Data {
        try await withCheckedThrowingContinuation { (done: CheckedContinuation<Data, Error>) in
            connection.receiveMessage { data, _, _, _ in
                if let data, !data.isEmpty { done.resume(returning: data) } else { done.resume(throwing: PrinterLinkError.unreachable) }
            }
        }
    }
}
