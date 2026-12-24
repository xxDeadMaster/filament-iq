import Testing
@testable import FilamentIQCore

@Suite struct StockForecastTests {
    private func use(_ days: Int, _ grams: Int) -> StockForecast.Use { .init(daysAgo: days, micros: grams * 1_000_000) }

    @Test func followsTheRealPace() {
        // 300 g over 30 days is 10 g a day, so 250 g lasts 25 days.
        #expect(StockForecast.daysLeft(remainingMicros: 250_000_000, uses: [use(30, 200), use(4, 100)]) == 25)
        // Use from before the window does not count.
        #expect(StockForecast.daysLeft(remainingMicros: 250_000_000, uses: [use(30, 200), use(4, 100), use(90, 5_000)]) == 25)
    }

    @Test func staysQuietWithoutEnoughHistory() {
        #expect(StockForecast.daysLeft(remainingMicros: 1_000, uses: []) == nil)
        #expect(StockForecast.daysLeft(remainingMicros: 1_000, uses: [use(20, 100)]) == nil)
        #expect(StockForecast.daysLeft(remainingMicros: 1_000, uses: [use(5, 100), use(1, 100)]) == nil)
        #expect(StockForecast.daysLeft(remainingMicros: 0, uses: [use(20, 100), use(1, 100)]) == nil)
        #expect(StockForecast.daysLeft(remainingMicros: .max, uses: [use(20, 100), use(1, 100)]) == nil)
    }

    @Test func countsOnlyPiecesStillToMake() {
        #expect(StockForecast.stillNeeded(plannedMicros: 100, plannedPieces: 10, donePieces: 0) == 100)
        #expect(StockForecast.stillNeeded(plannedMicros: 100, plannedPieces: 3, donePieces: 1) == 67)
        #expect(StockForecast.stillNeeded(plannedMicros: 100, plannedPieces: 3, donePieces: 5) == 0)
    }
}
