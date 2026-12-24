import Foundation
import Testing
@testable import FilamentIQCore

@Suite struct LabelParserTests {
    @Test func readsAFilamentLabel() {
        let reading = LabelParser.read([
            "eSUN", "PLA+ 3D Printer Filament", "Color: Cool White", "Diameter: 1.75mm ±0.05",
            "Gross weight 1.35kg", "Net weight: 1kg", "Print temp 210-230°C"
        ])
        #expect(reading.brand?.value == "eSUN")
        #expect(reading.materialType?.value == "PLA+")
        #expect(reading.isResin?.value == false)
        #expect(reading.color?.value == "Cool White")
        #expect(reading.grams?.value == 1000)
        #expect(reading.grams?.isUncertain == false)
        #expect(reading.diameter?.value == Decimal(175) / 100)
        #expect(reading.density == nil, "Density is not on this label")
        #expect(reading.milliliters == nil)
    }

    @Test func readsAResinLabel() {
        let reading = LabelParser.read(["ANYCUBIC", "ABS-Like Resin Pro", "Grey", "1000 ml", "Density 1.10 g/cm³"])
        #expect(reading.brand?.value == "Anycubic")
        #expect(reading.materialType?.value == "ABS-like resin")
        #expect(reading.materialType?.isUncertain == false)
        #expect(reading.isResin?.value == true)
        #expect(reading.color?.value == "Grey")
        #expect(reading.milliliters?.value == 1000)
        #expect(reading.density?.value == Decimal(11) / 10)
        #expect(reading.grams == nil, "1.10 g/cm³ is not a weight")
    }

    @Test func marksConflictsAsUncertain() {
        let reading = LabelParser.read(["PETG", "Better than PLA", "Black / White", "500g", "750 g"])
        #expect(reading.materialType?.isUncertain == true)
        #expect(reading.color?.isUncertain == true)
        #expect(reading.grams?.isUncertain == true)
    }

    @Test func inventsNothing() {
        #expect(LabelParser.read([]).isEmpty)
        #expect(LabelParser.read(["DISPLAY PANEL", "PCB ASSEMBLY", "Model 1175", "Reduced price", "B00KG7"]).isEmpty)
        let brandOnly = LabelParser.read(["Bambu Lab"])
        #expect(brandOnly.brand?.value == "Bambu Lab")
        #expect(brandOnly.materialType == nil)
        #expect(brandOnly.color == nil)
    }

    @Test func understandsCommaDecimalsAndLiters() {
        #expect(LabelParser.read(["Netto 0,75 kg", "1,75 mm"]).grams?.value == 750)
        #expect(LabelParser.read(["0.5L"]).milliliters?.value == 500)
    }
}
