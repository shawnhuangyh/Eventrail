import Foundation
import Testing
@testable import Eventrail

struct FollowingFilterTests {
    private func event(inDays days: Int) -> Event {
        Fixtures.event(date: Fixtures.day(fromToday: days))
    }

    /// The written day `offset` days from today, on the reader's calendar.
    private func day(fromToday offset: Int) -> CalendarDay {
        let reader = Calendar.gregorian()
        return CalendarDay(reader.date(byAdding: .day, value: offset, to: reader.startOfDay(for: .now))!, in: reader)
    }

    /// The next seven days are today and the six after it, counted in written
    /// dates rather than hours.
    @Test func aWeekIsTodayAndTheSixDaysAfter() {
        let week = DateFilter.next(.week)
        #expect(week.contains(event(inDays: 0)))
        #expect(week.contains(event(inDays: 6)))
        #expect(!week.contains(event(inDays: 7)))
    }

    /// Whose dates they are is part of the filter, counted among what it
    /// holds back — and left to the screen, which reads their listings, so a
    /// date matches whoever is picked.
    @Test func peoplePickedNarrowTheList() {
        var filter = FollowingFilter()
        #expect(!filter.isNarrowing)
        filter.people = [26044]
        #expect(filter.isNarrowing)
        #expect(filter.matches(event(inDays: 3), in: nil))
    }

    @Test func thirtyDaysStopsAtTheThirtieth() {
        let month = DateFilter.next(.month)
        #expect(month.contains(event(inDays: 29)))
        #expect(!month.contains(event(inDays: 30)))
    }

    /// Months as the calendar has them, so the window ends on the same date
    /// three months on, whatever the months' lengths — Gregorian months, on
    /// a phone set to the Chinese calendar too, whose months are others.
    @Test func monthsEndOnTheSameDateMonthsOn() {
        let reader = Calendar.gregorian()
        let today = reader.startOfDay(for: .now)
        let end = reader.date(byAdding: .month, value: 3, to: today)!
        let lastDay = reader.dateComponents([.day], from: today, to: end).day! - 1
        #expect(DateFilter.next(.threeMonths).contains(event(inDays: lastDay)))
        #expect(!DateFilter.next(.threeMonths).contains(event(inDays: lastDay + 1)))
    }

    /// A span from today keeps a show still listed from before it — one
    /// running past midnight — as it always has.
    @Test func aSpanKeepsWhatIsStillListedFromBefore() {
        #expect(DateFilter.next(.week).holds(stillOn: event(inDays: -1)))
        // On a listing that reaches back, a day gone is gone.
        #expect(!DateFilter.next(.week).contains(event(inDays: -1)))
    }

    /// Both ends of a picked range are in it.
    @Test func aRangeHoldsBothItsEnds() {
        let range = DateFilter.days(day(fromToday: 10) ... day(fromToday: 20))
        #expect(range.isNarrowing)
        #expect(!range.contains(event(inDays: 9)))
        #expect(range.contains(event(inDays: 10)))
        #expect(range.contains(event(inDays: 20)))
        #expect(!range.contains(event(inDays: 21)))
    }

    /// A span turned into a range opens on the days it covered.
    @Test func aSpanOpensARangeOnItsOwnDays() throws {
        let days = try #require(DateFilter.next(.week).days())
        #expect(days == day(fromToday: 0) ... day(fromToday: 6))
    }

    /// A tap on a range already made starts the next one; the second tap
    /// closes it, whichever side of the first it falls.
    @Test func twoTapsMakeARange() {
        let made = day(fromToday: 3) ... day(fromToday: 40)
        let started = DateFilter.range(made, tapping: day(fromToday: 10))
        #expect(started == day(fromToday: 10) ... day(fromToday: 10))
        #expect(DateFilter.range(started, tapping: day(fromToday: 20)) == day(fromToday: 10) ... day(fromToday: 20))
        #expect(DateFilter.range(started, tapping: day(fromToday: 5)) == day(fromToday: 5) ... day(fromToday: 10))
        // A day inside a range made starts afresh rather than unpicking it.
        #expect(DateFilter.range(made, tapping: day(fromToday: 3)) == day(fromToday: 3) ... day(fromToday: 3))
    }

    /// The year is written only where the range leaves this one.
    @Test func aRangeSaysItsYearOnlyOutsideThisOne() {
        let now = Fixtures.date(2026, 11, 28)
        let thisYear = DateFilter.written(CalendarDay(year: 2026, month: 12, day: 3) ... CalendarDay(year: 2026, month: 12, day: 9),
                                          asOf: now)
        let nextYear = DateFilter.written(CalendarDay(year: 2026, month: 12, day: 3) ... CalendarDay(year: 2027, month: 1, day: 9),
                                          asOf: now)
        #expect(!thisYear.contains("2026"))
        #expect(nextYear.contains("2027"))
    }

