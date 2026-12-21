import Foundation
import Testing
@testable import Eventrail

struct EditHistoryTests {
    private static func read(_ day: Int, _ hour: Int = 9) -> Date { Fixtures.date(2026, 11, day, hour) }

    /// An event's page as read `at`: its hour of doors and start, and its 概要.
    private func page(
        title: String = "Live", venue: String = "Hall", doors: Int? = nil, start: Int? = nil,
        zone: TimeZone = Fixtures.tokyo, performers: [String] = [], summary: String? = nil, at readAt: Date? = nil
    ) -> Event {
        var event = Fixtures.event(
            title: title, venue: venue, date: Fixtures.date(2027, 5, 9, in: zone),
            doorsOpen: doors.map { Fixtures.date(2027, 5, 9, $0, in: zone) },
            startsAt: start.map { Fixtures.date(2027, 5, 9, $0, in: zone) },
            timeZone: zone, performers: performers, summary: summary,
            isDetailed: true, detailFormat: Event.currentDetailFormat)
        event.readAt = readAt
        return event
    }

    private func version(_ event: Event) -> PageVersion {
        PageVersion(event, readAt: event.readAt ?? .now)
    }

    // MARK: - What makes a version

    @Test func aPageReadAgainUnchangedIsNoVersion() {
        var history = EditHistory()
        let first = history.add(version(page(start: 18, summary: "A\nB", at: Self.read(1))))
        let again = history.add(version(page(start: 18, summary: "A\nB", at: Self.read(2))))
        // Nor one laid out differently and no more.
        let spaced = history.add(version(page(start: 18, summary: "A  \n\nB\n", at: Self.read(3))))
        #expect([first, again, spaced] == [true, false, false])
        #expect(history.versions.map(\.readAt) == [Self.read(1)])
    }

    @Test func theSamePageOnItsHallsClockIsNoVersion() {
        var history = EditHistory()
        history.add(version(page(start: 18, at: Self.read(1))))
        let isNew = history.add(version(page(start: 18, zone: Fixtures.taipei, at: Self.read(2))))
        #expect(!isNew)
    }

    @Test func aPageEditedBackIsAVersionOfItsOwn() {
        let history = EditHistory([page(start: 18, at: Self.read(1)), page(start: 17, at: Self.read(2)),
                                   page(start: 18, at: Self.read(3))].map(version))
        #expect(history.versions.count == 3)
    }

    @Test func versionsAreFoldedTogetherInTheOrderTheyWereRead() {
        // A file that would not open, folded in beneath what was read since:
        // its last version is what the first read since found again.
        let history = EditHistory([page(start: 17, at: Self.read(5)), page(start: 18, at: Self.read(1)),
                                   page(start: 17, at: Self.read(3))].map(version))
        #expect(history.versions.map(\.readAt) == [Self.read(1), Self.read(3)])
    }

    @Test func aClockSetBackKeepsTheOrderOfTheReads() {
        var history = EditHistory()
        history.add(version(page(start: 18, at: Self.read(9))))
        history.add(version(page(start: 17, at: Self.read(2))))
        #expect(history.versions.last?.copy.startsAt?.hour == 17)
        // What was read last is still what the next read is held against.
        let isNew = history.add(version(page(start: 17, at: Self.read(3))))
        #expect(!isNew)
        #expect(EditHistory(history.versions) == history)
    }

    // MARK: - What each changed

