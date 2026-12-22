import Foundation
import Testing
@testable import Eventrail

/// ``PassportComparison`` and ``PassportChange``.
struct PassportComparisonTests {
    /// The end of a year's 1st of March in Japan.
    private static let march = Fixtures.date(2026, 3, 2)

    /// An event of two hours in the evening.
    private func event(_ id: String, _ year: Int, _ month: Int, _ day: Int, hours: Double = 2,
                       in zone: TimeZone = Fixtures.tokyo) -> Event {
        let start = Fixtures.date(year, month, day, 18, 0, in: zone)
        return Fixtures.event(id: id, date: Fixtures.date(year, month, day, in: zone), startsAt: start,
                              endsAt: start.addingTimeInterval(hours * 3600), timeZone: zone)
    }

    private func compare(_ year: Int, _ attended: [Event], lost: [Event] = [], at now: Date,
                         currency: String = Currencies.yen, rates: CurrencyRates? = nil,
                         _ records: [Event.ID: Tracking] = [:]) -> PassportComparison? {
        let scope = PassportScope.year(year)
        let tracking = { (event: Event) in records[event.id] ?? Tracking() }
        let stats = PassportStats(events: PassportStats.events(attended, in: scope),
                                  lotteriesOf: PassportStats.events(attended + lost, in: scope),
                                  currency: currency, rates: rates, tracking: tracking)
        return PassportComparison(of: stats, in: scope, attended: attended, past: attended + lost,
                                  rates: rates, at: now, tracking: tracking)
    }

    // MARK: - Which part of the year before

    @Test func aYearThatIsOverIsHeldAgainstTheWholeOfTheOneBefore() throws {
        let events = [event("a", 2024, 12, 31), event("b", 2025, 1, 5), event("c", 2025, 7, 1, hours: 3)]
        let comparison = try #require(compare(2025, events, at: Self.march))
        #expect(comparison.year == 2024)
        #expect(!comparison.isToDate)
        #expect(comparison.attended.map(\.id) == ["a"])
        #expect(comparison.events == PassportChange(amount: .count(1), year: 2024, isToDate: false))
        #expect(comparison.time?.amount == .percent(150))
    }

    /// The day itself is not over yet, in either year.
    @Test func aRunningYearIsHeldAgainstTheSameDaysOfTheOneBefore() throws {
        let events = [event("a", 2025, 1, 10), event("b", 2025, 3, 1), event("c", 2025, 3, 2),
                      event("d", 2025, 11, 3), event("e", 2026, 2, 1)]
        let comparison = try #require(compare(2026, events, at: Self.march))
        #expect(comparison.isToDate)
        #expect(comparison.attended.map(\.id) == ["b", "a"])
        #expect(comparison.events?.amount == .count(-1))
        #expect(comparison.time?.amount == .percent(-50))
    }

    /// The 29th of February is over in a year without one as March comes.
    @Test func aLeapDayIsCountedFromTheFirstOfMarch() throws {
        let events = [event("a", 2024, 2, 29), event("b", 2025, 1, 5)]
        let february = try #require(compare(2025, events, at: Fixtures.date(2025, 2, 28, 12, 0)))
        let march = try #require(compare(2025, events, at: Fixtures.date(2025, 3, 1)))
        #expect(february.attended.isEmpty)
        #expect(march.attended.map(\.id) == ["a"])
    }

    /// By the day its hall says it fell on, as the year it is filed under is.
    @Test func aDayAbroadIsTheHallsOwn() throws {
        let losAngeles = try #require(TimeZone(identifier: "America/Los_Angeles"))
        let events = [event("a", 2025, 3, 1, in: losAngeles), event("b", 2025, 3, 2, in: losAngeles),
                      event("c", 2026, 1, 5)]
        #expect(compare(2026, events, at: Self.march)?.attended.map(\.id) == ["a"])
    }

    // MARK: - Where there is nothing to say

