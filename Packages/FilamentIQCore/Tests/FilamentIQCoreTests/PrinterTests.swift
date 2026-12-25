import Foundation
import Testing
@testable import FilamentIQCore

@Suite struct PrinterReportTests {
    private func json(_ text: String) -> Data { Data(text.utf8) }

    @Test func readsKlipper() throws {
        var status = try #require(PrinterReport.moonraker(json("""
        {"result":{"eventtime":1.5,"status":{"print_stats":{"state":"printing","filename":"jobs/Vase.gcode","print_duration":1800.4,"filament_used":100.2,
        "info":{"current_layer":25,"total_layer":100}},"virtual_sdcard":{"progress":0.25},"extruder":{"temperature":210.1},"heater_bed":{"temperature":60}}}}
        """)))
        #expect(status.state == .printing && status.title == "Vase")
        #expect(status.progress == 0.25 && status.layer == 25 && status.layers == 100 && status.bed == 60)
        #expect(status.secondsLeft == 5400, "A quarter took half an hour")
        PrinterReport.moonrakerFile(json(#"{"result":{"estimated_time":6000,"filament_weight_total":45.678}}"#), into: &status)
        #expect(status.secondsLeft == 4200 && status.plannedGrams == Decimal(string: "45.68"))
        #expect(PrinterReport.moonraker(json(#"{"result":{"status":{"print_stats":{"state":"standby","info":null}}}}"#))?.state == .idle)
        #expect(PrinterReport.moonraker(json("<html>")) == nil)
        #expect(PrinterReport.timeLeft(printed: 60, progress: 0.01) == nil, "Too early to say")
    }

    @Test func readsOctoPrint() throws {
        let status = try #require(PrinterReport.octoPrint(json("""
        {"job":{"file":{"name":"part.gcode"}},"progress":{"completion":42.5,"printTime":600,"printTimeLeft":900},"state":"Printing from SD"}
        """)))
        #expect(status.state == .printing && status.progress == 0.425 && status.secondsLeft == 900)
        #expect(PrinterReport.octoPrint(json(#"{"job":{"file":{"name":null}},"progress":{"completion":null},"state":"Operational"}"#))?.state == .idle)
        #expect(PrinterReport.octoPrint(json(#"{"job":{},"progress":{"completion":100,"printTimeLeft":0},"state":"Operational"}"#))?.state == .finished)
    }

    @Test func readsPrusa() throws {
        let status = try #require(PrinterReport.prusaLink(json("""
        {"job":{"id":297,"progress":91.0,"time_remaining":600,"time_printing":7718},"printer":{"state":"PRINTING","temp_bed":60.0,"temp_nozzle":209.9}}
        """)))
        #expect(status.state == .printing && status.progress == 0.91 && status.secondsLeft == 600 && status.nozzle == 209.9)
        #expect(PrinterReport.prusaLink(json(#"{"printer":{"state":"IDLE"}}"#))?.state == .idle)
        #expect(PrinterReport.prusaFileName(json(#"{"file":{"name":"A~1.GCO","display_name":"Bracket.gcode"}}"#)) == "Bracket.gcode")
    }

    @Test func addsUpBambuReports() {
        var status = PrinterStatus()
        #expect(PrinterReport.bambu(json("""
        {"print":{"gcode_state":"RUNNING","mc_percent":40,"mc_remaining_time":95,"subtask_name":"Dragon","layer_num":12,"total_layer_num":300,"nozzle_temper":219.5}}
        """), into: &status))
        #expect(status.state == .printing && status.secondsLeft == 5700 && status.title == "Dragon")
        // The next report holds only what changed.
        #expect(PrinterReport.bambu(json(#"{"print":{"mc_percent":"41","mc_remaining_time":94}}"#), into: &status))
        #expect(status.state == .printing && status.progress == 0.41 && status.secondsLeft == 5640 && status.layers == 300)
        #expect(PrinterReport.bambu(json(#"{"print":{"gcode_state":"FINISH","mc_remaining_time":0}}"#), into: &status))
        #expect(status.state == .finished && status.secondsLeft == nil)
        #expect(!PrinterReport.bambu(json(#"{"info":{}}"#), into: &status))
        #expect(PrinterReport.bambuModel(serial: "01P00A123456789") == "P1S")
        #expect(PrinterReport.bambuModel(serial: "ZZZ") == "Bambu Lab printer")
    }

    @Test func readsElegoo() throws {
        let resin = try #require(PrinterReport.elegoo(json("""
        {"Id":"x","Data":{"Status":{"CurrentStatus":1,"PrintInfo":{"Status":3,"CurrentLayer":155,"TotalLayer":310,"CurrentTicks":1600000,"TotalTicks":3200000,"Filename":"Knight.goo"}}}}
        """)))
        #expect(resin.state == .printing && resin.secondsLeft == 1600 && resin.progress == 0.5 && resin.title == "Knight")
        let centauri = try #require(PrinterReport.elegoo(json("""
        {"Status":{"CurrentStatus":[1],"TempOfNozzle":220.5,"PrintInfo":{"Status":13,"CurrentTicks":3600,"TotalTicks":36000,"Filename":"box.gcode","Progress":10}}}
        """)))
        #expect(centauri.state == .printing && centauri.secondsLeft == 32_400 && centauri.progress == 0.1 && centauri.nozzle == 220.5)
        #expect(PrinterReport.elegoo(json(#"{"Status":{"CurrentStatus":[0],"PrintInfo":{"Status":9}}}"#))?.state == .finished)
        let identity = PrinterReport.elegooIdentity(json(#"{"Id":"a","Data":{"Name":"Saturn","MachineName":"ELEGOO Saturn 4","MainboardID":"ABCD"}}"#))
        #expect(identity?.board == "ABCD" && identity?.name == "ELEGOO Saturn 4")
    }

    @Test func mqttMessagesGoOutAndComeBack() {
        let connect = MQTTMessage.connect(clientID: "a", user: "bblp", password: "12345678")
        #expect([UInt8](connect.prefix(10)) == [0x10, 29, 0, 4, 77, 81, 84, 84, 4, 0xC2])
        #expect(Int(connect[1]) == connect.count - 2)

        let body = String(repeating: "x", count: 300)
        let whole = MQTTMessage.publish(body, to: "device/1/report")
        // Messages arrive in pieces, so nothing may be read too early.
        var buffer = Data()
        for byte in whole.dropLast() {
            buffer.append(byte)
            #expect(MQTTMessage.next(from: &buffer) == nil)
        }
        buffer.append(whole.last!)
        buffer.append(contentsOf: [0x20, 2, 0, 5])
        #expect(MQTTMessage.next(from: &buffer) == .message(topic: "device/1/report", body: Data(body.utf8)))
        #expect(MQTTMessage.next(from: &buffer) == .connected(code: 5))
        #expect(buffer.isEmpty)
        var junk = Data([0x30, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF])
        #expect(MQTTMessage.next(from: &junk) == .other)
        var short = Data([0x30, 3, 0, 200, 1])
        #expect(MQTTMessage.next(from: &short) == .other, "A topic longer than the message must not crash")
    }
}

@Suite struct SlicedFileTests {
    @Test func readsCommonSlicers() {
        let prusa = SlicedFile.gcode("""
        G1 X0
        ; filament used [mm] = 4000.1, 100
        ; filament used [g] = 12.34, 0.66
        ; total filament used [g] = 13.00
        ; estimated printing time (normal mode) = 1d 2h 3m 4s
        ; filament_type = PLA;PETG
        """)
        #expect(prusa.seconds == 93_784)
        #expect(prusa.filaments == [.init(grams: Decimal(string: "12.34")!, type: "PLA"), .init(grams: Decimal(string: "0.66")!, type: "PETG")])
        let bambu = SlicedFile.gcode("""
        ; HEADER_BLOCK_START
        ; model printing time: 1h 2m 3s; total estimated time: 1h 10m 0s
        ; total filament weight [g] : 25.5
        """)
        #expect(bambu.seconds == 4200 && bambu.totalGrams == Decimal(string: "25.5"))
        let cura = SlicedFile.gcode(";FLAVOR:Marlin\n;TIME:6666\n;Filament used: 1.5m\n;TIME_ELAPSED:12")
        #expect(cura.seconds == 6666 && cura.meters == Decimal(string: "1.5") && cura.filaments.isEmpty)
        #expect(SlicedFile.gcode("G28\nG1 X1").isEmpty)
    }

    @Test func readsPlates() {
        let plates = SlicedFile.sliceInfo("""
        <config><plate><metadata key="index" value="1"/><metadata key="prediction" value="3600"/><filament id="1" type="PLA" color="#FFFFFF" used_m="4.1" used_g="12.5"/></plate>
        <plate><metadata key="prediction" value="1800"/><filament id="1" type="PLA" used_g="7.5"/><filament id="2" type="PETG" used_g="3"/></plate></config>
        """)
        #expect(plates.count == 2)
        let all = SlicedFile.sum(plates)
        #expect(all.seconds == 5400 && all.totalGrams == 23)
        #expect(all.filaments.map(\.type) == ["PLA", "PETG"])
    }

    @Test func findsFilesInAnArchive() throws {
        // A real archive with one stored file, made by Python's zipfile.
        let archive = try #require(Data(base64Encoded: "UEsDBBQAAAAAAAAAIQCGphA2BQAAAAUAAAAFAAAAYS50eHRoZWxsb1BLAQIUAxQAAAAAAAAAIQCGphA2BQAAAAUAAAAFAAAAAAAAAAAAAACAAQAAAABhLnR4dFBLBQYAAAAAAQABADMAAAAoAAAAAAA="))
        let zip = try #require(ZipArchive(archive))
        let entry = try #require(zip.entries.first)
        #expect(entry.name == "a.txt" && !entry.isCompressed)
        #expect(zip.contents(of: entry) == Data("hello".utf8))
        #expect(ZipArchive(Data("not a zip file at all, only some text".utf8)) == nil)
        #expect(ZipArchive(archive.dropLast(30)) == nil)
    }
}
