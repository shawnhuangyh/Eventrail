import Foundation
import Testing
import UserNotifications
@testable import Eventrail

/// ``OnThisDayReminder``: which days are said, and of what.
struct OnThisDayReminderTests {
    static let calendar = Calendar.gregorian(in: Fixtures.tokyo)

    static func event(_ id: String, _ year: Int, _ month: Int, _ day: Int, at hour: Int? = nil) -> Event {
        Fixtures.event(id: id, title: id, date: Fixtures.date(year, month, day),
                       startsAt: hour.map { Fixtures.date(year, month, day, $0) })
    }

    static func due(_ events: [Event], at now: Date) -> [OnThisDayReminder] {
        OnThisDayReminder.due(in: events, asOf: now, calendar: calendar)
    }

    /// Until ten the day's own is still to come; from then on it is next
    /// year's.
    @Test func comesAtTenOnTheDay() {
        let events = [Self.event("tour", 2025, 12, 21)]
        #expect(Self.due(events, at: Fixtures.date(2026, 12, 21, 9, 59)).map(\.day)
                == [CalendarDay(year: 2026, month: 12, day: 21)])
        #expect(Self.due(events, at: Fixtures.date(2026, 12, 21, 10)).map(\.day)
                == [CalendarDay(year: 2027, month: 12, day: 21)])
        // Never in its own year.
        #expect(Self.due(events, at: Fixtures.date(2025, 12, 21, 23)).map(\.day)
                == [CalendarDay(year: 2026, month: 12, day: 21)])
    }

    /// One for a day, whatever it holds: the most recent year's event, the
    /// first of two that ran on it, and how many there were over them all.
    @Test func saysADayOnce() throws {
        let events = [
            Self.event("2023", 2023, 12, 21),
            Self.event("2025 late", 2025, 12, 21, at: 18),
            Self.event("2025 early", 2025, 12, 21, at: 13),
            Self.event("next day", 2025, 12, 22),
        ]
        let due = Self.due(events, at: Fixtures.date(2026, 12, 20))
        #expect(due.map(\.eventTitle) == ["2025 early", "next day"])
        #expect(due.map(\.years) == [1, 1])
        #expect(due.map(\.count) == [3, 1])
    }

    @Test func theSoonestAreScheduled() {
        // Over New Year too: January's come after December's.
        let events = [Self.event("jan", 2025, 1, 2), Self.event("dec", 2024, 12, 30), Self.event("jun", 2025, 6, 1),
                      Self.event("feb", 2025, 2, 1), Self.event("mar", 2025, 3, 1)]
        let due = Self.due(events, at: Fixtures.date(2026, 12, 21))
        #expect(due.map(\.eventTitle) == ["dec", "jan", "feb", "mar"])
        #expect(due.map(\.years) == [2, 2, 2, 2])
        #expect(due.count == OnThisDayReminder.limit)
    }

    @Test func aLeapDayIsSaidOnTheTwentyEighthInAYearWithoutOne() {
        let events = [Self.event("leap", 2024, 2, 29)]
        #expect(Self.due(events, at: Fixtures.date(2027, 1, 1)).map(\.day.text) == ["2027-02-28"])
        #expect(Self.due(events, at: Fixtures.date(2028, 1, 1)).map(\.day.text) == ["2028-02-29"])
    }

    /// One shown stays while the screen it opens still lists the day.
    @Test func staysWhileTheScreenListsTheDay() {
        let events = [Self.event("tour", 2025, 12, 21)]
        func standing(_ day: Int) -> Set<String> {
            OnThisDayReminder.standing(in: events, asOf: Fixtures.date(2026, 12, day, 12), calendar: Self.calendar)
        }
        #expect(standing(21) == ["onThisDay.2026-12-21"])
        #expect(standing(24) == ["onThisDay.2026-12-21"])
        #expect(standing(25).isEmpty)
        #expect(standing(20).isEmpty)
    }

    /// What is pending is left alone while it says the same, and at ten on
    /// the phone's own clock.
    @Test func isToldFromAnotherDaysOrWords() throws {
        let day = CalendarDay(.now).adding(days: 30)
        let reminder = OnThisDayReminder(day: day, eventTitle: "tour", years: 2, count: 1)
        let request = reminder.request
        let trigger = try #require(request.trigger as? UNCalendarNotificationTrigger)
        #expect(Calendar.current.date(from: trigger.dateComponents) == day.oclock(10))
        #expect(!trigger.repeats)
        #expect(request.content.subtitle == "tour")
        #expect(reminder.isScheduled(as: request))
        #expect(!OnThisDayReminder(day: day, eventTitle: "tour", years: 2, count: 2).isScheduled(as: request))
        #expect(!OnThisDayReminder(day: day.adding(days: 1), eventTitle: "tour", years: 2, count: 1)
            .isScheduled(as: request))
    }
}