    @Test func entriesSayWhatEachVersionChangedNewestFirst() throws {
        let last = page(title: "Live 【横浜】", doors: 16, start: 17, summary: "A\nC", at: Self.read(3))
        let history = EditHistory([page(summary: "A", at: Self.read(1)),
                                   page(doors: 17, start: 18, summary: "A", at: Self.read(2)), last].map(version))
        let entries = history.entries(of: last)
        #expect(entries.map(\.version.readAt) == [Self.read(3), Self.read(2), Self.read(1)])
        #expect(entries.map(\.count) == [4, 2, 0])
        #expect(entries[0].changes?.changes == [.time(.doorsOpen), .time(.startsAt),
                                                .title(was: "Live", now: "Live 【横浜】")])
        #expect(entries[0].summary?.added == 1)
        #expect(entries[0].previous?.readAt == Self.read(2))
        #expect(entries[1].summary == nil)
        let oldest = try #require(entries.last)
        #expect(oldest.previous == nil && oldest.changes == nil && oldest.summary == nil)
    }

    @Test func anOlderVersionPrintsItsOwnTimesNotTheEventsNow() throws {
        let now = page(start: 20, at: Self.read(3))
        let history = EditHistory([page(start: 18, at: Self.read(1)), page(start: 19, at: Self.read(2)), now].map(version))
        let changes = try #require(history.entries(of: now)[1].changes)
        let (was, became) = changes.shown(on: .venue)
        #expect(was.startsAt == Fixtures.date(2027, 5, 9, 18))
        #expect(became.startsAt == Fixtures.date(2027, 5, 9, 19))
    }

    @Test func aHallSincePlacedAbroadPutsItsVersionsOnItsClock() throws {
        // Read on Tokyo time, as every page is until its hall is placed.
        let history = EditHistory([page(start: 18, at: Self.read(1)), page(start: 19, at: Self.read(2))].map(version))
        let placed = page(start: 19, zone: Fixtures.taipei)
        let (was, now) = try #require(history.entries(of: placed)[0].changes).shown(on: .venue)
        #expect(was.startsAt == Fixtures.date(2027, 5, 9, 18, in: Fixtures.taipei))
        #expect(now.startsAt == Fixtures.date(2027, 5, 9, 19, in: Fixtures.taipei))
    }

    @Test func aHallSinceReplacedKeepsTheClockItWasReadOn() throws {
        let moved = page(venue: "台北", start: 19, zone: Fixtures.taipei, at: Self.read(2))
        let history = EditHistory([page(start: 18, at: Self.read(1)), moved].map(version))
        let (was, now) = try #require(history.entries(of: moved)[0].changes).shown(on: .venue)
        #expect(was.startsAt == Fixtures.date(2027, 5, 9, 18))
        #expect(now.startsAt == Fixtures.date(2027, 5, 9, 19, in: Fixtures.taipei))
    }

    @Test func namesBilledAndNamesDroppedAreTwoChanges() throws {
        let read = page(performers: ["A", "B"]), now = page(performers: ["A", "C"])
        let changes = try #require(ListingChanges(from: ListingCopy(read), to: now))
        #expect(changes.changes.count == 1)
        #expect(changes.count == 2)
        #expect(try #require(ListingChanges(from: ListingCopy(page(performers: ["A"])), to: now)).count == 1)
    }

    // MARK: - What is kept

    private func folder() -> URL {
        FileManager.default.temporaryDirectory
            .appending(path: "EditHistoryTests-\(UUID().uuidString)", directoryHint: .isDirectory)
    }

    @MainActor @Test func versionsAreReadBackFromTheirFile() async throws {
        let folder = folder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let kept = EditHistories(directory: folder)
        kept.record(page(start: 18, summary: "A", at: Self.read(1)))
        kept.record(page(start: 17, summary: "A", at: Self.read(2)))
        await kept.settled()

        let read = EditHistories(directory: folder)
        #expect(read.history(of: "1") == kept.history(of: "1"))
        #expect(read.history(of: "1")?.versions.count == 2)
        #expect(read.history(of: "2") == nil)
    }

    @MainActor @Test func onlyAPageReadWholeIsAVersion() {
        let kept = EditHistories(persists: false)
        kept.record(Fixtures.event(title: "A row of a listing"))
        #expect(kept.history(of: "1") == nil)
    }

    @MainActor @Test func clearingForgetsTheHistoriesNotYetOpenedToo() async throws {
        let folder = folder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let before = EditHistories(directory: folder)
        before.record(page(at: Self.read(1)))
        await before.settled()

        let kept = EditHistories(directory: folder)
        kept.clear()
        #expect(kept.history(of: "1") == nil)
        #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path(percentEncoded: false)).isEmpty)
    }

    @MainActor @Test func anIDThatIsNoNumberNamesNoFile() async throws {
        let folder = folder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let kept = EditHistories(directory: folder)
        let event = Fixtures.event(id: "../1", isDetailed: true, detailFormat: Event.currentDetailFormat)
        kept.record(event)
        await kept.settled()
        #expect(kept.history(of: "../1")?.versions.count == 1)
        #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path(percentEncoded: false)).isEmpty)
    }

    // MARK: - Through the store

    @MainActor private func store() -> EventStore {
        EventStore(database: LibraryDatabase(at: .memory, syncing: false), libraryFile: nil, calendar: nil,
                   venues: nil, pageReads: nil, editHistories: EditHistories(persists: false),
                   accountEvents: nil, readCopies: nil)
    }

    @MainActor @Test func everyReadOfAPageThatSaysSomethingNewIsAVersion() {
        let store = store()
        let event = page(start: 18)
        #expect(store.editHistory(of: event) == nil)
        store.apply(page(start: 18, at: Self.read(1)), asked: .now)
        store.apply(page(start: 18, at: Self.read(2)), asked: .now)
        store.apply(page(start: 17, at: Self.read(3)), asked: .now)
        #expect(store.editHistory(of: event)?.versions.map(\.readAt) == [Self.read(1), Self.read(3)])
    }

    @MainActor @Test func deleteAllForgetsTheHistories() {
        let store = store()
        store.apply(page(at: Self.read(1)), asked: .now)
        store.removeAllEvents()
        #expect(store.editHistory(of: page()) == nil)
    }
}
