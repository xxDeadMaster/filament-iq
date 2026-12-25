import FilamentIQCore
import Foundation
import Security

/// The kinds of printers the app can talk to over the local network.
enum PrinterSystem: String, Codable, CaseIterable, Identifiable {
    case bambu, klipper, octoPrint, prusa, elegoo
    var id: Self { self }

    var title: String {
        switch self {
        case .bambu: "Bambu Lab"
        case .klipper: "Klipper"
        case .octoPrint: "OctoPrint"
        case .prusa: "Prusa"
        case .elegoo: "Elegoo"
        }
    }

    var detail: String {
        switch self {
        case .bambu: "X1, P1, P2, A1 and H2 series"
        case .klipper: "Creality K1, Sovol, Voron, Qidi and others with Moonraker"
        case .octoPrint: "Any printer with an OctoPrint computer"
        case .prusa: "MK4, MK3.9, MINI, XL and CORE One with PrusaLink"
        case .elegoo: "Centauri Carbon, Saturn 4, Mars 5 and newer"
        }
    }

    /// Nothing when the printer asks for no code.
    var secretName: String? {
        switch self {
        case .bambu: "Access code"
        case .octoPrint: "API key"
        case .prusa: "Password"
        case .klipper, .elegoo: nil
        }
    }

    var secretHelp: String {
        switch self {
        case .bambu: "On the printer's screen: Settings, then WLAN or Network. It is shown as Access Code. Some models need LAN Only mode to be turned on."
        case .octoPrint: "In OctoPrint: Settings, then Application Keys or API."
        case .prusa: "On the printer's screen: Settings, then Network, then PrusaLink."
        case .klipper, .elegoo: ""
        }
    }

    var defaultPort: Int {
        switch self {
        case .bambu: 8883
        case .klipper: 7125
        case .octoPrint, .prusa: 80
        case .elegoo: 3030
        }
    }
}

struct PrinterConnection: Codable, Equatable, Sendable {
    var system: PrinterSystem
    /// An address in the local network, such as 192.168.1.50 or mk4.local.
    var host: String
    var port: Int
    var secret = ""
    /// Bambu printers name themselves by it. It is learned at the first connection.
    var serial = ""

    init(system: PrinterSystem, host: String, port: Int? = nil, secret: String = "", serial: String = "") {
        self.system = system
        self.host = host
        self.port = port ?? system.defaultPort
        self.secret = secret
        self.serial = serial
    }

    /// Accepts what people paste: "http://192.168.1.50:5000/" as well as "192.168.1.50".
    static func address(_ text: String) -> (host: String, port: Int?)? {
        let trimmed = text.trimmed
        guard !trimmed.isEmpty, let parts = URLComponents(string: trimmed.contains("://") ? trimmed : "http://\(trimmed)"),
              let host = parts.host, !host.isEmpty, !host.contains(" ") else { return nil }
        return (host, parts.port)
    }

    /// Only the own network is allowed, so that a code is never sent across the internet.
    static func isLocal(_ host: String) -> Bool {
        let name = host.lowercased()
        if name.hasSuffix(".local") || !name.contains(".") { return true }
        let parts = name.split(separator: ".").compactMap { UInt8($0) }
        guard parts.count == 4, name.split(separator: ".").count == 4 else { return false }
        return parts[0] == 10 || parts[0] == 127 || (parts[0] == 192 && parts[1] == 168) || (parts[0] == 172 && (16...31).contains(parts[1]))
            || (parts[0] == 169 && parts[1] == 254)
    }
}

/// Keeps connections in the iPhone's keychain, because they hold access codes. They are not part of backups.
/// Some ways of signing an app leave it without a keychain. Then a protected file inside the app is used.
enum ConnectionStore {
    private static let service = "com.xxdeadmaster.filamentiq.printers"

    private static func query(_ id: UUID) -> [CFString: Any] {
        [kSecClass: kSecClassGenericPassword, kSecAttrService: service, kSecAttrAccount: id.uuidString]
    }

    static func load(_ id: UUID) -> PrinterConnection? {
        var request = query(id)
        request[kSecReturnData] = true
        var result: CFTypeRef?
        guard SecItemCopyMatching(request as CFDictionary, &result) == errSecSuccess, let data = result as? Data else {
            return (try? Data(contentsOf: file(id))).flatMap { try? JSONDecoder().decode(PrinterConnection.self, from: $0) }
        }
        return try? JSONDecoder().decode(PrinterConnection.self, from: data)
    }

    static func save(_ connection: PrinterConnection, for id: UUID) throws {
        let data = try JSONEncoder().encode(connection)
        SecItemDelete(query(id) as CFDictionary)
        var item = query(id)
        item[kSecValueData] = data
        item[kSecAttrAccessible] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        let status = SecItemAdd(item as CFDictionary, nil)
        if status == errSecMissingEntitlement {
            var url = file(id)
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try data.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
            var values = URLResourceValues()
            values.isExcludedFromBackup = true
            try url.setResourceValues(values)
            return
        }
        guard status == errSecSuccess else { throw PrinterLinkError.other("The connection could not be saved on this iPhone (code \(status)).") }
    }

    static func remove(_ id: UUID) {
        SecItemDelete(query(id) as CFDictionary)
        try? FileManager.default.removeItem(at: file(id))
    }

    private static func file(_ id: UUID) -> URL {
        URL.applicationSupportDirectory.appending(path: "Printer connections/\(id.uuidString).json")
    }
}

enum PrinterLinkError: LocalizedError, Equatable {
    case unreachable, wrongCode, notThisSystem, wrongPrinter, other(String)

    var errorDescription: String? {
        switch self {
        case .unreachable: "The printer did not answer. Check that it is on, that the iPhone uses the same Wi-Fi, and that Filament IQ may use the local network in the iPhone's Settings."
        case .wrongCode: "The printer did not accept the code."
        case .notThisSystem: "Something answered, but not in the way this kind of printer does. Check the address and the kind."
        case .wrongPrinter: "Another printer now has this address. Connect it again."
        case .other(let text): text
        }
    }
}
