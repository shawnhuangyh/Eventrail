import Foundation
import Testing
@testable import Eventrail

/// ``HeardSongs`` and ``SongName``.
struct HeardSongsTests {
    private typealias Song = ApplePlaylist.Song

    /// The events, one a month from January 2025 on.
    private func event(_ month: Int) -> Event {
        Fixtures.event(id: "\(month)", venue: "会場", date: Fixtures.date(2025, month, 1))
    }

    private func show(_ month: Int, _ setLists: [Song]...) -> HeardSongs.Show {
        HeardSongs.Show(event: event(month),
                        playlists: setLists.map { ApplePlaylist(name: "セットリスト", curator: nil, artwork: nil, songs: $0) })
    }

    private func song(_ title: String, _ artist: String = "バンド", page: String? = nil,
                      recording: String? = nil) -> Song {
        Song(title: title, artist: artist, page: page.flatMap(URL.init), recording: recording)
    }

    // MARK: - Counting

    @Test func aSongIsCountedAtEveryEventItWasPlayedAt() {
        let heard = HeardSongs([
            show(1, [song("A"), song("B")]),
            show(2, [song("B"), song("C")]),
            show(3, [song("B")]),
        ])
        #expect(heard.songs.map(\.title) == ["B", "C", "A"])
        #expect(heard.songs.map(\.count) == [3, 1, 1])
        #expect(heard.songs[0].events.map(\.id) == ["3", "2", "1"])
        #expect(heard.heard == 5)
        #expect(heard.setLists == 3)
    }

    /// In whichever version: it was heard again.
    @Test func aSongPlayedAgainAtTheEncoreIsCountedAgain() {
        let heard = HeardSongs([
            show(1, [song("A"), song("B"), song("B (Acoustic)")]),
            show(2, [song("A"), song("B"), song("A"), song("A")]),
        ])
        #expect(heard.songs.map(\.title) == ["A", "B"])
        #expect(heard.songs.map(\.count) == [4, 3])
        #expect(heard.songs.map { $0.events.map(\.id) } == [["2", "1"], ["2", "1"]])
        #expect(heard.artists.map(\.count) == [7])
        #expect(heard.heard == 7)
    }

    /// Three times at one event is more than once at each of two.
    @Test func theRankingIsByTimesHeardRatherThanByEvents() {
        let heard = HeardSongs([
            show(1, [song("Often"), song("Often"), song("Often")]),
            show(2, [song("Twice")]),
            show(3, [song("Twice")]),
        ])
        #expect(heard.songs.map(\.title) == ["Often", "Twice"])
        #expect(heard.songs.map(\.count) == [3, 2])
    }

    /// Two accounts of one show: the one that has a song more often is right.
    @Test func twoSetListsOfOneEventAreNotAddedUp() {
        let heard = HeardSongs([show(1, [song("A"), song("B"), song("A")], [song("A"), song("B"), song("C")])])
        #expect(heard.songs.map(\.title) == ["A", "B", "C"])
        #expect(heard.songs.map(\.count) == [2, 1, 1])
        #expect(heard.heard == 4)
        #expect(heard.setLists == 2)
    }

    /// Equals stand latest heard first, then in the order they were played —
    /// in whatever order the events came.
    @Test func equalsStandByWhenTheyWereLastHeard() {
        let heard = HeardSongs([
            show(1, [song("Old")]),
            show(6, [song("Second"), song("Third")]),
            show(9, [song("First")]),
        ])
        #expect(heard.songs.map(\.title) == ["First", "Second", "Third", "Old"])
    }

    @Test func anEventWithNothingReadCountsForNothing() {
        let heard = HeardSongs([show(1), show(2, [])])
        #expect(heard.songs.isEmpty)
        #expect(heard.artists.isEmpty)
        #expect(heard.heard == 0)
        #expect(heard.setLists == 1)
    }

    // MARK: - Which time it was

    /// Counted on from the events before, whatever order they come in, and at
    /// an encore from the same show.
    @Test func aSongIsNumberedByTheTimesItWasHeard() {
        let heard = HeardSongs([
            show(3, [song("A"), song("C"), song("C (Acoustic)"), song("B")]),
            show(1, [song("A"), song("B")]),
            show(2, [song("A"), song("A")]),
        ])
        #expect(heard.times["1"] == [[1, 1]])
        #expect(heard.times["2"] == [[2, 3]])
        #expect(heard.times["3"] == [[4, 1, 2, 2]])
        #expect(heard.firsts == ["1": 2, "2": 0, "3": 1])
        // A song's last time is its count.
        #expect(heard.songs.map(\.count) == [4, 2, 2])
    }

    /// Each is numbered on its own, and the event after goes on from the one
    /// that had the song more often.
    @Test func twoSetListsOfOneEventAreNumberedApart() {
        let heard = HeardSongs([
            show(1, [song("A"), song("A")], [song("A"), song("B")]),
            show(2, [song("A"), song("B")]),
        ])
        #expect(heard.times["1"] == [[1, 2], [1, 1]])
        #expect(heard.times["2"] == [[3, 2]])
        #expect(heard.firsts == ["1": 2, "2": 0])
    }

    /// Joined by an event that comes after both, so neither is new there.
    @Test func versionsJoinedLaterAreNumberedAsOneSong() {
        let heard = HeardSongs([
            show(1, [song("夢", "いのり", recording: "JP1")]),
            show(2, [song("Yume", "Inori", recording: "JP2")]),
            show(3, [song("夢", "いのり", recording: "JP2")]),
        ])
        #expect(heard.times == ["1": [[1]], "2": [[2]], "3": [[3]]])
        #expect(heard.firsts == ["1": 1, "2": 0, "3": 0])
    }

