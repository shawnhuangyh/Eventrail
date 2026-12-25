import Foundation
import Testing
@testable import Eventrail

struct LibraryBackupTests {
    /// A file of its own for each test, so tests running side by side never
    /// read each other's.
    func scratchFile(_ data: Data) throws -> URL {
        let url = FileManager.default.temporaryDirectory
            .appending(path: "EventrailTests-\(UUID().uuidString).eventrail")
        try data.write(to: url)
        return url
    }

    func sampleArchive() -> LibraryArchive {
        var archive = LibraryArchive()
        let event = Fixtures.event(id: "300001", title: "水瀬いのり LIVE", isDetailed: true)
        archive.events[event.id] = event
        archive.membership[event.id] = Stamped(true, at: Date(timeIntervalSince1970: 1_800_000_000))
        let won = LotteryChoice(id: UUID(uuidString: "00000000-0000-0000-0000-000000000001")!, seatClass: "S席")
        let lottery = LotteryEntry(id: UUID(uuidString: "00000000-0000-0000-0000-000000000002")!,
                                   round: "最速先行抽選", applications: 3, choices: [won], result: .won(won.id))
        archive.tracking[event.id] = Stamped(Tracking(seat: "A5ブロック 12番", cost: 9900,
                                                      lotteries: [lottery], note: "最高"),
                                             at: Date(timeIntervalSince1970: 1_800_000_000))
        return archive
    }

    @Test func writesAndReadsBackTheSameArchive() throws {
        // A creation day of its own, so its file name is unlike any other test's.
        let created = Date(timeIntervalSince1970: 946_684_800)
        let url = try LibraryBackup(archive: sampleArchive(), created: created).write()
        defer { try? FileManager.default.removeItem(at: url) }

        #expect(url.pathExtension == "eventrail")
        let data = try Data(contentsOf: url)
        #expect(data.prefix(8) == Data("EVNTRAIL".utf8))
        #expect(data[data.startIndex + 8] == LibraryBackup.currentFormat)

        let read = try LibraryBackup.read(at: url)
        #expect(read.created == created)
        #expect(read.archive.isInLibrary("300001"))
        #expect(read.archive.events["300001"] == sampleArchive().events["300001"])
        #expect(read.archive.tracking["300001"] == sampleArchive().tracking["300001"])
    }

    /// The rounds a backup holds — deadline, serial codes, payment and all, a
    /// round of two shows' among them — come back onto a library where the
    /// events were only marked as gone to since, and once (Shawn).
    @Test @MainActor func aRestoreBringsBackTheRoundsOfEventsMarkedAsGoneTo() async throws {
        func store() -> EventStore {
            EventStore(database: LibraryDatabase(at: .memory, syncing: false), libraryFile: nil,
                       calendar: nil, venues: nil, pageReads: nil, editHistories: nil, readCopies: nil)
        }
        let events = ["1", "2", "3"].map { Fixtures.event(id: $0, date: Fixtures.date(2025, 6, Int($0)!)) }
        let day = CalendarDay(year: 2025, month: 3, day: 1)
        let choice = LotteryChoice(seatClass: "S席")
        var round = LotteryEntry(round: "最速先行抽選", applications: 2, choices: [choice], result: .won(choice.id))
        round.opens = SaleOpening(day: day)
        round.deadline = LotteryDeadline(day: day, minute: 1439)
        round.day = day
        round.minute = 900
        round.link = URL(string: "https://example.com/apply")
        round.payment = TicketMoment(day: day)
        round.payment?.done = Fixtures.date(2025, 3, 2)
        round.codes = [SerialCode(code: "TEST-0001", groups: ["1"], entered: ["1"]),
                       SerialCode(code: "TEST-0002", groups: ["1"])]
        var pass = LotteryEntry(round: "プレイガイド先行")
        pass.setShows(["2", "3"])
        pass.addPass()
        for show in ["2", "3"] { pass.removeGroups(for: show) }
        pass.groups[0].result = .won(nil)
        pass.deadline = LotteryDeadline(day: day)

        let old = store()
        for event in events { old.toggleLibraryMembership(event) }
        old.setTracking(Tracking(seat: "A5", cost: 9900, lotteries: [round]), for: events[0])
        old.setTracking(Tracking(lotteries: [pass]), for: events[1])
        let written = events.map { old.tracking(for: $0).lotteries }
        #expect(written[1] == written[2] && written[2].count == 1)
        let url = try await old.backup().write()
        let file = try scratchFile(Data(contentsOf: url))
        defer { try? FileManager.default.removeItem(at: file) }

        let new = store()
        for event in events { new.toggleLibraryMembership(event) }
        new.recordTickets(for: events)
        #expect(events.allSatisfy { new.tracking(for: $0).lotteries == [.ticketHeld] })
        #expect(try new.restore(from: file).records == 3)
        #expect(events.map { new.tracking(for: $0).lotteries } == written)
        #expect(new.tracking(for: events[0]).seat == "A5")
        #expect(events.allSatisfy(new.hasAttended))
        #expect(try new.restore(from: file).isEmpty)
    }

    @Test func filenameCarriesTheDay() {
        let backup = LibraryBackup(archive: LibraryArchive(), created: Fixtures.date(2027, 5, 9, 12))
        #expect(backup.filename.hasPrefix("Eventrail Backup 2027-05-"))
        #expect(backup.filename.hasSuffix(".eventrail"))
    }

    @Test func refusesAFileFromANewerVersion() throws {
        var data = Data("EVNTRAIL".utf8)
        data.append(LibraryBackup.currentFormat + 1)
        data.append(contentsOf: [0, 1, 2, 3])
        let url = try scratchFile(data)
        defer { try? FileManager.default.removeItem(at: url) }

        let error = #expect(throws: LibraryBackup.Failure.self) { try LibraryBackup.read(at: url) }
        guard case .tooNew = error else {
            Issue.record("Expected .tooNew, got \(String(describing: error))")
            return
        }
    }

    @Test func refusesADamagedFileCarryingTheSignature() throws {
        var data = Data("EVNTRAIL".utf8)
        data.append(LibraryBackup.currentFormat)
        data.append(Data("not zlib at all".utf8))
        let url = try scratchFile(data)
        defer { try? FileManager.default.removeItem(at: url) }

        let error = #expect(throws: LibraryBackup.Failure.self) { try LibraryBackup.read(at: url) }
        guard case .damaged = error else {
            Issue.record("Expected .damaged, got \(String(describing: error))")
            return
        }
    }

    @Test func refusesAFileThatIsNotABackup() throws {
        let url = try scratchFile(Data("hello".utf8))
        defer { try? FileManager.default.removeItem(at: url) }

        let error = #expect(throws: LibraryBackup.Failure.self) { try LibraryBackup.read(at: url) }
        guard case .unreadable = error else {
            Issue.record("Expected .unreadable, got \(String(describing: error))")
            return
        }
    }

    @Test func readsTheAppsOwnLibraryFile() throws {
        let url = try scratchFile(JSONEncoder().encode(sampleArchive()))
        defer { try? FileManager.default.removeItem(at: url) }

        let read = try LibraryBackup.read(at: url)
        #expect(read.archive.isInLibrary("300001"))
    }
}
