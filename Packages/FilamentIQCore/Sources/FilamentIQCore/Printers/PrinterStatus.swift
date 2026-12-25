import Foundation

/// What a connected printer says about itself, the same for every brand.
public struct PrinterStatus: Equatable, Sendable {
    public enum State: String, Sendable { case idle, preparing, printing, paused, finished, failed, unknown }

    public var state = State.unknown
    public var fileName = ""
    /// From 0 to 1.
    public var progress: Double?
    public var secondsLeft: Int?
    public var secondsPrinted: Int?
    public var layer: Int?
    public var layers: Int?
    public var nozzle: Double?
    public var bed: Double?
    /// What the slicer says the print needs.
    public var plannedGrams: Decimal?

    public init(state: State = .unknown) { self.state = state }

    public var isActive: Bool { [.preparing, .printing, .paused].contains(state) }

    /// The name without its folder and file ending.
    public var title: String {
        var name = fileName.split(separator: "/").last.map(String.init) ?? fileName
        for ending in [".gcode.3mf", ".gcode", ".3mf", ".bgcode", ".goo", ".ctb"] where name.lowercased().hasSuffix(ending) {
            name = String(name.dropLast(ending.count))
            break
        }
        return name
    }
}

/// Reads the answers of the different printer systems. Missing values stay empty.
public enum PrinterReport {
    typealias Object = [String: Any]

    static func object(_ data: Data) -> Object? { (try? JSONSerialization.jsonObject(with: data)) as? Object }

    static func number(_ value: Any?) -> Double? {
        switch value {
        case let value as NSNumber: value.doubleValue
        case let value as String: Double(value)
        default: nil
        }
    }

    private static func whole(_ value: Any?) -> Int? {
        number(value).flatMap { $0.isFinite && abs($0) < 1e12 ? Int($0) : nil }
    }

    private static func part(_ value: Double?) -> Double? { value.map { min(max($0, 0), 1) } }

    // MARK: Klipper, through Moonraker

    public static func moonraker(_ data: Data) -> PrinterStatus? {
        guard let status = (object(data)?["result"] as? Object)?["status"] as? Object, let stats = status["print_stats"] as? Object else { return nil }
        var result = PrinterStatus()
        result.state = switch stats["state"] as? String {
        case "printing": .printing
        case "paused": .paused
        case "complete": .finished
        case "error", "cancelled": .failed
        case "standby": .idle
        default: .unknown
        }
        result.fileName = stats["filename"] as? String ?? ""
        result.secondsPrinted = whole(stats["print_duration"])
        result.progress = part(number((status["virtual_sdcard"] as? Object)?["progress"]) ?? number((status["display_status"] as? Object)?["progress"]))
        let info = stats["info"] as? Object
        result.layer = whole(info?["current_layer"])
        result.layers = whole(info?["total_layer"])
        result.nozzle = number((status["extruder"] as? Object)?["temperature"])
        result.bed = number((status["heater_bed"] as? Object)?["temperature"])
        if result.isActive { result.secondsLeft = timeLeft(printed: result.secondsPrinted, progress: result.progress) }
        return result
    }

    /// Adds what the slicer wrote into the file, which predicts better than the progress alone.
    public static func moonrakerFile(_ data: Data, into status: inout PrinterStatus) {
        guard let file = object(data)?["result"] as? Object else { return }
        if let total = number(file["estimated_time"]), total > 0, status.isActive {
            let left = total - Double(status.secondsPrinted ?? 0)
            if left > 0 { status.secondsLeft = Int(left) }
        }
        if let grams = number(file["filament_weight_total"]), grams > 0 { status.plannedGrams = Decimal(grams).rounded(toPlaces: 2) }
    }

    /// Too early in a print the progress says nothing about the time.
    static func timeLeft(printed: Int?, progress: Double?) -> Int? {
        guard let printed, let progress, progress > 0.03, progress <= 1 else { return nil }
        return Int(Double(printed) / progress) - printed
    }

    // MARK: OctoPrint

    public static func octoPrint(_ data: Data) -> PrinterStatus? {
        guard let root = object(data), let text = root["state"] as? String else { return nil }
        var result = PrinterStatus()
        let progress = root["progress"] as? Object
        result.progress = part(number(progress?["completion"]).map { $0 / 100 })
        let state = text.lowercased()
        result.state = if state.hasPrefix("printing") { .printing }
            else if state.hasPrefix("paus") { .paused }
            else if state.hasPrefix("error") || state.hasPrefix("cancel") { .failed }
            else if state.hasPrefix("operational") { result.progress == 1 ? .finished : .idle }
            else { .unknown }
        let job = root["job"] as? Object
        result.fileName = (job?["file"] as? Object)?["name"] as? String ?? ""
        result.secondsPrinted = whole(progress?["printTime"])
        if result.isActive { result.secondsLeft = whole(progress?["printTimeLeft"]) }
        return result
    }

