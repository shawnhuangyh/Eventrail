import Foundation
import Testing
@testable import Eventrail

struct SearchFilterTests {
    private let ahead = Fixtures.event(id: "ahead", date: Fixtures.day(fromToday: 10))
    private let past = Fixtures.event(id: "past", date: Fixtures.day(fromToday: -10))

    @Test func anyWhenKeepsBothHalves() {
        let filter = SearchFilter()
        #expect(filter.matches(ahead, in: nil))
        #expect(filter.matches(past, in: nil))
        #expect(!filter.holdsRows)
    }

    @Test func upcomingAndPastSplitTheListing() {
        let upcoming = SearchFilter(when: .upcoming)
        #expect(upcoming.matches(ahead, in: nil))
        #expect(!upcoming.matches(past, in: nil))

        let gone = SearchFilter(when: .past)
        #expect(!gone.matches(ahead, in: nil))
        #expect(gone.matches(past, in: nil))
    }

    /// Read newest first, the upcoming events come first: a past row ends the
    /// upcoming ones, and an upcoming row is in front of the past ones.
    @Test func newestFirstSkipsTheEventsAheadAndStopsAtThePastOnes() {
        let upcoming = SearchFilter(when: .upcoming)
        #expect(upcoming.comesAfterMatches(past, reading: .newestFirst))
        #expect(!upcoming.comesAfterMatches(ahead, reading: .newestFirst))
        #expect(!upcoming.comesBeforeMatches(ahead, reading: .newestFirst))

        let gone = SearchFilter(when: .past)
        #expect(gone.comesBeforeMatches(ahead, reading: .newestFirst))
        #expect(!gone.comesBeforeMatches(past, reading: .newestFirst))
        #expect(!gone.comesAfterMatches(past, reading: .newestFirst))
    }

    /// Oldest first, the same edges swap ends: every past event is in front
    /// of the first upcoming one.
    @Test func oldestFirstSwapsTheEnds() {
        let upcoming = SearchFilter(when: .upcoming)
        #expect(upcoming.comesBeforeMatches(past, reading: .oldestFirst))
        #expect(!upcoming.comesBeforeMatches(ahead, reading: .oldestFirst))
        #expect(!upcoming.comesAfterMatches(ahead, reading: .oldestFirst))

        let gone = SearchFilter(when: .past)
        #expect(gone.comesAfterMatches(ahead, reading: .oldestFirst))
        #expect(!gone.comesBeforeMatches(past, reading: .oldestFirst))
    }

    @Test func noFilterNeverSkipsOrStops() {
        let filter = SearchFilter(area: AreaFilter(overseas: true))
        for order in SearchOrder.allCases {
            #expect(!filter.comesBeforeMatches(past, reading: order))
            #expect(!filter.comesAfterMatches(ahead, reading: order))
        }
    }

    // MARK: - Where

    /// A whole area, or 海外, is the site's own `area_id`, and the site's answer
    /// is the whole of it: nothing is held back here.
    @Test func aWholeAreaIsTheSitesToAnswer() {
        var kanto = AreaFilter()
        kanto.toggle(.kanto)
        let filter = SearchFilter(area: kanto)
        #expect(filter.siteAreaID == 1)
        #expect(filter.isNarrowing)
        #expect(!filter.holdsArea)
        #expect(!filter.holdsRows)
        #expect(SearchFilter(area: AreaFilter(overseas: true)).siteAreaID == 6)
        #expect(!SearchFilter(area: AreaFilter(overseas: true)).holdsRows)
    }

    /// Part of an area is asked of the site as the area, then held here by
    /// the prefecture of each row's hall — and a row whose hall nothing has
    /// placed yet waits.
    @Test func partOfAnAreaIsHeldHereByPrefecture() {
        let filter = SearchFilter(area: AreaFilter(prefectures: ["東京都"]))
        #expect(filter.siteAreaID == 1)
        #expect(filter.holdsArea)
        #expect(filter.matches(ahead, in: "東京都"))
        #expect(!filter.matches(ahead, in: "神奈川県"))
        #expect(!filter.matches(ahead, in: nil))
    }

    /// Areas apart are more than one `area_id` holds: the site is asked for
    /// anywhere.
    @Test func areasApartAskTheSiteForAnywhere() {
        let filter = SearchFilter(area: AreaFilter(prefectures: ["東京都", "大阪府"]))
        #expect(filter.siteAreaID == nil)
        #expect(filter.holdsArea)
    }

    /// Prefectures held here read nothing again; the site's area does.
    @Test func onlyWhatTheSiteIsAskedReadsAgain() {
        let tokyo = SearchFilter(area: AreaFilter(prefectures: ["東京都"]))
        let kanagawa = SearchFilter(area: AreaFilter(prefectures: ["神奈川県"]))
        let osaka = SearchFilter(area: AreaFilter(prefectures: ["大阪府"]))
        #expect(tokyo.reading == kanagawa.reading)
        #expect(tokyo.reading != osaka.reading)
    }

    // MARK: - When

    /// Days picked are held here, and a listing in date order is read past
    /// the days in front of them and stops after them, either way round.
    @Test func aRangeOfDaysSkipsWhatIsBeforeItAndStopsAfterIt() {
        let reader = Calendar.gregorian()
        func day(_ offset: Int) -> CalendarDay {
            CalendarDay(reader.date(byAdding: .day, value: offset, to: reader.startOfDay(for: .now))!, in: reader)
        }
        let filter = SearchFilter(date: .days(day(5) ... day(20)))
        let later = Fixtures.event(id: "later", date: Fixtures.day(fromToday: 30))
        #expect(filter.holdsRows)
        #expect(filter.matches(ahead, in: nil))
        #expect(!filter.matches(past, in: nil))
        #expect(!filter.matches(later, in: nil))

        #expect(filter.comesBeforeMatches(past, reading: .oldestFirst))
        #expect(filter.comesAfterMatches(later, reading: .oldestFirst))
        #expect(filter.comesBeforeMatches(later, reading: .newestFirst))
        #expect(filter.comesAfterMatches(past, reading: .newestFirst))
        #expect(!filter.comesBeforeMatches(ahead, reading: .newestFirst))
    }

    /// A span from today runs from today on Search, whose listing reaches
    /// back: the next week is not every week gone.
    @Test func aSpanRunsFromTodayOnSearch() {
        let filter = SearchFilter(date: .next(.month))
        #expect(filter.matches(ahead, in: nil))
        #expect(!filter.matches(past, in: nil))
    }
}
