import Foundation
import Testing
@testable import Eventrail

struct OnThisDayTests {
    /// Noon on a day, on the reader's clock — a Gregorian day, whatever
    /// calendar the phone running the tests is set to.
    static func today(_ year: Int, _ month: Int, _ day: Int) -> Date {
        Calendar.gregorian().date(from: DateComponents(year: year, month: month, day: day, hour: 12))!
    }

    static let ticket = Tracking(lotteries: [LotteryEntry(round: "最速先行抽選", result: .won(nil))])

    static func event(_ id: String, _ year: Int, _ month: Int, _ day: Int,
                      at hour: Int? = nil, in zone: TimeZone = Fixtures.tokyo) -> Event {
        Fixtures.event(id: id, date: Fixtures.date(year, month, day, in: zone),
                       startsAt: hour.map { Fixtures.date(year, month, day, $0, in: zone) },
                       timeZone: zone)
    }

    @Test func listsWhatWasGoneToOnThisDayInEarlierYearsMostRecentFirst() {
        let events = [
            Self.event("2023", 2023, 10, 10),
            Self.event("2025-late", 2025, 10, 10, at: 19),
            Self.event("2025-early", 2025, 10, 10, at: 13),
        ]
        let found = OnThisDay(events: events, on: Self.today(2026, 10, 10)) { _ in Self.ticket }
        #expect(found.memories.map(\.id) == ["2025-early", "2025-late", "2023"])
        #expect(found.memories.map(\.yearsAgo) == [1, 1, 3])
        #expect(found.years == 2)
        #expect(found.day == CalendarDay(year: 2026, month: 10, day: 10))
    }

    /// The days around today are listed too, today's own first and then the
    /// nearest, whichever year they were.
    @Test func listsTheDaysAroundItAfterItsOwnNearestFirst() {
        let events = [
            Self.event("three before", 2025, 10, 7),
            Self.event("day before", 2022, 10, 9),
            Self.event("day after", 2025, 10, 11),
            Self.event("today", 2019, 10, 10),
            Self.event("three after", 2024, 10, 13),
        ]
        let found = OnThisDay(events: events, on: Self.today(2026, 10, 10)) { _ in Self.ticket }
        #expect(found.memories.map(\.id) == ["today", "day after", "day before", "three before", "three after"])
        #expect(found.memories.map(\.round.days) == [0, 1, -1, -3, 3])
        #expect(found.memories.map(\.yearsAgo) == [7, 1, 4, 1, 2])
    }

    /// Over New Year a day comes round in the year before or after today's,
    /// and one gone to days ago is not a year old.
    @Test func looksPastTheEndOfTheYear() {
        let events = [
            Self.event("late 2024", 2024, 12, 30),
            Self.event("days ago", 2025, 12, 30),
            Self.event("early 2025", 2025, 1, 2),
        ]
        let newYear = OnThisDay(events: events, on: Self.today(2026, 1, 1)) { _ in Self.ticket }
        #expect(newYear.memories.map(\.id) == ["early 2025", "late 2024"])
        #expect(newYear.memories.map(\.yearsAgo) == [1, 1])
        #expect(newYear.memories.map(\.round.days) == [1, -2])

        let yearsEnd = OnThisDay(events: events, on: Self.today(2025, 12, 31)) { _ in Self.ticket }
        #expect(yearsEnd.memories.map(\.id) == ["late 2024", "early 2025"])
        #expect(yearsEnd.memories.map(\.yearsAgo) == [1, 1])
    }

    /// Counted without a calendar, so held against one: every day of years
    /// with a leap day among them, from each day either side of it.
    @Test func countsTheDaysBetweenAsTheCalendarDoes() throws {
        let calendar = Calendar.gregorian(in: Fixtures.tokyo)
        var date = Fixtures.date(2023, 1, 1)
        for _ in 0 ..< 1500 {
            let today = CalendarDay(date, in: calendar)
            for offset in -4 ... 4 {
                let near = CalendarDay(try #require(calendar.date(byAdding: .day, value: offset, to: date)), in: calendar)
                let round = CalendarDay(year: near.year - 4, month: near.month, day: near.day).comesRound(near: today)
                #expect(round == (abs(offset) > 3 ? nil : CalendarDay.Round(years: 4, days: offset)))
            }
            date = try #require(calendar.date(byAdding: .day, value: 1, to: date))
        }
    }

    /// The widget shows one at a time: the day's own where it has any, and
    /// the days around it only where it has none.
    @Test func theWidgetKeepsToTheDaysOwnWhereItHasAny() {
        func memory(_ id: String, _ year: Int, _ month: Int, _ day: Int) -> WidgetMemory {
            WidgetMemory(id: id, title: id, venue: "", link: EventernoteClient.site, flyer: nil,
                         day: CalendarDay(year: year, month: month, day: day),
                         sortDate: Fixtures.date(year, month, day), note: "")
        }
        let all = [memory("2023", 2023, 10, 10), memory("2025", 2025, 10, 10),
                   memory("after", 2025, 10, 12), memory("this year", 2026, 10, 9)]
        func shown(_ day: Int) -> [String] {
            WidgetMemory.shown(on: CalendarDay(year: 2026, month: 10, day: day), of: all).map(\.id)
        }
        #expect(shown(10) == ["2025", "2023"])
        #expect(shown(12) == ["after"])
        #expect(shown(11) == ["2025", "after", "2023"])
        #expect(shown(16).isEmpty)
    }

    @Test func leavesOutOtherDaysThisYearAndEventsWithoutATicket() {
        let events = [
            Self.event("four before", 2025, 10, 6),
            Self.event("four after", 2025, 10, 14),
            Self.event("other month", 2025, 9, 10),
            Self.event("this year", 2026, 10, 10),
            Self.event("no ticket", 2024, 10, 10),
        ]
        let found = OnThisDay(events: events, on: Self.today(2026, 10, 10)) {
            $0.id == "no ticket" ? Tracking() : Self.ticket
        }
        #expect(found.memories.isEmpty)
    }

    @Test func aLotteryLostIsNotAnEventGoneTo() {
        let lost = Tracking(lotteries: [LotteryEntry(round: "最速先行抽選", result: .lost)])
        let found = OnThisDay(events: [Self.event("lost", 2025, 10, 10)],
                              on: Self.today(2026, 10, 10)) { _ in lost }
        #expect(found.memories.isEmpty)
    }

    /// The day the hall says, not the instant the reader's clock puts it at:
    /// a Taipei date is the 10th wherever the reader is.
    @Test func readsTheDayTheHallSaysItFellOn() {
        let taipei = Self.event("taipei", 2025, 10, 10, at: 23, in: Fixtures.taipei)
        let found = OnThisDay(events: [taipei], on: Self.today(2026, 10, 10)) { _ in Self.ticket }
        #expect(found.memories.map(\.id) == ["taipei"])
    }

    @Test func aLeapDayComesRoundOnTheTwentyEighthInAYearWithoutOne() {
        let leap = Self.event("leap", 2024, 2, 29)
        let common = OnThisDay(events: [leap], on: Self.today(2027, 2, 28)) { _ in Self.ticket }
        #expect(common.memories.map(\.id) == ["leap"])
        #expect(common.memories.map(\.round.days) == [0])
        let leapYear = OnThisDay(events: [leap], on: Self.today(2028, 2, 28)) { _ in Self.ticket }
        #expect(leapYear.memories.map(\.round.days) == [1])
        let itsOwnDay = OnThisDay(events: [leap], on: Self.today(2028, 2, 29)) { _ in Self.ticket }
        #expect(itsOwnDay.memories.map(\.yearsAgo) == [4])
    }
}
