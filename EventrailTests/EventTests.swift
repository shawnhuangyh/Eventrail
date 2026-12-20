import Foundation
import Testing
@testable import Eventrail

struct EventTests {
    // MARK: - Reading the published clock in the hall's zone

    @Test func publishedInAnotherZoneKeepsTheWallClock() throws {
        let tokyo = Fixtures.event(date: Fixtures.date(2027, 5, 9),
                                   doorsOpen: Fixtures.date(2027, 5, 9, 17, 0),
                                   startsAt: Fixtures.date(2027, 5, 9, 18, 0))
        let taipei = tokyo.published(in: Fixtures.taipei)

        #expect(taipei.timeZone == Fixtures.taipei)
        // 18:00 at the hall is 18:00 in Taipei, an hour after 18:00 in Tokyo.
        #expect(taipei.startsAt == Fixtures.date(2027, 5, 9, 18, 0, in: Fixtures.taipei))
        #expect(taipei.doorsOpen == Fixtures.date(2027, 5, 9, 17, 0, in: Fixtures.taipei))
        #expect(taipei.date == Fixtures.date(2027, 5, 9, in: Fixtures.taipei))
        let start = try #require(taipei.startsAt)
        #expect(start.timeIntervalSince(try #require(tokyo.startsAt)) == 3600)
        #expect(taipei.endsAt == nil)
    }

    @Test func publishedInTheSameZoneIsUnchanged() {
        let event = Fixtures.event(startsAt: Fixtures.date(2027, 5, 9, 18, 0))
        #expect(event.published(in: Fixtures.tokyo) == event)
    }

    @Test func offsetLineNamesTheOffsetNotAPlace() {
        let event = Fixtures.event(startsAt: Fixtures.date(2027, 5, 9, 18, 0))
        let line = event.offsetLine(in: Fixtures.tokyo)
        #expect(line.contains("9"))
        #expect(!line.contains("Japan"))
    }

    // MARK: - Merging a fresh import

    @Test func aListRowDoesNotBlankWhatTheEventPageSupplied() {
        let detailed = Fixtures.event(
            venueDetail: "東京都千代田区 · 14,471人", venueAddress: "東京都千代田区",
            startsAt: Fixtures.date(2027, 5, 9, 18, 0), performers: ["A"],
            summary: "概要", isDetailed: true, detailFormat: 1)
        let row = Fixtures.event(title: "Renamed")

        let merged = detailed.merging(row)
        #expect(merged.title == "Renamed")
        #expect(merged.venueAddress == "東京都千代田区")
        #expect(merged.venueDetail == "東京都千代田区 · 14,471人")
        #expect(merged.startsAt == Fixtures.date(2027, 5, 9, 18, 0))
        #expect(merged.performers.map(\.name) == ["A"])
        #expect(merged.summary == "概要")
        #expect(merged.isDetailed)
        #expect(merged.detailFormat == 1)
    }

    /// The account's list says only that the event is on another day: until
    /// its page is read again, its clocks are that day's, not the old one's.
    @Test func aListRowOnAnotherDayTakesTheClocksWithIt() {
        let detailed = Fixtures.event(
            date: Fixtures.date(2099, 5, 9), doorsOpen: Fixtures.date(2099, 5, 9, 22, 0),
            startsAt: Fixtures.date(2099, 5, 9, 23, 0), endsAt: Fixtures.date(2099, 5, 10, 5, 0),
            isDetailed: true, detailFormat: Event.currentDetailFormat)

        let merged = detailed.merging(Fixtures.event(date: Fixtures.date(2099, 6, 1)))
        #expect(merged.date == Fixtures.date(2099, 6, 1))
        #expect(merged.doorsOpen == Fixtures.date(2099, 6, 1, 22, 0))
        #expect(merged.startsAt == Fixtures.date(2099, 6, 1, 23, 0))
        #expect(merged.endsAt == Fixtures.date(2099, 6, 2, 5, 0))
        #expect(merged.isOwedRead && !merged.isFullyDetailed)

        // Another row saying the same leaves it owed; its page settles it.
        let again = merged.merging(Fixtures.event(date: Fixtures.date(2099, 6, 1)))
        #expect(again == merged)
        let read = again.merging(Fixtures.event(
            date: Fixtures.date(2099, 6, 1), startsAt: Fixtures.date(2099, 6, 1, 18, 0),
            isDetailed: true, detailFormat: Event.currentDetailFormat))
        #expect(read.startsAt == Fixtures.date(2099, 6, 1, 18, 0))
        #expect(read.endsAt == nil)
        #expect(!read.isOwedRead && read.isFullyDetailed)
    }