    // MARK: Prusa

    public static func prusaLink(_ data: Data) -> PrinterStatus? {
        guard let root = object(data), let printer = root["printer"] as? Object, let state = printer["state"] as? String else { return nil }
        var result = PrinterStatus()
        result.state = switch state.uppercased() {
        case "PRINTING": .printing
        case "PAUSED", "ATTENTION": .paused
        case "FINISHED": .finished
        case "STOPPED", "ERROR": .failed
        case "BUSY": .preparing
        case "IDLE", "READY": .idle
        default: .unknown
        }
        let job = root["job"] as? Object
        result.progress = part(number(job?["progress"]).map { $0 / 100 })
        result.secondsPrinted = whole(job?["time_printing"])
        if result.isActive { result.secondsLeft = whole(job?["time_remaining"]) }
        result.nozzle = number(printer["temp_nozzle"])
        result.bed = number(printer["temp_bed"])
        return result
    }

    public static func prusaFileName(_ data: Data) -> String? {
        let file = object(data)?["file"] as? Object
        return file?["display_name"] as? String ?? file?["name"] as? String
    }

    // MARK: Bambu Lab

    /// Bambu printers send only what changed, so each report is added to the last known status.
    public static func bambu(_ data: Data, into status: inout PrinterStatus) -> Bool {
        guard let print = object(data)?["print"] as? Object else { return false }
        if let state = print["gcode_state"] as? String {
            status.state = switch state {
            case "RUNNING": .printing
            case "PAUSE": .paused
            case "PREPARE", "SLICING": .preparing
            case "FINISH": .finished
            case "FAILED": .failed
            case "IDLE": .idle
            default: .unknown
            }
        }
        if let name = print["subtask_name"] as? String { status.fileName = name }
        if let percent = number(print["mc_percent"]) { status.progress = part(percent / 100) }
        if let minutes = whole(print["mc_remaining_time"]) { status.secondsLeft = minutes * 60 }
        if let layer = whole(print["layer_num"]) { status.layer = layer }
        if let layers = whole(print["total_layer_num"]) { status.layers = layers }
        if let nozzle = number(print["nozzle_temper"]) { status.nozzle = nozzle }
        if let bed = number(print["bed_temper"]) { status.bed = bed }
        if !status.isActive { status.secondsLeft = nil }
        return true
    }

    /// The first part of a serial number names the model.
    public static func bambuModel(serial: String) -> String {
        let models = [
            "00M": "X1 Carbon", "00W": "X1", "03W": "X1E", "01S": "P1P", "01P": "P1S", "039": "A1", "030": "A1 mini", "094": "H2D", "22E": "P2S"
        ]
        return models[String(serial.prefix(3)).uppercased()] ?? "Bambu Lab printer"
    }

    // MARK: Elegoo, SDCP version 3

    public static func elegoo(_ data: Data) -> PrinterStatus? {
        guard let root = object(data) else { return nil }
        // The network search nests the status one level deeper than the live connection.
        let nested = root["Data"] as? Object
        guard let status = root["Status"] as? Object ?? nested?["Status"] as? Object, let info = status["PrintInfo"] as? Object else { return nil }
        let current = (status["CurrentStatus"] as? [Any])?.compactMap(whole) ?? [whole(status["CurrentStatus"])].compactMap { $0 }
        var result = PrinterStatus()
        let step = whole(info["Status"]) ?? 0
        result.state = switch step {
        case 5, 6: .paused
        case 7, 8: .failed
        case 9: .finished
        default: current.contains(1) ? .printing : .idle
        }
        result.fileName = info["Filename"] as? String ?? ""
        result.layer = whole(info["CurrentLayer"])
        result.layers = whole(info["TotalLayer"])
        // Resin printers count milliseconds and the Centauri counts seconds. No print is planned for 11 days.
        let total = number(info["TotalTicks"]) ?? 0, done = number(info["CurrentTicks"]) ?? 0
        let unit = total > 1_000_000 ? 1000.0 : 1
        if total > 0 {
            result.secondsPrinted = Int(done / unit)
            if result.isActive { result.secondsLeft = max(0, Int((total - done) / unit)) }
        }
        result.progress = part(number(info["Progress"]).map { $0 / 100 } ?? (total > 0 ? done / total : nil))
        result.nozzle = number(status["TempOfNozzle"])
        result.bed = number(status["TempOfHotbed"])
        return result
    }

    /// The board number and name from the answer to a network search.
    public static func elegooIdentity(_ data: Data) -> (board: String, name: String)? {
        guard let details = object(data)?["Data"] as? Object else { return nil }
        let attributes = details["Attributes"] as? Object ?? details
        guard let board = attributes["MainboardID"] as? String, !board.isEmpty else { return nil }
        return (board, attributes["MachineName"] as? String ?? attributes["Name"] as? String ?? "Elegoo printer")
    }
}