    @Test func onlyAYearWithOneBeforeItIsCompared() {
        let events = [event("a", 2023, 5, 1), event("b", 2025, 5, 1)]
        #expect(compare(2025, events, at: Self.march) == nil)
        let stats = PassportStats(events: events) { _ in Tracking() }
        #expect(PassportComparison(of: stats, in: .allTime, attended: events, past: events, at: Self.march) { _ in
            Tracking()
        } == nil)
    }

    /// None by this day is said of the events, which the library counts whole;
    /// a share of nothing is not.
    @Test func nothingByTheSameDayLeavesOnlyTheCount() throws {
        let events = [event("a", 2025, 11, 3), event("b", 2026, 1, 5)]
        let comparison = try #require(compare(2026, events, at: Self.march))
        #expect(comparison.events?.amount == .count(1))
        #expect(comparison.time == nil)
        #expect(comparison.winRate == nil)
        #expect(comparison.spending == nil)
        #expect(comparison.songs(20, before: 0) == nil)
    }

    /// A year of lotteries lost and nothing else says how the draws went, not
    /// that the reader stayed in.
    @Test func aYearOfLotteriesAloneComparesTheWinRate() throws {
        let lost = event("lost", 2024, 5, 1), won = event("won", 2025, 5, 1)
        let comparison = try #require(compare(2025, [won], lost: [lost], at: Self.march, [
            "lost": Tracking(lotteries: [LotteryEntry(result: .lost)]),
            "won": Tracking(lotteries: [LotteryEntry(result: .won(nil))]),
        ]))
        #expect(comparison.events == nil)
        #expect(comparison.winRate?.amount == .points(100))
    }

    // MARK: - The rate, the cost and the songs

    /// 1 of 3 is printed 33% and 2 of 3 is 67%: 34 points, not 33.
    @Test func theWinRateMovesByThePercentsPrinted() throws {
        let events = [event("a", 2024, 5, 1), event("b", 2025, 5, 1)]
        func rounds(won: Int, lost: Int) -> Tracking {
            Tracking(lotteries: (0 ..< won).map { _ in LotteryEntry(result: .won(nil)) }
                + (0 ..< lost).map { _ in LotteryEntry(result: .lost) })
        }
        let comparison = compare(2025, events, at: Self.march,
                                 ["a": rounds(won: 1, lost: 2), "b": rounds(won: 2, lost: 1)])
        #expect(comparison?.winRate?.amount == .points(34))
    }

    @Test func spendingIsComparedInOneCurrencyOrNotAtAll() {
        let events = [event("a", 2024, 5, 1), event("b", 2025, 5, 1)]
        let records = ["a": Tracking(cost: 100, currency: "USD"), "b": Tracking(cost: 12_000)]
        let rates = CurrencyRates(base: "USD", rates: ["JPY": 150], published: .now, readAt: .now)
        #expect(compare(2025, events, at: Self.march, rates: rates, records)?.spending?.amount == .percent(-20))
        // With no rate the year before is short of a ticket.
        #expect(compare(2025, events, at: Self.march, records)?.spending == nil)
    }

    @Test func songsWaitForEverySetList() throws {
        let events = [event("a", 2024, 5, 1), event("b", 2025, 5, 1)]
        let comparison = try #require(compare(2025, events, at: Self.march))
        #expect(comparison.songs(48, before: 40)?.amount == .count(8))
        #expect(comparison.songs(nil, before: 40) == nil)
        #expect(comparison.songs(48, before: nil) == nil)
    }

    // MARK: - In words

    @Test func aChangeCarriesItsSign() {
        func figure(_ amount: PassportChange.Amount) -> String {
            PassportChange(amount: amount, year: 2025, isToDate: false).figure
        }
        #expect(figure(.count(5)) == "+" + 5.formatted())
        #expect(figure(.count(0)) == "±" + 0.formatted())
        #expect(figure(.percent(8)) == "+" + 8.formatted(.percent))
        #expect(figure(.percent(0)) == "±" + 0.formatted(.percent))
        #expect(figure(.points(-3)) == (-3).formatted())
    }
}