    /// The hall's own clock is what moves, wherever the hall is.
    @Test func aListRowOnAnotherDayKeepsAHallAbroadOnItsClock() {
        let placed = Fixtures.event(date: Fixtures.date(2099, 5, 9), startsAt: Fixtures.date(2099, 5, 9, 18, 0),
                                    isDetailed: true, detailFormat: 1).published(in: Fixtures.taipei)
        let merged = placed.merging(Fixtures.event(date: Fixtures.date(2099, 5, 10)))
        #expect(merged.timeZone == Fixtures.taipei)
        #expect(merged.startsAt == Fixtures.date(2099, 5, 10, 18, 0, in: Fixtures.taipei))
        // And a row on the same day moves nothing.
        let same = placed.merging(Fixtures.event(date: Fixtures.date(2099, 5, 9)))
        #expect(same.startsAt == placed.startsAt && !same.isOwedRead)
    }

    /// Moved to another hall, an event keeps nothing of the old one's: its
    /// address placed the new hall on the map, and its id opened the old
    /// hall's page.
    @Test func aListRowInAnotherHallDropsTheOldHallsAddress() throws {
        let page = EventernotePagesTests.eventPage.replacing("2027-05-09", with: "2099-05-09")
        let read = try #require(EventernotePages.event(in: page, id: "1"))
        #expect(read.placeID == 1234)
        #expect(read.merging(Fixtures.event(venue: "日本武道館", date: Fixtures.date(2099, 5, 9))).placeID == nil)

        let detailed = Fixtures.event(venue: "日本武道館", venueDetail: "東京都千代田区 · 14,471人",
                                      venueAddress: "東京都千代田区", date: Fixtures.date(2099, 5, 9),
                                      isDetailed: true, detailFormat: Event.currentDetailFormat)

        let moved = detailed.merging(Fixtures.event(venue: "Kアリーナ横浜", date: Fixtures.date(2099, 5, 9)))
        #expect(moved.venue == "Kアリーナ横浜")
        #expect(moved.venueAddress == nil && moved.venueDetail == nil)
        #expect(moved.isOwedRead)

        // The same hall spaced another way is the same hall.
        let respaced = detailed.merging(Fixtures.event(venue: "日本 武道館", date: Fixtures.date(2099, 5, 9)))
        #expect(respaced.venueAddress == "東京都千代田区")
        #expect(!respaced.isOwedRead)
    }

    /// A hall renamed since is printed on every event it ever held, and no
    /// refresh reads a past event's page again for its address.
    @Test func aPastEventsHallUnderAnotherNameKeepsItsAddress() {
        let detailed = Fixtures.event(venue: "渋谷公会堂", venueAddress: "東京都渋谷区",
                                      date: Fixtures.date(2016, 5, 9), isDetailed: true, detailFormat: 1)
        let merged = detailed.merging(Fixtures.event(venue: "LINE CUBE SHIBUYA", date: Fixtures.date(2016, 5, 9)))
        #expect(merged.venue == "LINE CUBE SHIBUYA")
        #expect(merged.venueAddress == "東京都渋谷区")
        #expect(!merged.isOwedRead)
    }

    /// A list row bills names alone and shows a list's flyer: over a copy
    /// read from the page, which links each name to its performer, the page's
    /// stand — or every refresh wrote the row twice, and an event past its
    /// day lost its links for good.
    @Test func aListingRowLeavesThePagesBillAndFlyer() {
        let detailed = Fixtures.event(
            linked: [Performer(name: "A", actorID: 7)],
            imageURL: URL(string: "https://eventernote.s3.amazonaws.com/images/events/300001.jpg"),
            isDetailed: true, detailFormat: 1)
        let row = Fixtures.event(
            title: "Renamed", performers: ["A"],
            imageURL: URL(string: "https://eventernote.s3.amazonaws.com/images/events/300001_s.jpg"))

        let merged = detailed.merging(row)
        #expect(merged.title == "Renamed")
        #expect(merged.performers == [Performer(name: "A", actorID: 7)])
        #expect(merged.imageURL == detailed.imageURL)

        // Over another row, the newer row's stand as they always did.
        let older = Fixtures.event(performers: ["B"], imageURL: URL(string: "https://example.com/old.jpg"))
        let rows = older.merging(row)
        #expect(rows.performers.map(\.name) == ["A"])
        #expect(rows.imageURL == row.imageURL)
    }

