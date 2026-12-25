import Foundation
import Testing
@testable import FilamentIQCore

@Suite struct FilamentCatalogTests {
    private let catalog = FilamentCatalog(text: """
    B\tBambu Lab
    F\tPLA\tPLA Basic\t1.24\t190\t230\t35\t45
    V\tJade White\tFFFFFF\t1000|1.75|250|6975337031345\thttps://example.com/white
    V\tBlack\t000000\t1000|1.75|250|6975337031352;1000|2.85||\t
    F\tPLA\tPLA Matte\t1.31\t190\t230\t35\t45
    V\tBlack\t111111\t1000|1.75||\t
    B\teSUN 3D
    F\tPLA\tPLA+\t1.23\t210\t230\t45\t60
    V\tCool White\tEEEEEE\t1000|1.75||\t
    V\tGrey\t888888\t1000|1.75||;2500|1.75||\t
    F\tPA12\tePA-CF\t1.1\t\t\t\t
    V\tNatural\t\t750|1.75||\t
    B\tVoxel PLA
    F\tPETG\tPETG\t1.27\t240\t250\t70\t80
    V\tRed\tFF0000\t1000|1.75||\t
    broken line
    """)

    @Test func readsTheList() throws {
        #expect(catalog.items.count == 7)
        let white = try #require(catalog.items.first)
        #expect(white.brand == "Bambu Lab")
        #expect(white.density == Decimal(string: "1.24"))
        #expect(white.printTemperatures == 190...230)
        #expect(white.sizes[0].emptySpoolGrams == 250)
        #expect(catalog.items[3].typeName == "PLA+")
        #expect(catalog.items[5].typeName == "Nylon")
        #expect(catalog.items[5].printTemperatures == nil)
        #expect(FilamentCatalog(text: "").items.isEmpty)
    }

    @Test func findsBarcodesHoweverTheyAreWritten() {
        #expect(catalog.match(barcode: "6975337031352")?.item.color == "Black")
        #expect(catalog.match(barcode: "06975337031352")?.item.color == "Black")
        #expect(catalog.match(barcode: "123") == nil)
        #expect(catalog.match(barcode: "") == nil)
    }

    @Test func recognizesLabels() throws {
        let white = catalog.matches(label: ["BambuLab", "PLA Basic", "Jade White", "1.75mm 1kg"])
        #expect(white.first?.item.color == "Jade White")
        #expect(white.first?.isCertain == true)
        let matte = catalog.matches(label: ["Bambu Lab", "PLA Matte", "Black"])
        #expect(matte.first?.item.product == "PLA Matte")
        #expect(matte.first?.isCertain == true)
        let gray = catalog.matches(label: ["eSUN", "PLA+", "Color: Gray", "NET 2.5KG", "1.75 mm"])
        #expect(gray.first?.item.color == "Grey")
        #expect(gray.first?.size?.grams == 2500)
        #expect(gray.first?.item.typeName == "PLA+")
    }

    /// A wrong answer is worse than none.
    @Test func doesNotGuess() {
        #expect(catalog.matches(label: ["PLA", "Black", "1kg"]).isEmpty, "No brand")
        #expect(catalog.matches(label: ["Bambu Lab", "PLA Basic"]).isEmpty, "No color")
        #expect(catalog.matches(label: ["Bambu Lab", "PETG", "Black"]).isEmpty, "Another plastic")
        #expect(catalog.matches(label: ["Voxel PLA", "PETG", "Red"]).first?.item.material == "PETG", "The brand is not the plastic")
        #expect(catalog.matches(label: ["Bambu Lab", "PLA", "Black"]).allSatisfy { !$0.isCertain }, "Basic or Matte is not known")
        #expect(catalog.matches(label: []).isEmpty)
    }

    @Test func searchesByTypedWords() {
        #expect(catalog.search("bambu bla").map(\.color) == ["Black", "Black"])
        #expect(catalog.search("esun pla+ white").count == 1)
        #expect(catalog.search("  ").isEmpty)
    }
}
