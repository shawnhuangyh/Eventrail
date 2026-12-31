import Foundation
import Testing
@testable import Eventrail

/// ``PassportFirsts``.
struct PassportFirstsTests {
    private func event(_ id: String, _ year: Int, _ venue: String, address: String? = nil) -> Event {
        Fixtures.event(id: id, venue: venue, venueAddress: address, date: Fixtures.date(year, 5, 1))
    }

    @Test func aHallAndAPrefectureAreNewOnce() throws {
        let events = [
            event("a", 2024, "日本武道館", address: "東京都千代田区北の丸公園2-3"),
            event("b", 2025, "日本武道館", address: "東京都千代田区北の丸公園2-3"),
            event("c", 2025, "東京ドーム", address: "東京都文京区後楽1-3-61"),
            event("d", 2025, "大阪城ホール", address: "大阪府大阪市中央区大阪城3-1"),
            event("e", 2025, "大阪城ホール", address: "大阪府大阪市中央区大阪城3-1"),
            event("f", 2026, "横浜アリーナ", address: "神奈川県横浜市港北区新横浜3-10"),
        ]
        let firsts = try #require(PassportFirsts(in: 2025, attended: events))
        #expect(firsts.venues == 2)
        #expect(firsts.prefectures == 1)
        #expect(firsts.songs == 0)
    }

    /// Everything is new to a record that reaches no further back, which says
    /// nothing of the year; and a year of places all known has nothing to say.
    @Test func neitherTheFirstYearNorOneWithNothingNewHasAny() {
        let events = [event("a", 2024, "日本武道館"), event("b", 2025, "日本武道館")]
        #expect(PassportFirsts(in: 2024, attended: events, songs: ["a": 12]) == nil)
        #expect(PassportFirsts(in: 2025, attended: events) == nil)
    }

    /// The earlier event's page was never read; the later one's says the hall
    /// is in Tokyo, and so that the reader had been there.
    @Test func aHallsPrefectureIsKnownFromAnyOfItsEvents() throws {
        let events = [
            event("a", 2024, "日本武道館"),
            event("b", 2025, "東京ドーム", address: "東京都文京区後楽1-3-61"),
            event("c", 2026, "日本武道館", address: "東京都千代田区北の丸公園2-3"),
        ]
        let firsts = try #require(PassportFirsts(in: 2025, attended: events))
        #expect(firsts.venues == 1)
        #expect(firsts.prefectures == 0)
    }

    /// The year's own event was never read; a later one at its hall says the
    /// year was the first in Osaka.
    @Test func aHallNewThatYearIsPlacedByAnyOfItsEvents() throws {
        let events = [
            event("a", 2024, "日本武道館", address: "東京都千代田区北の丸公園2-3"),
            event("b", 2025, "大阪城ホール"),
            event("c", 2026, "大阪城ホール", address: "大阪府大阪市中央区大阪城3-1"),
        ]
        let firsts = try #require(PassportFirsts(in: 2025, attended: events))
        #expect(firsts.venues == 1)
        #expect(firsts.prefectures == 1)
    }

    @Test func aStreamIsNoHall() {
        let events = [event("a", 2024, "日本武道館"), event("b", 2025, "!_国内外各所 (ライブビューイング等)")]
        #expect(PassportFirsts(in: 2025, attended: events) == nil)
    }

    @Test func songsAreTheYearsOwnAndCanBeLeftOut() throws {
        let events = [event("a", 2024, "日本武道館"), event("b", 2025, "日本武道館"), event("c", 2025, "日本武道館")]
        let firsts = try #require(PassportFirsts(in: 2025, attended: events, songs: ["a": 20, "b": 5, "c": 2]))
        #expect(firsts.songs == 7)
        #expect(firsts.withoutSongs == nil)
        // No set list is kept from before the year.
        #expect(PassportFirsts(in: 2025, attended: events, songs: ["b": 25, "c": 2]) == nil)
    }
}

/// ``PassportCardImage``.
struct PassportCardImageTests {
    @Test func aPictureTooLongIsDrawnSmallerInWholePixels() {
        let short = PassportCardImage.fitting(CGSize(width: 400, height: 1200))
        #expect(short.scale == 3)
        #expect(short.size == CGSize(width: 400, height: 1200))

        let long = PassportCardImage.fitting(CGSize(width: 400, height: 2801))
        let across = long.size.width * long.scale, down = long.size.height * long.scale
        #expect(long.scale < 3)
        #expect(down < 8192)
        #expect(long.size.height >= 2801)
        #expect(abs(across - across.rounded()) < 0.001)
        #expect(abs(down - down.rounded()) < 0.001)
    }

    /// Shown whole before it is sent, unless that left too little to read of
    /// it: then as wide as the room, and scrolled through.
    @Test func aLongPictureIsScrolledThroughRatherThanShrunk() {
        let room = CGSize(width: 320, height: 500)
        let short = PassportCardImage.preview(of: CGSize(width: 400, height: 400), in: room)
        #expect(!short.isScrolled)
        #expect(short.fit == 0.8)
        let taller = PassportCardImage.preview(of: CGSize(width: 400, height: 800), in: room)
        #expect(!taller.isScrolled)
        #expect(taller.fit == 0.625)
        let long = PassportCardImage.preview(of: CGSize(width: 400, height: 1700), in: room)
        #expect(long.isScrolled)
        #expect(long.fit == 0.8)
        // Never up past its own size.
        #expect(PassportCardImage.preview(of: CGSize(width: 200, height: 200), in: room).fit == 1)
    }
}
