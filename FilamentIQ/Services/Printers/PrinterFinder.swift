import FilamentIQCore
import Foundation
import Network

struct FoundPrinter: Identifiable, Equatable, Sendable {
    let connection: PrinterConnection
    let name: String
    let model: String
    var id: String { "\(connection.host):\(connection.port)" }
}

/// Looks for printers in the iPhone's own Wi-Fi network, by asking each address whether it is one.
enum PrinterFinder {
    /// The first three parts of the iPhone's address, such as "192.168.1.".
    static func network() -> String? {
        var list: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&list) == 0 else { return nil }
        defer { freeifaddrs(list) }
        var next = list
        while let item = next {
            defer { next = item.pointee.ifa_next }
            guard let address = item.pointee.ifa_addr, address.pointee.sa_family == UInt8(AF_INET), String(cString: item.pointee.ifa_name) == "en0" else { continue }
            var text = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            guard getnameinfo(address, socklen_t(address.pointee.sa_len), &text, socklen_t(text.count), nil, 0, NI_NUMERICHOST) == 0 else { continue }
            let host = String(decoding: text.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self)
            guard PrinterConnection.isLocal(host), let dot = host.lastIndex(of: ".") else { continue }
            return String(host[...dot])
        }
        return nil
    }

    static func search(network: String, progress: @escaping @MainActor @Sendable (Double) -> Void, found: @escaping @MainActor @Sendable (FoundPrinter) -> Void) async {
        await withTaskGroup(of: Void.self) { group in
            var asked = 0
            for number in 1...254 {
                // A phone should not open hundreds of connections at once.
                if number > 40 { await group.next() }
                if Task.isCancelled { break }
                group.addTask {
                    if let printer = await identify(host: "\(network)\(number)") { await found(printer) }
                }
                asked += 1
                await progress(Double(asked) / 254)
            }
        }
        await progress(1)
    }

    /// Works out what kind of printer has this address, if any.
    static func identify(host: String) async -> FoundPrinter? {
        async let bambu = isOpen(host, 8883)
        async let klipper = isOpen(host, 7125)
        async let elegoo = isOpen(host, 3030)
        async let web = isOpen(host, 80)
        async let octo = isOpen(host, 5000)
        let open = await (bambu: bambu, klipper: klipper, elegoo: elegoo, web: web, octo: octo)
        if open.bambu, let serial = await PrinterLink.bambuSerial(host: host), serial.count >= 10, !serial.contains(" ") {
            let model = PrinterReport.bambuModel(serial: serial)
            return FoundPrinter(connection: PrinterConnection(system: .bambu, host: host, serial: serial), name: "Bambu Lab \(model)", model: model)
        }
        if open.klipper {
            let connection = PrinterConnection(system: .klipper, host: host)
            if let (data, _) = await fetch(host, 7125, "/printer/info"), let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let info = root["result"] as? [String: Any] {
                return FoundPrinter(connection: connection, name: info["hostname"] as? String ?? "Klipper printer", model: "")
            }
        }
        if open.elegoo, let identity = await PrinterLink.elegooIdentity(host: host) {
            return FoundPrinter(connection: PrinterConnection(system: .elegoo, host: host, serial: identity.board), name: identity.name, model: identity.name)
        }
        for (isOpen, port) in [(open.web, 80), (open.octo, 5000)] where isOpen {
            guard let (data, response) = await fetch(host, port, "/api/version") else { continue }
            let text = String(decoding: data.prefix(2000), as: UTF8.self)
            let login = response.value(forHTTPHeaderField: "WWW-Authenticate") ?? ""
            if text.contains("PrusaLink") || login.contains("Printer API") {
                return FoundPrinter(connection: PrinterConnection(system: .prusa, host: host, port: port), name: "Prusa printer", model: "")
            }
            if text.contains("OctoPrint") { return octoPrint(host, port) }
            if [401, 403].contains(response.statusCode), let (page, _) = await fetch(host, port, "/login"),
               String(decoding: page.prefix(20_000), as: UTF8.self).contains("OctoPrint") { return octoPrint(host, port) }
        }
        return nil
    }

    private static func octoPrint(_ host: String, _ port: Int) -> FoundPrinter {
        FoundPrinter(connection: PrinterConnection(system: .octoPrint, host: host, port: port), name: "OctoPrint printer", model: "")
    }

    private static func isOpen(_ host: String, _ port: Int) async -> Bool {
        let wire = Wire(host: host, port: port, parameters: .tcp)
        defer { wire.close() }
        return (try? await wire.open(timeout: .milliseconds(900))) != nil
    }

    private static func fetch(_ host: String, _ port: Int, _ path: String) async -> (Data, HTTPURLResponse)? {
        guard let url = URL(string: "http://\(host):\(port)\(path)"),
              let (data, response) = try? await PrinterWeb.session.data(for: URLRequest(url: url, timeoutInterval: 3)),
              let web = response as? HTTPURLResponse else { return nil }
        return (data, web)
    }
}