    @Test func allReachesAsFarAsAnythingIsPublished() {
        #expect(DateFilter.any.contains(event(inDays: 900)))
        #expect(!FollowingFilter().isNarrowing)
    }

    /// A window alone narrows the list without holding it to any area — so it
    /// sends nobody off to place halls.
    @Test func aWindowAloneHoldsNoArea() {
        let filter = FollowingFilter(date: .next(.week))
        #expect(filter.isNarrowing)
        #expect(!filter.area.isNarrowing)
        #expect(filter.matches(event(inDays: 2), in: nil))
        #expect(!filter.matches(event(inDays: 40), in: "東京都"))
    }

    @Test func theWindowAndTheAreaMustBothAgree() {
        var filter = FollowingFilter(date: .next(.month))
        filter.area.toggle(.kansai)
        #expect(filter.matches(event(inDays: 3), in: "大阪府"))
        #expect(!filter.matches(event(inDays: 3), in: "東京都"))
        #expect(!filter.matches(event(inDays: 3), in: nil))
        #expect(!filter.matches(event(inDays: 45), in: "大阪府"))
    }
}

struct AreaFilterTests {
    @Test func emptyHoldsNothingBack() {
        let filter = AreaFilter()
        #expect(!filter.isNarrowing)
        #expect(filter.matches(prefecture: "東京都"))
        #expect(filter.matches(prefecture: nil))
        #expect(filter.picks.isEmpty)
    }

    /// An area is its prefectures: picking it picks every one, and picking
    /// it again lets every one go.
    @Test func anAreaIsPickedAndLetGoWhole() {
        var filter = AreaFilter()
        filter.toggle(.kanto)
        #expect(filter.prefectures == Set(Region.kanto.prefectures))
        #expect(filter.holdsWhole(.kanto))
        #expect(filter.matches(prefecture: "神奈川県"))
        #expect(!filter.matches(prefecture: "大阪府"))
        filter.toggle(.kanto)
        #expect(!filter.isNarrowing)
    }

    /// Part of an area picked, the area's own choice picks the rest of it
    /// rather than letting the part go.
    @Test func anAreaPartlyPickedIsFilledIn() {
        var filter = AreaFilter(prefectures: ["東京都"])
        #expect(!filter.holdsWhole(.kanto))
        filter.toggle(.kanto)
        #expect(filter.holdsWhole(.kanto))
    }

    @Test func aPrefectureIsPickedAndLetGoAlone() {
        var filter = AreaFilter()
        filter.toggle(prefecture: "福岡県")
        #expect(filter.matches(prefecture: "福岡県"))
        #expect(!filter.matches(prefecture: "佐賀県"))
        #expect(!filter.matches(prefecture: nil))
        filter.toggle(prefecture: "福岡県")
        #expect(!filter.isNarrowing)
    }

    /// A hall nothing has placed is kept only by Not Placed, and Not Placed
    /// alone keeps nothing that is placed.
    @Test func notPlacedIsAChoiceOfItsOwn() {
        let filter = AreaFilter(unplaced: true)
        #expect(filter.isNarrowing)
        #expect(filter.matches(prefecture: nil))
        #expect(!filter.matches(prefecture: "東京都"))
    }

    /// Named as picked, in the site's order: an area whole by its name, any
    /// other prefecture by its own, Not Placed last.
    @Test func picksAreNamedInTheSitesOrder() {
        var filter = AreaFilter(prefectures: ["沖縄県", "大阪府"], unplaced: true)
        filter.toggle(.tokai)
        #expect(filter.picks == [.prefecture("大阪府"), .region(.tokai), .prefecture("沖縄県"), .unplaced])
    }

    /// A hall abroad is kept by Overseas alone — not by Not Placed, which is
    /// for what nothing has placed — and Overseas stands beside a prefecture
    /// on a list held here.
    @Test func overseasKeepsTheHallsAbroad() {
        var filter = AreaFilter(overseas: true)
        #expect(filter.matches(prefecture: AreaFilter.abroad))
        #expect(!filter.matches(prefecture: "東京都"))
        #expect(!filter.matches(prefecture: nil))
        #expect(!AreaFilter(unplaced: true).matches(prefecture: AreaFilter.abroad))
        filter.toggle(prefecture: "東京都")
        #expect(filter.matches(prefecture: "東京都"))
        #expect(filter.matches(prefecture: AreaFilter.abroad))
        filter.unplaced = true
        #expect(filter.picks == [.prefecture("東京都"), .overseas, .unplaced])
    }
}