    /// The page no longer prints a start time or a 概要: a fresh read of it
    /// says so, where a listing row would have said nothing.
    @Test func aReadOfThePageClearsWhatThePageNoLongerPrints() {
        let held = Fixtures.event(
            venueAddress: "東京都千代田区", startsAt: Fixtures.date(2027, 5, 9, 18, 0),
            endsAt: Fixtures.date(2027, 5, 9, 21, 0), performers: ["A"],
            summary: "S席 9,000円", isDetailed: true, detailFormat: 1)
        let page = Fixtures.event(isDetailed: true, detailFormat: 1)

        let merged = held.merging(page)
        #expect(merged.startsAt == nil)
        #expect(merged.endsAt == nil)
        #expect(merged.summary == nil)
        #expect(merged.performers.isEmpty)
        // From the hall's own page, whose failure an import shrugs off.
        #expect(merged.venueAddress == "東京都千代田区")
    }

    @Test func aReimportDoesNotPutAHallAbroadBackOnTokyoTime() {
        let placed = Fixtures.event(startsAt: Fixtures.date(2027, 5, 9, 18, 0))
            .published(in: Fixtures.taipei)
        let reimported = Fixtures.event(startsAt: Fixtures.date(2027, 5, 9, 18, 30))

        let merged = placed.merging(reimported)
        #expect(merged.timeZone == Fixtures.taipei)
        #expect(merged.startsAt == Fixtures.date(2027, 5, 9, 18, 30, in: Fixtures.taipei))
    }

    // MARK: - How much of the page was read

    @Test(arguments: [
        (false, nil as Int?, false),
        (true, nil, false),
        (true, 0, false),
        (true, Event.currentDetailFormat, true),
    ])
    func fullyDetailedNeedsTheCurrentFormat(detailed: Bool, format: Int?, expected: Bool) {
        let event = Fixtures.event(isDetailed: detailed, detailFormat: format)
        #expect(event.isFullyDetailed == expected)
    }

    // MARK: - A read that found nothing new

    /// Opening an event reads its page again; finding it as it was is not a
    /// change, whatever hour the read and the old edit date carry.
    @Test func aReadThatFoundNothingNewIsTheSameRead() {
        var held = Fixtures.event(startsAt: Fixtures.date(2027, 5, 9, 18), isDetailed: true, detailFormat: 3)
        held.editedAt = Fixtures.date(2027, 2, 1, 14, 37)
        held.readAt = Fixtures.date(2027, 5, 1, 14, 37)
        var read = held
        read.editedAt = Fixtures.date(2027, 2, 1)
        read.readAt = Fixtures.date(2027, 5, 2, 9, 5)
        #expect(read.isSameRead(as: held))

        var moved = read
        moved.startsAt = Fixtures.date(2027, 5, 9, 18, 30)
        #expect(!moved.isSameRead(as: held))
        var edited = read
        edited.editedAt = Fixtures.date(2027, 4, 30)
        #expect(!edited.isSameRead(as: held))
    }

    // MARK: - Where the event stands

    @Test func sortDatePrefersTheStartTime() {
        let start = Fixtures.date(2027, 5, 9, 18, 0)
        #expect(Fixtures.event(startsAt: start).sortDate == start)
        #expect(Fixtures.event().sortDate == Fixtures.date(2027, 5, 9))
    }

    @Test func daysAwayCountsWrittenDates() {
        #expect(Fixtures.event(date: Fixtures.day(fromToday: 0)).daysAway == 0)
        #expect(Fixtures.event(date: Fixtures.day(fromToday: 1)).daysAway == 1)
        #expect(Fixtures.event(date: Fixtures.day(fromToday: 30)).daysAway == 30)
        #expect(Fixtures.event(date: Fixtures.day(fromToday: -1)).daysAway == nil)
    }

    @Test func isUpcomingUntilItsDayIsOver() {
        #expect(Fixtures.event(date: Fixtures.day(fromToday: 1)).isUpcoming)
        #expect(!Fixtures.event(date: Fixtures.day(fromToday: -2)).isUpcoming)
    }

    @Test func isUpcomingAnywhereUntilTheLastZoneLeavesItsDay() {
        // 9 May on Tokyo time: over there at 15:00 GMT on the 9th, and not
        // over everywhere until 12:00 GMT on the 10th — the morning of the
        // 9th in Los Angeles is when Tokyo's day ends.
        let event = Fixtures.event(date: Fixtures.date(2027, 5, 9))
        let gmt = TimeZone.gmt
        #expect(event.isUpcomingAnywhere(asOf: Fixtures.date(2027, 5, 9, 16, in: gmt)))
        #expect(event.isUpcomingAnywhere(asOf: Fixtures.date(2027, 5, 10, 11, 59, in: gmt)))
        #expect(!event.isUpcomingAnywhere(asOf: Fixtures.date(2027, 5, 10, 12, in: gmt)))
    }

}
