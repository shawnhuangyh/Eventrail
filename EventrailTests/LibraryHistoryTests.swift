import Foundation
import SwiftData
import Testing
@testable import Eventrail

/// What an import from iCloud is taken to have brought. The mirror is stood in
/// for by a second context over the same file, signing as Core Data's does.
@MainActor
struct LibraryHistoryTests {
    private let container: ModelContainer
    private var own: ModelContext { container.mainContext }
    private let mirror: ModelContext

    init() throws {
        let folder = URL.temporaryDirectory.appending(path: "history-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        container = try ModelContainer(for: LibraryDatabase.schema, configurations: ModelConfiguration(
            "Library", schema: LibraryDatabase.schema, url: folder.appending(path: "Library.store"), cloudKitDatabase: .none))
        mirror = ModelContext(container)
        container.mainContext.author = LibraryHistory.author
        mirror.author = LibraryHistory.importAuthor
    }

    private func write(_ id: String, in context: ModelContext) throws {
        context.insert(LibraryEntry(eventID: id))
        try context.save()
    }

    /// Whether an import ending at `end` is taken for news. A step of its
    /// own, since `#expect` cannot call what changes the history.
    private func isNews(_ history: inout LibraryHistory, endedAt end: Date = .now) -> Bool {
        history.hasNews(ofImportEndedAt: end, in: own)
    }

    /// Begun as if everything so far had been written well before.
    private func begin(_ history: inout LibraryHistory) {
        history.begin(at: .now.addingTimeInterval(LibraryHistory.margin))
    }

    /// A history that has read everything so far, an import among it.
    private func begun() throws -> LibraryHistory {
        try write("before", in: mirror)
        var history = LibraryHistory()
        begin(&history)
        return history
    }

    @Test func anImportThatBroughtNothingIsNoNews() throws {
        var history = try begun()
        let answer1 = isNews(&history)
        #expect(!answer1)
        let answer2 = isNews(&history)
        #expect(!answer2)
    }

    @Test func whatAnImportBroughtIsNewsOnce() throws {
        var history = try begun()
        try write("1", in: mirror)
        let answer1 = isNews(&history)
        #expect(answer1)
        let answer2 = isNews(&history)
        #expect(!answer2)

        // A change to a row and a row taken out, as well as a new one.
        let row = try #require(try mirror.fetch(FetchDescriptor<LibraryEntry>()).first { $0.eventID == "1" })
        row.inLibrary = true
        try mirror.save()
        let answer3 = isNews(&history)
        #expect(answer3)
        mirror.delete(row)
        try mirror.save()
        let answer4 = isNews(&history)
        #expect(answer4)
        let answer5 = isNews(&history)
        #expect(!answer5)
    }

    @Test func whatThisAppWroteIsNoNews() throws {
        var history = try begun()
        try write("mine", in: own)
        let answer1 = isNews(&history)
        #expect(!answer1)
        // Nor does it hide what came beside it.
        try write("theirs", in: mirror)
        try write("mine too", in: own)
        let answer2 = isNews(&history)
        #expect(answer2)
    }

    /// Signed by nobody, as every build before this one wrote: whose it is is
    /// not known.
    @Test func whatNobodySignedIsNews() throws {
        var history = try begun()
        let unsigned = ModelContext(container)
        try write("1", in: unsigned)
        let answer1 = isNews(&history)
        #expect(answer1)
    }

    /// Written while the next import was still going on: found now, and again
    /// as that one ends, by when its rows have reached the context.
    @Test func whatIsWrittenAfterAnImportEndedIsLeftForTheNext() throws {
        var history = try begun()
        let ended = Date.now
        Thread.sleep(forTimeInterval: 0.02)
        try write("next", in: mirror)
        let answer1 = isNews(&history, endedAt: ended)
        #expect(answer1)
        let answer2 = isNews(&history)
        #expect(answer2)
        let answer3 = isNews(&history)
        #expect(!answer3)
    }

    @Test func everythingIsNewsUntilTheHistoryHasShownAnImport() throws {
        let unsigned = ModelContext(container)
        try write("older build", in: unsigned)
        try write("mine", in: own)
        var history = LibraryHistory()
        begin(&history)
        let answer1 = isNews(&history)
        #expect(answer1)
        let answer2 = isNews(&history)
        #expect(answer2)
        try write("1", in: mirror)
        let answer3 = isNews(&history)
        #expect(answer3)
        let answer4 = isNews(&history)
        #expect(!answer4)
    }

    @Test func everythingIsNewsWhereNothingHasBeenRead() throws {
        try write("1", in: mirror)
        var history = LibraryHistory()
        let answer1 = isNews(&history)
        #expect(answer1)
    }

    /// What is dated just before the rows were read may have landed just
    /// after, and is read once more.
    @Test func whatIsWrittenAsTheRowsAreReadIsNewsOnce() throws {
        try write("1", in: mirror)
        var history = LibraryHistory()
        history.begin()
        let answer1 = isNews(&history)
        #expect(answer1)
        let answer2 = isNews(&history)
        #expect(!answer2)
    }

    /// The clock set back since: nothing written now is dated after the rows.
    @Test func anImportIsNewsOnceTheClockIsSetBack() throws {
        try write("before", in: mirror)
        var history = LibraryHistory()
        history.begin(at: .now.addingTimeInterval(3600))
        let answer1 = isNews(&history)
        #expect(answer1)
    }
}

