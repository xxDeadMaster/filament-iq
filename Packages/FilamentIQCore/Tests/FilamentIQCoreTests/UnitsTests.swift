import Foundation
import Testing
@testable import FilamentIQCore

private func dec(_ text: String) -> Decimal {
    Decimal(string: text, locale: Locale(identifier: "en_US_POSIX"))!
}

@Suite struct MicrosTests {
    @Test(arguments: ["0", "0.1534", "0.08875", "22", "999999.999999"])
    func roundTripsExactly(_ text: String) throws {
        let value = dec(text)
        let stored = try #require(Micros.from(value))
        #expect(Micros.decimal(stored) == value)
    }

    @Test func refusesValuesThatDoNotFit() {
        #expect(Micros.from(dec("1e30")) == nil)
        #expect(Micros.from(.nan) == nil)
    }
}

@Suite struct MoneyTests {
    @Test func roundsHalvesAwayFromZero() throws {
        #expect(try Money(amount: dec("36.829"), currencyCode: "USD").minorUnits == 3683)
        #expect(try Money(amount: dec("0.005"), currencyCode: "USD").minorUnits == 1)
        #expect(try Money(amount: dec("-0.005"), currencyCode: "USD").minorUnits == -1)
    }

    @Test func respectsCurrencyDecimalPlaces() throws {
        #expect(try Money(amount: dec("1500"), currencyCode: "JPY").minorUnits == 1500)
        #expect(try Money(amount: dec("1.234"), currencyCode: "KWD").minorUnits == 1234)
        #expect(Money(minorUnits: 1234, currencyCode: "KWD").amount == dec("1.234"))
    }

    @Test func addsManySmallAmountsExactly() throws {
        let dimes = Array(repeating: Money(minorUnits: 10, currencyCode: "USD"), count: 1000)
        #expect(try Money.sum(dimes, currencyCode: "USD").amount == 100)
    }

    @Test func refusesMixedCurrenciesAndOverflow() {
        #expect(throws: MoneyError.mixedCurrencies) {
            try Money.sum([Money(minorUnits: 1, currencyCode: "EUR")], currencyCode: "USD")
        }
        #expect(throws: MoneyError.amountOutOfRange) {
            try Money.sum(
                [Money(minorUnits: .max, currencyCode: "USD"), Money(minorUnits: 1, currencyCode: "USD")],
                currencyCode: "USD"
            )
        }
    }
}

@Suite struct UnitConverterTests {
    @Test func convertsResinWeightUsingDensity() throws {
        let milliliters = try UnitConverter.milliliters(fromGrams: 80, density: dec("1.12"))
        #expect(milliliters.rounded(toPlaces: 2) == dec("71.43"))
        let grams = try UnitConverter.grams(fromMilliliters: milliliters, density: dec("1.12"))
        #expect(grams.rounded(toPlaces: 6) == 80)
    }

    @Test func oneKilogramOfPLAIsAbout335Meters() throws {
        let meters = try UnitConverter.filamentMeters(
            grams: 1000, density: dec("1.24"), diameterMillimeters: dec("1.75")
        )
        #expect(meters.rounded(toPlaces: 1) == dec("335.3"))
        let grams = try UnitConverter.filamentGrams(
            meters: meters, density: dec("1.24"), diameterMillimeters: dec("1.75")
        )
        #expect(grams.rounded(toPlaces: 6) == 1000)
    }

    @Test func refusesImpossibleInputs() {
        #expect(throws: UnitConversionError.densityMustBePositive) {
            try UnitConverter.milliliters(fromGrams: 80, density: 0)
        }
        #expect(throws: UnitConversionError.diameterMustBePositive) {
            try UnitConverter.filamentMeters(grams: 1, density: 1, diameterMillimeters: 0)
        }
    }
}

@Suite struct DecimalInputTests {
    private let us = Locale(identifier: "en_US")
    private let germany = Locale(identifier: "de_DE")

    @Test func readsPlainNumbers() throws {
        #expect(try DecimalInput.parse("0.1534", maximum: 100, locale: us) == dec("0.1534"))
        #expect(try DecimalInput.parse(" 25 ", maximum: 100, locale: us) == 25)
        #expect(try DecimalInput.parse(".5", maximum: 100, locale: us) == dec("0.5"))
        #expect(try DecimalInput.parse("", maximum: 100, locale: us) == 0)
    }

    @Test func readsTheLocalDecimalSeparator() throws {
        #expect(try DecimalInput.parse("0,15", maximum: 100, locale: germany) == dec("0.15"))
        #expect(DecimalInput.text(for: dec("0.15"), locale: germany) == "0,15")
    }

    @Test(arguments: ["12abc", "1.2.3", "1,500", ".", "abc"])
    func refusesUnclearText(_ text: String) {
        #expect(throws: DecimalInputError.notANumber) {
            try DecimalInput.parse(text, maximum: 10_000, locale: us)
        }
    }

    @Test func refusesNegativeAndOversizedValues() {
        #expect(throws: DecimalInputError.negative) {
            try DecimalInput.parse("-1", maximum: 100, locale: us)
        }
        #expect(throws: DecimalInputError.tooLarge(maximum: 100)) {
            try DecimalInput.parse("101", maximum: 100, locale: us)
        }
    }
}