    /// Each song on a set list is found among those counted, at an encore and
    /// on a second set list too, with the events since.
    @Test func aSongOnASetListIsFoundAmongThoseCounted() {
        let heard = HeardSongs([
            show(1, [song("A"), song("B"), song("A (Acoustic)")], [song("B"), song("C")]),
            show(2, [song("B")]),
            show(3, [song("B"), song("D")]),
        ])
        #expect(heard.played["1"]?.map { $0.map { heard.songs[$0].title } } == [["A", "B", "A"], ["B", "C"]])
        #expect(heard.played["3"]?.map { $0.map { heard.songs[$0].title } } == [["B", "D"]])
        #expect(heard.played["1"]?[0][1] == heard.played["2"]?[0][0])
        #expect(heard.songs.first { $0.title == "B" }?.events.map(\.id) == ["3", "2", "1"])
    }

    /// Found under the one song they turned out to be.
    @Test func versionsJoinedLaterAreFoundAsOneSong() {
        let heard = HeardSongs([
            show(1, [song("夢", "いのり", recording: "JP1")]),
            show(2, [song("X"), song("Yume", "Inori", recording: "JP2")]),
            show(3, [song("夢", "いのり", recording: "JP2")]),
        ])
        #expect(heard.songs.map(\.count) == [3, 1])
        #expect(heard.played == ["1": [[0]], "2": [[1, 0]], "3": [[0]]])
    }

    // MARK: - Which songs are one

    /// By the plainest of its titles, and the page of the one heard last.
    @Test func versionsAreOneSong() throws {
        let heard = HeardSongs([
            show(1, [song("BLACK SHOUT", page: "https://example.com/first")]),
            show(2, [song("BLACK SHOUT (2018 Remaster)")]),
            show(3, [song("ＢＬＡＣＫ ＳＨＯＵＴ -10th Anniv. ver.-", page: "https://example.com/last")]),
        ])
        let only = try #require(heard.songs.first)
        #expect(heard.songs.count == 1)
        #expect(only.count == 3)
        #expect(only.title == "BLACK SHOUT")
        #expect(only.page?.lastPathComponent == "last")
    }

    @Test func aVersionHeardAloneKeepsItsTitle() {
        #expect(HeardSongs([show(1, [song("A (Live)")])]).songs.map(\.title) == ["A (Live)"])
    }

    @Test func anotherBandsCoverIsItsOwnSong() {
        let heard = HeardSongs([show(1, [song("A", "バンド"), song("A", "別のバンド")])])
        #expect(heard.songs.count == 2)
    }

    /// Another country's catalog writes the title and the artist its own way.
    @Test func oneRecordingIsOneSongHoweverItIsWritten() {
        let heard = HeardSongs([
            show(1, [song("夢のつぼみ", "水瀬いのり", recording: "JP1")]),
            show(2, [song("Yume no Tsubomi", "Inori Minase", recording: "JP1")]),
        ])
        #expect(heard.songs.map(\.count) == [2])
        #expect(heard.artists.map(\.name) == ["Inori Minase"])
    }

    /// Two that had nothing in common until a third had the name of one and
    /// the recording of the other.
    @Test func versionsAreJoinedByOneBetweenThem() {
        let heard = HeardSongs([
            show(3, [song("Yume", "Inori", recording: "JP1"), song("夢", "いのり", recording: "JP2")]),
            show(2, [song("夢", "いのり", recording: "JP1")]),
            show(1, [song("Yume", "Inori"), song("夢", "いのり", recording: "JP2")]),
        ])
        #expect(heard.songs.count == 1)
        #expect(heard.songs.first?.events.map(\.id) == ["3", "2", "1"])
        // Both of the third's and of the first's were this one.
        #expect(heard.heard == 5)
    }

    @Test(arguments: [
        "Song (Live)", "Song [Live at 日本武道館]", "Song - Live", "Song -Live ver.-", "Song ～Live ver.～",
        "Song（ライブバージョン）", "Song (TV Size)", "SONG", "Song - 2018 Remaster", "Song (feat. 誰か) [Live]",
        " song ", "Ｓｏｎｇ",
    ])
    func aVersionIsTheSongItIsOf(_ title: String) {
        #expect(SongName.key(title: title, artist: "A") == SongName.key(title: "Song", artist: "A"))
    }

    /// What is in brackets is a part of the name where it names no version.
    @Test(arguments: [
        "Song (Reprise)", "Song -序章-", "Song ～夜明け～", "Song 2", "Live", "(Live)", "Song - Part 2", "Deliver (Olive)",
    ])
    func anyOtherTitleIsItsOwn(_ title: String) {
        let key = SongName.key(title: title, artist: "A")
        #expect(key != SongName.key(title: "Song", artist: "A"))
        #expect(key != SongName.key(title: "Deliver", artist: "A"))
        #expect(!key.hasPrefix("\n"))
    }

    // MARK: - By artist

    @Test func artistsAreCountedByTheirSongs() {
        let heard = HeardSongs([
            show(1, [song("A", "いのり"), song("B", "いのり"), song("X", "Liella!")]),
            show(2, [song("A", "いのり"), song("X", "Liella!")]),
            show(3, [song("Y", "Ｌｉｅｌｌａ！"), song("Z", "Liella!")]),
        ])
        #expect(heard.artists.map(\.name) == ["Liella!", "いのり"])
        #expect(heard.artists.map(\.songs) == [3, 2])
        #expect(heard.artists.map(\.count) == [4, 3])
        #expect(heard.artists[0].events.map(\.id) == ["3", "2", "1"])
        #expect(heard.artists[1].events.map(\.id) == ["2", "1"])
        #expect(heard.artists.reduce(0) { $0 + $1.count } == heard.heard)
    }
}