/// What is done as imports from iCloud end, in what order and how often. Told
/// of by hand: no test syncs.
@MainActor
struct LibraryImportTests {
    private let database: LibraryDatabase
    private let mirror: ModelContext

    init() throws {
        let folder = URL.temporaryDirectory.appending(path: "import-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        database = LibraryDatabase(at: .file(folder.appending(path: "Library.store")), syncing: false)
        mirror = ModelContext(database.container)
        mirror.author = LibraryHistory.importAuthor
    }

    private func land(_ id: String) throws {
        let entry = LibraryEntry(eventID: id)
        mirror.insert(entry)
        entry.inLibrary = true
        entry.modified = .now
        entry.kept = Fixtures.event(id: id)
        try mirror.save()
    }

    /// Runs `body` with the date this device last heard from iCloud put back
    /// afterwards, since the app keeps it.
    private func keepingLastFetched(_ body: () async throws -> Void) async rethrows {
        let key = "iCloudLastFetched"
        let held = UserDefaults.standard.object(forKey: key)
        defer { UserDefaults.standard.set(held, forKey: key) }
        try await body()
    }

    private func wait(_ seconds: Double = 10, until isDone: () -> Bool) async throws {
        let end = Date.now.addingTimeInterval(seconds)
        while !isDone(), Date.now < end { try await Task.sleep(for: .milliseconds(20)) }
    }

    /// The app reads the linked account by itself as it hears from iCloud: told
    /// before the rows were read, it added back what another device took out.
    @Test func iCloudIsSaidToHaveAnsweredOnlyOnceWhatCameIsRead() async throws {
        try await keepingLastFetched {
            let store = EventStore(database: database, libraryFile: nil, calendar: nil, venues: nil,
                                   pageReads: nil, editHistories: nil, readCopies: nil)
            #expect(store.library.isEmpty)
            try land("1")
            let ended = Date.now
            var heldAsItWasSaid: [Event.ID]?
            withObservationTracking { _ = database.lastFetched } onChange: {
                MainActor.assumeIsolated { heldAsItWasSaid = store.library.map(\.id) }
            }
            database.importEnded(at: ended, succeeded: true)
            try await wait { heldAsItWasSaid != nil }
            #expect(heldAsItWasSaid == ["1"])
            #expect(database.lastFetched == ended)
        }
    }

    /// A backup is folded into the library as it stands with what iCloud has
    /// just landed, not as it was a moment before.
    @Test func aRestoreTakesInWhatHasLandedFirst() async throws {
        try await keepingLastFetched {
            let store = EventStore(database: database, libraryFile: nil, calendar: nil, venues: nil,
                                   pageReads: nil, editHistories: nil, readCopies: nil)
            // Named by its day, and by one no other test writes.
            let file = try LibraryBackup(archive: LibraryArchive(), created: Fixtures.date(2001, 1, 1)).write()
            defer { try? FileManager.default.removeItem(at: file) }
            #expect(store.library.isEmpty)
            try land("1")
            let ended = Date.now
            database.importEnded(at: ended, succeeded: true)
            // Nothing came back: the event was iCloud's, not the backup's.
            #expect(try store.restore(from: file).isEmpty)
            #expect(database.lastFetched == ended)
            #expect(store.library.map(\.id) == ["1"])
        }
    }

    @Test func importsOneAfterAnotherAreReadAsOne() async throws {
        try await keepingLastFetched {
            var reads = 0
            database.onRemoteChanges = { reads += 1 }
            for id in 1 ... 5 {
                try land("\(id)")
                database.importEnded(at: .now, succeeded: true)
            }
            #expect(reads == 0)
            try await wait { reads > 0 }
            try await Task.sleep(for: .milliseconds(500))
            #expect(reads == 1)
        }
    }

    /// However long they go on coming, what came is shown meanwhile.
    @Test func importsThatDoNotStopAreReadAllTheSame() async throws {
        try await keepingLastFetched {
            var reads = 0
            database.onRemoteChanges = { reads += 1 }
            try land("1")
            try await wait {
                database.importEnded(at: .now, succeeded: true)
                return reads > 0
            }
            #expect(reads > 0)
        }
    }

    @Test func anImportThatBroughtNothingIsHeardOfAndReadsNothing() async throws {
        try await keepingLastFetched {
            var reads = 0
            database.onRemoteChanges = { reads += 1 }
            try land("1")
            database.importEnded(at: .now, succeeded: true)
            try await wait { reads > 0 }
            let ended = Date.now
            database.importEnded(at: ended, succeeded: true)
            try await wait { database.lastFetched == ended }
            #expect(database.lastFetched == ended)
            #expect(reads == 1)
        }
    }

    /// Another device folded two entries for one event and kept the other: an
    /// edit made before that is read went to the entry already gone.
    @Test func anEditMadeBeforeAnImportIsReadIsKept() async throws {
        try await keepingLastFetched {
            let store = EventStore(database: database, libraryFile: nil, calendar: nil, venues: nil,
                                   pageReads: nil, editHistories: nil, readCopies: nil)
            let event = Fixtures.event(id: "1")
            store.toggleLibraryMembership(event)
            store.saveNow()
            let held = try #require(try mirror.fetch(FetchDescriptor<LibraryEntry>()).first)
            mirror.delete(held)
            try land("1")
            database.importEnded(at: .now, succeeded: true)

            store.setTracking(Tracking(seat: "A1"), for: event)
            store.saveNow()
            #expect(store.tracking(for: event).seat == "A1")
            // As the next reading finds it.
            database.onRemoteChanges?()
            #expect(store.tracking(for: event).seat == "A1")
            #expect(try mirror.fetch(FetchDescriptor<LibraryEntry>()).count == 1)
        }
    }

    /// The same while the import that took it out is still going on, which
    /// nothing says until it ends.
    @Test func anEditMadeWhileAnImportGoesOnIsKept() async throws {
        try await keepingLastFetched {
            let store = EventStore(database: database, libraryFile: nil, calendar: nil, venues: nil,
                                   pageReads: nil, editHistories: nil, readCopies: nil)
            let event = Fixtures.event(id: "1")
            store.toggleLibraryMembership(event)
            store.saveNow()
            let held = try #require(try mirror.fetch(FetchDescriptor<LibraryEntry>()).first)
            mirror.delete(held)
            try land("1")

            store.setTracking(Tracking(seat: "A1", note: "Bring the light"), for: event)
            store.toggleFavorite(event)
            store.saveNow()
            database.importEnded(at: .now, succeeded: true)
            database.takeImport()
            #expect(store.tracking(for: event).seat == "A1")
            #expect(store.tracking(for: event).note == "Bring the light")
            #expect(store.isFavorite(event))
            let kept = try ModelContext(database.container).fetch(FetchDescriptor<LibraryEntry>())
            #expect(kept.map(\.seat) == ["A1"])
        }
    }

    /// Only a row taken out has the library read again before an import ends:
    /// one added is read as it does, with the rest.
    @Test func anEditReadsNothingAgainForARowAdded() throws {
        var reads = 0
        let store = EventStore(database: database, libraryFile: nil, calendar: nil, venues: nil,
                               pageReads: nil, editHistories: nil, readCopies: nil)
        let event = Fixtures.event(id: "1")
        store.toggleLibraryMembership(event)
        store.saveNow()
        database.onRemoteChanges = { reads += 1 }
        try land("2")
        store.toggleFavorite(event)
        store.saveNow()
        store.toggleFavorite(event)
        #expect(reads == 0)

        let added = try #require(try mirror.fetch(FetchDescriptor<LibraryEntry>()).first { $0.eventID == "2" })
        mirror.delete(added)
        try mirror.save()
        store.toggleFavorite(event)
        store.toggleFavorite(event)
        #expect(reads == 1)
    }

    /// A screen makes its edit from the record it drew: what another device
    /// wrote on the event since, not read yet, is no part of the edit.
    @Test func anEditTakesOutNothingThatLandedMeanwhile() async throws {
        try await keepingLastFetched {
            let store = EventStore(database: database, libraryFile: nil, calendar: nil, venues: nil,
                                   pageReads: nil, editHistories: nil, readCopies: nil)
            let event = Fixtures.event(id: "1")
            let first = LotteryEntry(round: "最速先行抽選", applications: 1)
            store.toggleLibraryMembership(event)
            store.setTracking(Tracking(seat: "A1", lotteries: [first]), for: event)
            store.saveNow()

            let second = LotteryEntry(round: "プレイガイド先行", applications: 2)
            let entry = try #require(try mirror.fetch(FetchDescriptor<LibraryEntry>()).first)
            var answers = entry.answers
            answers.tracking.seat = "B2"
            entry.give(answers, dated: [.tracking: .now])
            var rows: [String: [String: LibraryLottery]] = [:]
            LibraryDatabase.writeLotteries([second], for: "1", rows: &rows, entry: nil, dated: .now, in: mirror)
            try mirror.save()
            database.importEnded(at: .now, succeeded: true)

            var record = store.tracking(for: event)
            #expect(record.lotteries.map(\.id) == [first.id])
            record.note = "Bring the light"
            store.setTracking(record, for: event)
            store.saveNow()
            database.onRemoteChanges?()
            let kept = store.tracking(for: event)
            #expect(kept.note == "Bring the light")
            #expect(kept.seat == "B2")
            #expect(Set(kept.lotteries.map(\.id)) == [first.id, second.id])
        }
    }

    /// The same of the list of rounds, which is one answer.
    @Test func aRoundAddedKeepsTheOneThatLandedMeanwhile() async throws {
        try await keepingLastFetched {
            let store = EventStore(database: database, libraryFile: nil, calendar: nil, venues: nil,
                                   pageReads: nil, editHistories: nil, readCopies: nil)
            store.addSaleRound(named: "FC先行", isFirstCome: false)
            store.saveNow()
            let settings = try #require(try mirror.fetch(FetchDescriptor<LibrarySettings>()).first)
            settings.rounds = Stamped(settings.rounds.value + [SaleRound(name: "当日券", isFirstCome: true)])
            try mirror.save()
            database.importEnded(at: .now, succeeded: true)

            store.addSaleRound(named: "オフィシャル先行", isFirstCome: false)
            #expect(Set(store.saleRounds.filter { !$0.isBuiltIn }.map(\.name)) == ["FC先行", "当日券", "オフィシャル先行"])
        }
    }
}
