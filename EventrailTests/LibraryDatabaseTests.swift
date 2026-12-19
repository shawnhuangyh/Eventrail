import CloudKit
import Foundation
import SwiftData
import Testing
@testable import Eventrail

struct LibraryDatabaseTests {
    let earlier = Date.now.addingTimeInterval(-3600)
    let later = Date.now.addingTimeInterval(-60)
    /// An event far enough ahead that pruning never reaches its read.
    let ahead = Date.now.addingTimeInterval(30 * 24 * 60 * 60)

    /// Something in every part of the archive the store keeps, and one event
    /// abroad with every field its page publishes.
    func library() -> LibraryArchive {
        var archive = LibraryArchive()
        for id in ["1", "2"] {
            archive.events[id] = Fixtures.event(id: id, title: "Live \(id)")
            archive.membership[id] = Stamped(true, at: earlier)
        }
        var abroad = Fixtures.event(
            id: "4", venueDetail: "B1", venueAddress: "台北市中正區仁愛路一段17號",
            startsAt: Fixtures.date(2027, 5, 9, 18, in: Fixtures.taipei),
            endsAt: Fixtures.date(2027, 5, 9, 21, in: Fixtures.taipei),
            timeZone: Fixtures.taipei, performers: ["A", "B"], summary: "一行目\n二行目",
            isDetailed: true, detailFormat: 3)
        abroad.relatedLinks = [URL(string: "https://example.com/tickets")!]
        abroad.hashtags = [Hashtag(tag: "#live", searchURL: URL(string: "https://x.com/hashtag/live")!)]
        abroad.editedBy = "someone"
        abroad.editedAt = earlier
        abroad.readAt = later
        archive.events["4"] = abroad
        archive.membership["4"] = Stamped(true, at: later)
        archive.tracking["4"] = Stamped(Tracking(cost: Decimal(string: "1280.5"), currency: "TWD"), at: later)
        archive.membership["gone"] = Stamped(false, at: later)
        // Ids written out, since this is built once to write and once to
        // compare against.
        func id(_ n: Int) -> UUID { UUID(uuidString: "00000000-0000-0000-0000-\(String(format: "%012d", n))")! }
        let won = LotteryChoice(id: id(1), seatClass: "S席", quantity: 2)
        archive.tracking["1"] = Stamped(Tracking(seat: "A12", seatClass: "S席", cost: 9000,
                                                 lotteries: [
                                                     LotteryEntry(id: id(2), round: "最速先行抽選", applications: 3,
                                                                  day: CalendarDay(year: 2025, month: 5, day: 1),
                                                                  choices: [LotteryChoice(id: id(3), seatClass: "S席", quantity: 2)],
                                                                  result: .lost),
                                                     LotteryEntry(id: id(4), round: "プレイガイド先行",
                                                                  choices: [won, LotteryChoice(id: id(5))],
                                                                  result: .won(won.id)),
                                                     LotteryEntry(id: id(6)),
                                                     LotteryEntry(id: id(12), round: "当日券", firstCome: true,
                                                                  applications: 0, choices: [LotteryChoice(id: id(13))]),
                                                 ],
                                                 note: "front row"), at: earlier)
        archive.favorites["2"] = Stamped(true, at: earlier)
        archive.tracking["2"] = Stamped(Tracking(
            // By when, as an event's rows hand them over.
            reminders: [EventReminder(id: id(8), title: "ブシロードカード優先",
                                      day: CalendarDay(year: 2027, month: 5, day: 9), minute: 690),
                        EventReminder(id: id(7), title: "物販開始",
                                      day: CalendarDay(year: 2027, month: 5, day: 9), minute: 720, lead: 30)],
            queueTickets: [QueueTicket(id: id(9), link: URL(string: "https://example.com/queue/1")!, added: earlier,
                                       number: "A-123")],
            setLists: [SetList(id: id(10), link: URL(string: "https://example.com/setlist/1")!, added: earlier)],
            goodsNotices: [GoodsNotice(id: id(11), link: URL(string: "https://x.com/a/status/1")!, added: earlier)]),
                                        at: earlier)
        let listed = Fixtures.event(id: "3", date: ahead)
        archive.followingReads = ["3": Stamped(FollowingRead(fingerprint: listed.listingFingerprint, day: listed.date), at: earlier)]
        archive.follows = ["10": Stamped(true, at: earlier), "11": Stamped(false, at: later)]
        archive.followedPerformers = ["10": PerformerProfile(id: 10, name: "A", reading: "エー", fanCount: 12, slug: "a")]
        archive.stars = ["10": Stamped(true, at: earlier), "11": Stamped(false, at: later)]
        archive.eventernoteAccount = Stamped("reader", at: earlier)
        archive.eventernoteProfile = LinkedProfile(name: "Reader", avatarURL: URL(string: "https://example.com/a.png"))
        archive.recentSearches = Stamped(["A"], at: earlier)
        archive.saleRounds = Stamped(SaleRounds.whole([SaleRound(name: "FC先行", isFirstCome: false)]), at: earlier)
        archive.performerGroups = Stamped([PerformerGroup(name: "MyGO!!!!!", members: ["羊宮妃那", "立石凛"])],
                                          at: earlier)
        archive.followOrder = Stamped([11, 10], at: earlier)
        archive.lastImported = earlier
        archive.lastRefreshed = later
        return LibraryArchive().merging(archive)
    }

    /// What an archive says, leaving out when: an entry keeps one date for
    /// its three answers, so the dates do not come back as they went in.
    struct Answers: Equatable {
        var events: [Event.ID: Event]
        var library: Set<Event.ID>
        var favorites: Set<Event.ID>
        var tracking: [Event.ID: Tracking]
        var reads: [Event.ID: FollowingRead]
        var follows: [String: Bool]
        var performers: [String: PerformerProfile]
        var stars: [String: Bool]
        var account: String?
        var profile: LinkedProfile?
        var searches: [String]
        var rounds: [SaleRound]?
        var groups: [PerformerGroup]?
        var order: [Int]?

        init(_ archive: LibraryArchive) {
            events = archive.events
            library = Set(archive.membership.filter(\.value.value).keys)
            favorites = Set(archive.favorites.filter(\.value.value).keys)
            tracking = archive.tracking.compactMapValues { record in
                var tracking = record.value
                tracking.edits = [:]
                return tracking.isEmpty ? nil : tracking
            }
            reads = (archive.followingReads ?? [:]).mapValues(\.value)
            follows = (archive.follows ?? [:]).mapValues(\.value)
            performers = archive.followedPerformers ?? [:]
            stars = (archive.stars ?? [:]).mapValues(\.value)
            account = archive.eventernoteAccount?.value ?? nil
            profile = archive.eventernoteProfile
            searches = archive.recentSearches.value
            rounds = archive.saleRounds?.value
            groups = archive.performerGroups?.value
            order = archive.followOrder?.value
        }
    }

    func database() throws -> (LibraryDatabase, ModelContext) {
        let database = LibraryDatabase(at: .memory, syncing: false)
        return (database, database.context)
    }

    func stored(_ archive: LibraryArchive, in context: ModelContext) throws {
        try LibraryDatabase.apply(archive, to: context)
        try context.save()
    }

    func entries(_ id: Event.ID, in context: ModelContext) throws -> [LibraryEntry] {
        try context.fetch(FetchDescriptor<LibraryEntry>(predicate: #Predicate { $0.eventID == id }))
    }

    // MARK: - Rows and the archive

    @Test func anArchiveComesBackOutSayingWhatItSaid() throws {
        let (database, context) = try database()
        try stored(library(), in: context)
        #expect(Answers(try LibraryDatabase.archive(in: context)) == Answers(library()))
        withExtendedLifetime(database) {}
    }

    /// What the reader said about an event is one record, and what Eventernote
    /// says about it another. An event the archive only says is out — "gone" —
    /// needs no entry to say so.
    @Test func eachEventIsOneEntryAndOneRowOfFacts() throws {
        let (database, context) = try database()
        try stored(library(), in: context)
        #expect(try context.fetchCount(FetchDescriptor<LibraryEntry>()) == 3)
        #expect(try context.fetchCount(FetchDescriptor<LibraryEvent>()) == 3)
        #expect(try context.fetchCount(FetchDescriptor<FollowingReadMark>()) == 1)
        #expect(try context.fetchCount(FetchDescriptor<FollowedPerformer>()) == 2)
        #expect(try context.fetchCount(FetchDescriptor<FollowArrangement>()) == 1)
        #expect(try context.fetchCount(FetchDescriptor<LibrarySettings>()) == 1)
        #expect(try context.fetchCount(FetchDescriptor<LibraryRecents>()) == 1)
        #expect(try context.fetchCount(FetchDescriptor<LibraryMembership>()) == 0)
        withExtendedLifetime(database) {}
    }

    /// Every row written is a record sent to iCloud again.
    @Test func writingTheSameArchiveAgainWritesNothing() throws {
        let (database, context) = try database()
        try stored(library(), in: context)
        #expect(try LibraryDatabase.apply(library(), to: context) == false)
        #expect(!context.hasChanges)
        withExtendedLifetime(database) {}
    }

    /// A restore adds: a row the archive says nothing about is left alone.
    @Test func applyingLessDeletesNothing() throws {
        let (database, context) = try database()
        try stored(library(), in: context)
        var fewer = library()
        fewer.followingReads = [:]
        fewer.membership["2"] = nil
        try stored(fewer, in: context)
        #expect(try context.fetchCount(FetchDescriptor<FollowingReadMark>()) == 1)
        #expect(try LibraryDatabase.archive(in: context).isInLibrary("2"))
        withExtendedLifetime(database) {}
    }

    /// An entry written from an archive takes the newest of its dates, so a
    /// restore raised as of now outranks every device's older copy.
    @Test func anEntryTakesTheNewestOfItsDates() throws {
        let (database, context) = try database()
        var archive = LibraryArchive()
        archive.membership["1"] = Stamped(true, at: earlier)
        archive.tracking["1"] = Stamped(Tracking(note: "front row"), at: later)
        try stored(archive, in: context)
        #expect(try entries("1", in: context).map(\.modified) == [later.toTheMillisecond])
        withExtendedLifetime(database) {}
    }

    /// An archive giving an answer the entry already holds, but later — an
    /// older build's file, its zone, a restore — dates the entry then. Left at
    /// the entry's older date, a second entry written in between by a device
    /// that had not heard outranked it in the fold.
    @Test func anAnswerGivenAgainLaterIsDatedThen() throws {
        let (database, context) = try database()
        let between = earlier.addingTimeInterval(30 * 60)
        entry("1", LibraryEntry.Answers(inLibrary: true), dated: [.inLibrary: earlier], in: context)
        try context.save()

        var older = LibraryArchive()
        older.membership["1"] = Stamped(true, at: earlier.addingTimeInterval(-60))
        #expect(try LibraryDatabase.apply(older, to: context) == false)

        var again = LibraryArchive()
        again.membership["1"] = Stamped(true, at: later)
        #expect(try LibraryDatabase.apply(again, to: context))
        try context.save()
        let held = try #require(try entries("1", in: context).first)
        #expect(held.changed(.inLibrary) == later.toTheMillisecond)
        #expect(held.modified == later.toTheMillisecond)

        entry("1", LibraryEntry.Answers(inLibrary: false), dated: [.inLibrary: between], in: context)
        try context.save()
        try LibraryDatabase.deduplicate(in: context)
        #expect(try entries("1", in: context).map(\.inLibrary) == [true])
        withExtendedLifetime(database) {}
    }

    // MARK: - Two rows for one thing

    /// Two devices each wrote an entry for the same event before hearing of
    /// the other's, on a build that dated only the whole entry: the one
    /// written last is the reader's answer, as it always was.
    @Test func twoEntriesForOneEventKeepTheOneWrittenLast() throws {
        let (database, context) = try database()
        for (inLibrary, when) in [(true, earlier), (false, later)] {
            let entry = LibraryEntry(eventID: "1")
            context.insert(entry)
            entry.inLibrary = inLibrary
            entry.modified = when
        }
        try context.save()

        #expect(try LibraryDatabase.deduplicate(in: context))
        #expect(try entries("1", in: context).map(\.inLibrary) == [false])
        withExtendedLifetime(database) {}
    }

    /// Written in the same instant, every device keeps the same one, so none
    /// deletes the entry another kept.
    @Test func twoEntriesWrittenAtOnceKeepTheLowerUID() throws {
        let (database, context) = try database()
        let made = (0 ..< 2).map { _ in
            let entry = LibraryEntry(eventID: "1")
            context.insert(entry)
            entry.modified = later
            return entry.uid
        }
        try context.save()

        try LibraryDatabase.deduplicate(in: context)
        #expect(try entries("1", in: context).map(\.uid) == [made.min { $0.uuidString < $1.uuidString }])
        withExtendedLifetime(database) {}
    }

    /// Two devices each following a performer before hearing of the other: the
    /// follow written last is kept, with the star given on the other.
    @Test func twoRowsForOnePerformerKeepTheStar() throws {
        let (database, context) = try database()
        for (followed, starred) in [(later, nil), (earlier, earlier)] as [(Date, Date?)] {
            let row = FollowedPerformer(actorID: 10)
            context.insert(row)
            row.follow = Stamped(true, at: followed)
            row.star = starred.map { Stamped(true, at: $0) }
        }
        try context.save()

        #expect(try LibraryDatabase.deduplicate(in: context))
        let kept = try context.fetch(FetchDescriptor<FollowedPerformer>())
        #expect(kept.map(\.followChanged) == [later])
        #expect(kept.map(\.star) == [Stamped(true, at: earlier)])
        withExtendedLifetime(database) {}
    }

    /// Two devices each arranging the performers before hearing of the other:
    /// the order given last is kept, and an archive's older one leaves it.
    @Test func theOrderGivenLastIsKept() throws {
        let (database, context) = try database()
        for (ids, given) in [([1, 2, 3], earlier), ([3, 1, 2], later)] {
            let row = FollowArrangement()
            context.insert(row)
            row.order = Stamped(ids, at: given)
        }
        try context.save()

        #expect(try LibraryDatabase.deduplicate(in: context))
        #expect(try context.fetch(FetchDescriptor<FollowArrangement>()).map(\.actorIDs) == [[3, 1, 2]])
        var archive = LibraryArchive()
        archive.followOrder = Stamped([1, 2, 3], at: earlier)
        #expect(try LibraryDatabase.apply(archive, to: context) == false)
        #expect(try LibraryDatabase.archive(in: context).followOrder == Stamped([3, 1, 2], at: later))
        withExtendedLifetime(database) {}
    }

    /// An archive from before stars says nothing of them, and an older star
    /// does not go over a later one.
    @Test func anArchiveWithNoLaterStarLeavesTheStarHeld() throws {
        let (database, context) = try database()
        try stored(library(), in: context)
        var again = library()
        again.follows?["10"] = Stamped(true, at: later)
        again.stars = nil
        try stored(again, in: context)
        #expect(try LibraryDatabase.archive(in: context).stars?["10"]?.value == true)
        again.stars = ["10": Stamped(false, at: earlier.addingTimeInterval(-60))]
        try stored(again, in: context)
        #expect(try LibraryDatabase.archive(in: context).stars?["10"]?.value == true)
        withExtendedLifetime(database) {}
    }

    /// An entry giving the parts `dates` names, as this build writes one.
    @discardableResult
    func entry(_ id: Event.ID, _ answers: LibraryEntry.Answers, dated dates: [LibraryEntry.Part: Date],
               in context: ModelContext) -> LibraryEntry {
        let entry = LibraryEntry(eventID: id)
        context.insert(entry)
        entry.give(answers, dated: dates)
        entry.modified = (dates.values.max() ?? .distantPast).toTheMillisecond
        return entry
    }

    /// Everything the reader wrote on an event.
    /// Not the lotteries: those are rows of their own (``LibraryLottery``),
    /// and an entry neither writes nor folds them.
    let written = LibraryEntry.Answers(
        inLibrary: true, isFavorite: true,
        tracking: Tracking(seat: "A12", cost: 9000, note: "front row", currency: "JPY"))

    /// A device set up afresh imports the linked account before iCloud has
    /// brought it the entry holding the reader's note: its own entry says
    /// only "in the library", and is the newer. Kept whole, it deleted the
    /// note, the ticket and the heart on every device.
    @Test func anImportAheadOfTheEntryWithTheNoteKeepsTheNote() throws {
        let (database, context) = try database()
        // Written by the build before parts were dated.
        let held = LibraryEntry(eventID: "1")
        context.insert(held)
        held.give(written, dated: [:])
        held.modified = earlier.toTheMillisecond
        entry("1", LibraryEntry.Answers(inLibrary: true), dated: [.inLibrary: later], in: context)
        try context.save()

        #expect(try LibraryDatabase.deduplicate(in: context))
        let kept = try entries("1", in: context)
        #expect(kept.map(\.answers) == [written])
        withExtendedLifetime(database) {}
    }

    @Test func anImportAheadOfADatedEntryKeepsItsAnswersToo() throws {
        let (database, context) = try database()
        entry("1", written, dated: [.inLibrary: earlier, .favorite: earlier, .tracking: earlier], in: context)
        entry("1", LibraryEntry.Answers(inLibrary: true), dated: [.inLibrary: later], in: context)
        try context.save()

        try LibraryDatabase.deduplicate(in: context)
        let kept = try #require(try entries("1", in: context).first)
        #expect(kept.answers == written)
        #expect(kept.changed(.inLibrary) == later.toTheMillisecond)
        #expect(kept.changed(.tracking) == earlier.toTheMillisecond)
        withExtendedLifetime(database) {}
    }

    /// Two devices answering different parts of one event on entries of their
    /// own: both answers stand.
    @Test func aRemovalOnOneEntryAndANoteOnAnotherBothStand() throws {
        let (database, context) = try database()
        entry("1", LibraryEntry.Answers(inLibrary: false), dated: [.inLibrary: later], in: context)
        entry("1", LibraryEntry.Answers(inLibrary: true, tracking: Tracking(note: "front row")),
              dated: [.inLibrary: earlier, .tracking: earlier], in: context)
        try context.save()

        try LibraryDatabase.deduplicate(in: context)
        let kept = try #require(try entries("1", in: context).first)
        #expect(!kept.inLibrary)
        #expect(kept.tracking.note == "front row")
        withExtendedLifetime(database) {}
    }

    /// A cost an older build wrote is whole yen in the old column. It reads
    /// back as yen; a note edited beside it leaves it where it is, and a
    /// change to the cost moves it into ``LibraryEntry/price``, emptying the
    /// old columns so they are not read back over an emptied cost.
    @Test func aCostInTheOldColumnIsYenAndMovesWhenItChanges() throws {
        let (database, context) = try database()
        let entry = LibraryEntry(eventID: "1")
        context.insert(entry)
        entry.cost = 9900
        #expect(entry.tracking.price == Money(amount: 9900, currency: "JPY"))

        var noted = entry.tracking
        noted.note = "front row"
        entry.tracking = noted
        #expect(entry.cost == 9900)
        #expect(entry.price.isEmpty)

        var priced = entry.tracking
        priced.cost = Decimal(string: "1280.5")
        priced.currency = "TWD"
        entry.tracking = priced
        #expect(entry.cost == nil)
        #expect(entry.price == "1280.5 TWD")
        #expect(entry.tracking.price == Money(amount: Decimal(string: "1280.5")!, currency: "TWD"))

        var emptied = entry.tracking
        emptied.cost = nil
        entry.tracking = emptied
        #expect(entry.price.isEmpty)
        #expect(entry.tracking.price == nil)
        withExtendedLifetime(database) {}
    }

    /// A cost in the two columns the builds before ``LibraryEntry/price``
    /// wrote reads back, and moves into the one column as it changes — the
    /// amount and the currency together, as one answer.
    @Test func aCostInTwoColumnsMovesIntoOneAsItChanges() throws {
        let (database, context) = try database()
        let entry = LibraryEntry(eventID: "1")
        context.insert(entry)
        entry.costHundredths = 4999
        entry.costCurrency = "USD"
        #expect(entry.tracking.price == Money(amount: Decimal(string: "49.99")!, currency: "USD"))

        var priced = entry.tracking
        priced.currency = "TWD"
        entry.tracking = priced
        #expect(entry.price == "49.99 TWD")
        #expect(entry.costHundredths == nil)
        #expect(entry.costCurrency.isEmpty)
        #expect(entry.tracking.price == Money(amount: Decimal(string: "49.99")!, currency: "TWD"))
        withExtendedLifetime(database) {}
    }

    // MARK: Lotteries as rows

    func lotteryRows(_ id: Event.ID, in context: ModelContext) throws -> [String: LibraryLottery]? {
        LibraryDatabase.lotteryIndex(try context.fetch(FetchDescriptor<LibraryLottery>()))[id]
    }

    func writeLotteries(_ list: [LotteryEntry], for id: Event.ID, entry: LibraryEntry?, dated when: Date,
                        in context: ModelContext) throws {
        var rows = LibraryDatabase.lotteryIndex(try context.fetch(FetchDescriptor<LibraryLottery>()))
        LibraryDatabase.writeLotteries(list, for: id, rows: &rows, entry: entry, dated: when, in: context)
    }

    func tracking(_ id: Event.ID, entry: LibraryEntry?, in context: ModelContext) throws -> Tracking {
        LibraryDatabase.tracking(of: entry, rows: try lotteryRows(id, in: context))
    }

    /// A lottery count an older build wrote reads back as one entry applied
    /// for that many times, and the first change to the list moves it into
    /// rows — so a list taken down to nothing does not read back as the count
    /// again.
    @Test func aLotteryCountInTheOldColumnMovesIntoRowsOnTheFirstChange() throws {
        let (database, context) = try database()
        let entry = LibraryEntry(eventID: "1")
        context.insert(entry)
        entry.lotteryEntries = 2
        #expect(try tracking("1", entry: entry, in: context).lotteries.map(\.applications) == [2])

        var answered = try tracking("1", entry: entry, in: context).lotteries
        answered[0].result = .lost
        answered.append(LotteryEntry(round: "一般発売"))
        try writeLotteries(answered, for: "1", entry: entry, dated: later, in: context)
        let record = try tracking("1", entry: entry, in: context)
        #expect(record.lotteries.map(\.result) == [.lost, .pending])
        #expect(record.lotteryApplications == 2)

        try writeLotteries([], for: "1", entry: entry, dated: later, in: context)
        #expect(try tracking("1", entry: entry, in: context).lotteries.isEmpty)
        // Taken out as rows that say so, not as rows gone.
        let removed = try lotteryRows("1", in: context)?.values.allSatisfy { $0.isRemoved }
        #expect(removed == true)
        withExtendedLifetime(database) {}
    }

    /// Rounds left as they were in the move across keep the date the entry
    /// had: a device moving its copy late cannot outrank a round another
    /// device has taken out since.
    @Test func aRoundTakenOutOutranksACopyMovedAcrossLater() throws {
        let (database, context) = try database()
        let round = LotteryEntry(round: "最速先行抽選", applications: 2)
        // This device took the round out, after the list was moved across.
        let removed = LibraryLottery(eventID: "1", entryID: round.id.uuidString)
        context.insert(removed)
        removed.write(round, at: 0, dated: earlier)
        removed.write(nil, at: 0, dated: later)
        // Another device, still on the old list, adds a round of its own.
        let elsewhere = LibraryEntry(eventID: "1")
        context.insert(elsewhere)
        elsewhere.give(LibraryEntry.Answers(inLibrary: true), dated: [.inLibrary: earlier, .tracking: earlier])
        elsewhere.lotteries = LotteryEntry.columnText(of: [round])
        var otherRows: [String: [String: LibraryLottery]] = [:]
        LibraryDatabase.writeLotteries([round, LotteryEntry(round: "一般発売")], for: "1", rows: &otherRows,
                                       entry: elsewhere, dated: .now, in: context)
        try context.save()

        try LibraryDatabase.deduplicate(in: context)
        #expect(try tracking("1", entry: elsewhere, in: context).lotteries.map(\.round) == ["一般発売"])
        withExtendedLifetime(database) {}
    }

    /// Two devices each adding a round while apart: each round is a record
    /// of its own, and both stand.
    @Test func twoDevicesAddingRoundsApartKeepBoth() throws {
        let (database, context) = try database()
        let first = LotteryEntry(round: "最速先行抽選", applications: 2)
        let second = LotteryEntry(round: "プレイガイド先行", applications: 1)
        var oneDevice: [String: [String: LibraryLottery]] = [:]
        LibraryDatabase.writeLotteries([first], for: "1", rows: &oneDevice, entry: nil, dated: earlier, in: context)
        var otherDevice: [String: [String: LibraryLottery]] = [:]
        LibraryDatabase.writeLotteries([second], for: "1", rows: &otherDevice, entry: nil, dated: later, in: context)
        try context.save()

        try LibraryDatabase.deduplicate(in: context)
        #expect(Set(try tracking("1", entry: nil, in: context).lotteries.map(\.id)) == [first.id, second.id])
        withExtendedLifetime(database) {}
    }

    /// Taking one round out leaves the rounds after it as they were — not
    /// moved up a place and written again, where a result given to one of
    /// them on another device meanwhile could lose to the copy written here.
    @Test func aRoundTakenOutLeavesTheRestUnwritten() throws {
        let (database, context) = try database()
        let rounds = [LotteryEntry(round: "最速先行抽選", applications: 2),
                      LotteryEntry(round: "プレイガイド先行", applications: 1),
                      LotteryEntry(round: "一般発売")]
        try writeLotteries(rounds, for: "1", entry: nil, dated: earlier, in: context)
        let rest = Array(rounds.dropFirst())
        try writeLotteries(rest, for: "1", entry: nil, dated: later, in: context)

        let rows = try #require(try lotteryRows("1", in: context))
        #expect(rows[rounds[0].id.uuidString]?.isRemoved == true)
        #expect(rest.map { rows[$0.id.uuidString]?.modified } == [earlier.toTheMillisecond, earlier.toTheMillisecond])
        #expect(try tracking("1", entry: nil, in: context).lotteries.map(\.id) == rest.map(\.id))

        // A round added later goes after them, and moves none of them either.
        let added = LotteryEntry(round: "見切れ席")
        try writeLotteries(rest + [added], for: "1", entry: nil, dated: .now, in: context)
        #expect(try tracking("1", entry: nil, in: context).lotteries.map(\.id) == (rest + [added]).map(\.id))
        let after = try #require(try lotteryRows("1", in: context))
        #expect(rest.map { after[$0.id.uuidString]?.modified } == [earlier.toTheMillisecond, earlier.toTheMillisecond])
        withExtendedLifetime(database) {}
    }

    /// The same round changed on two devices is settled as a record is: the
    /// one written last stands, and only one row is left.
    @Test func oneRoundChangedOnTwoDevicesKeepsTheLaterOne() throws {
        let (database, context) = try database()
        var round = LotteryEntry(round: "最速先行抽選", applications: 2)
        var oneDevice: [String: [String: LibraryLottery]] = [:]
        LibraryDatabase.writeLotteries([round], for: "1", rows: &oneDevice, entry: nil, dated: earlier, in: context)
        round.result = .lost
        var otherDevice: [String: [String: LibraryLottery]] = [:]
        LibraryDatabase.writeLotteries([round], for: "1", rows: &otherDevice, entry: nil, dated: later, in: context)
        try context.save()

        try LibraryDatabase.deduplicate(in: context)
        #expect(try context.fetch(FetchDescriptor<LibraryLottery>()).count == 1)
        #expect(try tracking("1", entry: nil, in: context).lotteries.map(\.result) == [.lost])
        withExtendedLifetime(database) {}
    }

    /// A list the entry kept that this build cannot read — a day in a form it
    /// does not know, as a later build might write one — reads as none, and
    /// a note edited beside it leaves it as it was.
    @Test func aListThisBuildCannotReadIsNotWrittenOverByANote() throws {
        let (database, context) = try database()
        let entry = LibraryEntry(eventID: "1")
        context.insert(entry)
        let unreadable = #"[{"applications":2,"day":"2026-10-12T09:00","id":"5A0B8C1E-7C11-4B7B-9D51-2F0E3C8A1B22","result":"pending"}]"#
        entry.lotteries = unreadable
        #expect(entry.tracking.lotteries.isEmpty)

        var noted = entry.tracking
        noted.note = "front row"
        entry.tracking = noted
        #expect(entry.note == "front row")
        #expect(entry.lotteries == unreadable)
        withExtendedLifetime(database) {}
    }

    /// A round carrying a key this build has never heard of reads back
    /// without it, and keeps it while another round beside it changes; the
    /// reader changing that round is their answer.
    @Test func aRoundWithAKeyFromALaterBuildKeepsItThroughAnEdit() throws {
        let (database, context) = try database()
        let later = #"{"applications":3,"id":"5A0B8C1E-7C11-4B7B-9D51-2F0E3C8A1B22","paidBy":"2026-10-20","result":"lost","round":"最速先行抽選"}"#
        let row = LibraryLottery(eventID: "1", entryID: "5A0B8C1E-7C11-4B7B-9D51-2F0E3C8A1B22")
        context.insert(row)
        row.entry = later
        row.modified = earlier
        #expect(!readsBackWhole(later))

        var list = try tracking("1", entry: nil, in: context).lotteries
        #expect(list.map(\.applications) == [3])
        list.append(LotteryEntry(round: "プレイガイド先行"))
        try writeLotteries(list, for: "1", entry: nil, dated: .now, in: context)
        #expect(row.entry == later)

        list = try tracking("1", entry: nil, in: context).lotteries
        list[0].result = .won(nil)
        try writeLotteries(list, for: "1", entry: nil, dated: .now, in: context)
        #expect(readsBackWhole(row.entry))
        #expect(try tracking("1", entry: nil, in: context).lotteries.map(\.isWon) == [true, false])
        withExtendedLifetime(database) {}
    }

    /// Whether this build reads back exactly what a row holds.
    private func readsBackWhole(_ text: String) -> Bool {
        LotteryEntry.entry(inRow: text).map(LotteryEntry.rowText(of:)) == text
    }

    /// A round written in a form this build cannot read at all — a results
    /// day as a later build might write one.
    private let unreadableRound =
        #"{"applications":2,"day":"2026-10-12T09:00","id":"5A0B8C1E-7C11-4B7B-9D51-2F0E3C8A1B22","result":"pending","round":"最速先行抽選"}"#

    private func unreadableRow(in context: ModelContext) -> LibraryLottery {
        let row = LibraryLottery(eventID: "1", entryID: "5A0B8C1E-7C11-4B7B-9D51-2F0E3C8A1B22")
        context.insert(row)
        row.entry = unreadableRound
        row.modified = earlier
        return row
    }

    /// A round this build cannot read is in no list it reads, and a round
    /// added or changed beside it does not take it out: on the device that
    /// wrote it, it is the reader's. Emptying the whole record does.
    @Test func aRoundThisBuildCannotReadOutlivesAnEditBesideIt() throws {
        let (database, context) = try database()
        let row = unreadableRow(in: context)
        #expect(row.holdsUnreadableRound)

        var list = try tracking("1", entry: nil, in: context).lotteries
        #expect(list.isEmpty)
        list.append(LotteryEntry(round: "プレイガイド先行"))
        try writeLotteries(list, for: "1", entry: nil, dated: .now, in: context)
        try writeLotteries([], for: "1", entry: nil, dated: .now, in: context)
        #expect(!row.isRemoved)
        #expect(row.entry == unreadableRound)

        var rows = LibraryDatabase.lotteryIndex(try context.fetch(FetchDescriptor<LibraryLottery>()))
        LibraryDatabase.writeLotteries([], for: "1", rows: &rows, entry: nil, dated: .now, clearing: true, in: context)
        #expect(row.isRemoved)
        withExtendedLifetime(database) {}
    }

    /// The store's own archive merged back — what the old iCloud zone, a
    /// reopened file and a restore all do for the events they say nothing
    /// new about — writes nothing: not the rounds' dates, and not a round
    /// this build cannot read.
    @Test func theStoreMergedBackOntoItselfWritesNothing() throws {
        let (database, context) = try database()
        let entry = LibraryEntry(eventID: "1")
        context.insert(entry)
        entry.give(LibraryEntry.Answers(inLibrary: true, tracking: Tracking(note: "front row")),
                   dated: [.inLibrary: earlier, .tracking: earlier])
        entry.modified = earlier
        let first = LotteryEntry(round: "最速先行抽選", applications: 2)
        let second = LotteryEntry(round: "プレイガイド先行")
        try writeLotteries([first], for: "1", entry: entry, dated: earlier, in: context)
        try writeLotteries([first, second], for: "1", entry: entry, dated: later, in: context)
        let unreadable = unreadableRow(in: context)
        try context.save()

        let held = try LibraryDatabase.archive(in: context)
        #expect(try !LibraryDatabase.apply(held.merging(LibraryArchive()), to: context))
        #expect(!context.hasChanges)
        let firstRow = try #require(try lotteryRows("1", in: context)?[first.id.uuidString])
        #expect(firstRow.modified.toTheMillisecond == earlier.toTheMillisecond)
        #expect(!unreadable.isRemoved)
        withExtendedLifetime(database) {}
    }

    /// A restore raises an event this device holds nothing for as of now,
    /// and its rounds with it — a round taken out here comes back.
    @Test func aRestoreBringsBackARoundTakenOutHere() throws {
        let (database, context) = try database()
        let round = LotteryEntry(round: "最速先行抽選", applications: 2)
        try writeLotteries([round], for: "1", entry: nil, dated: earlier, in: context)
        try writeLotteries([], for: "1", entry: nil, dated: earlier, in: context)
        try context.save()
        var backup = LibraryArchive()
        backup.membership["1"] = Stamped(true, at: earlier)
        backup.tracking["1"] = Stamped(Tracking(lotteries: [round]), at: earlier)

        let restored = try LibraryDatabase.archive(in: context).restoring(backup)
        #expect(try LibraryDatabase.apply(restored, to: context))
        let row = try #require(try lotteryRows("1", in: context)?[round.id.uuidString])
        #expect(!row.isRemoved)
        #expect(row.modified > later)
        withExtendedLifetime(database) {}
    }

    /// A ticket an older build marked bought reads as a won entry, and moves
    /// into rows with the list — so the entry, once taken out, does not come
    /// back.
    @Test func aTicketMarkedBoughtMovesIntoRowsWithTheList() throws {
        let (database, context) = try database()
        let entry = LibraryEntry(eventID: "1")
        context.insert(entry)
        entry.ticket = TicketStatus.purchased.rawValue
        entry.lotteryEntries = 2
        #expect(try tracking("1", entry: entry, in: context).hasTicket)
        #expect(try tracking("1", entry: entry, in: context).lotteries.map(\.applications) == [2])

        try writeLotteries([], for: "1", entry: entry, dated: later, in: context)
        #expect(try !tracking("1", entry: entry, in: context).hasTicket)
        #expect(try tracking("1", entry: entry, in: context).lotteries.isEmpty)
        withExtendedLifetime(database) {}
    }

    /// An entry folded into another does not touch the event's rounds, and
    /// carries across a list it kept from before rows.
    @Test func aFoldCarriesTheListAnEntryKeptFromBeforeRows() throws {
        let (database, context) = try database()
        entry("1", LibraryEntry.Answers(inLibrary: true), dated: [.inLibrary: later], in: context)
        let older = entry("1", LibraryEntry.Answers(tracking: Tracking(note: "front row")),
                          dated: [.tracking: earlier], in: context)
        older.lotteryEntries = 2
        try context.save()

        try LibraryDatabase.deduplicate(in: context)
        let kept = try #require(try entries("1", in: context).first)
        #expect(kept.tracking.note == "front row")
        #expect(kept.tracking.lotteries.map(\.applications) == [2])
        withExtendedLifetime(database) {}
    }

    @Test func aHeartOnOneEntryAndACostOnAnotherBothStand() throws {
        let (database, context) = try database()
        entry("1", LibraryEntry.Answers(isFavorite: true), dated: [.favorite: earlier], in: context)
        entry("1", LibraryEntry.Answers(tracking: Tracking(cost: 9000)), dated: [.tracking: later], in: context)
        try context.save()

        try LibraryDatabase.deduplicate(in: context)
        let kept = try #require(try entries("1", in: context).first)
        #expect(kept.isFavorite)
        #expect(kept.tracking.cost == 9000)
        withExtendedLifetime(database) {}
    }

    /// The tracking record is one part: a ticket on one entry and a seat on
    /// another are two copies of it, and the later copy stands.
    @Test func twoTrackingRecordsKeepTheLaterOne() throws {
        let (database, context) = try database()
        entry("1", LibraryEntry.Answers(tracking: Tracking(ticket: .purchased)), dated: [.tracking: earlier], in: context)
        entry("1", LibraryEntry.Answers(tracking: Tracking(seat: "A12")), dated: [.tracking: later], in: context)
        try context.save()

        try LibraryDatabase.deduplicate(in: context)
        #expect(try entries("1", in: context).map(\.tracking) == [Tracking(seat: "A12")])
        withExtendedLifetime(database) {}
    }

    /// Delete All dates every part, so an older answer on an entry it never
    /// saw goes too — and one given after it stays.
    @Test func deleteAllOutranksOlderAnswersOnAnotherEntry() throws {
        let (database, context) = try database()
        // Between ``earlier`` and ``later``.
        let emptied = Date.now.addingTimeInterval(-120)
        entry("1", LibraryEntry.Answers(), dated: [.inLibrary: emptied, .favorite: emptied, .tracking: emptied],
              in: context)
        entry("1", written, dated: [.inLibrary: earlier, .favorite: earlier, .tracking: earlier], in: context)
        entry("2", LibraryEntry.Answers(), dated: [.inLibrary: emptied, .favorite: emptied, .tracking: emptied],
              in: context)
        entry("2", LibraryEntry.Answers(tracking: Tracking(note: "after")), dated: [.tracking: later], in: context)
        try context.save()

        try LibraryDatabase.deduplicate(in: context)
        #expect(try entries("1", in: context).map(\.answers) == [LibraryEntry.Answers()])
        #expect(try entries("2", in: context).map(\.tracking.note) == ["after"])
        withExtendedLifetime(database) {}
    }

    /// An entry an older build wrote keeps its date for the parts left alone
    /// once another part is given.
    @Test func anUndatedEntryKeepsItsDateForThePartsLeftAlone() throws {
        let (database, context) = try database()
        let held = LibraryEntry(eventID: "1")
        context.insert(held)
        held.give(LibraryEntry.Answers(inLibrary: true, tracking: Tracking(note: "front row")), dated: [:])
        held.modified = earlier.toTheMillisecond
        #expect(held.changed(.favorite) == earlier.toTheMillisecond)

        var hearted = held.answers
        hearted.isFavorite = true
        held.give(hearted, dated: [.favorite: later])
        #expect(held.changed(.favorite) == later.toTheMillisecond)
        #expect(held.changed(.tracking) == earlier.toTheMillisecond)
        #expect(held.changed(.inLibrary) == earlier.toTheMillisecond)
        withExtendedLifetime(database) {}
    }

    /// Each record an archive holds dates its own part, and a part it holds
    /// nothing for was never given.
    @Test func anArchiveDatesEachPartOfAnEntry() throws {
        let (database, context) = try database()
        var archive = LibraryArchive()
        archive.membership["1"] = Stamped(true, at: earlier)
        archive.tracking["1"] = Stamped(Tracking(note: "front row"), at: later)
        try stored(archive, in: context)
        let entry = try #require(try entries("1", in: context).first)
        #expect(entry.changed(.inLibrary) == earlier.toTheMillisecond)
        #expect(entry.changed(.tracking) == later.toTheMillisecond)
        #expect(entry.changed(.favorite) == .distantPast)

        let out = try LibraryDatabase.archive(in: context)
        #expect(out.membership["1"]?.modified == earlier.toTheMillisecond)
        #expect(out.tracking["1"]?.modified == later.toTheMillisecond)
        withExtendedLifetime(database) {}
    }

    @Test func twoRowsOfFactsKeepTheLaterReadOfThePage() throws {
        let (database, context) = try database()
        for (title, read) in [("Moved to the big hall", later), ("Live", earlier)] {
            var event = Fixtures.event(id: "1", title: title, isDetailed: true)
            event.readAt = read
            let row = LibraryEvent(eventID: "1")
            context.insert(row)
            row.write(event)
        }
        try context.save()

        try LibraryDatabase.deduplicate(in: context)
        let rows = try context.fetch(FetchDescriptor<LibraryEvent>())
        #expect(rows.map(\.facts?.title) == ["Moved to the big hall"])
        withExtendedLifetime(database) {}
    }

    /// A device writes its settings row the first time the reader links an
    /// account or names a group, whether or not the other device's has reached
    /// it: neither may be lost to the fold, nor what an older build kept there.
    @Test func twoSettingsRowsKeepWhatEachWroteLast() throws {
        let (database, context) = try database()
        let linked = LibrarySettings()
        context.insert(linked)
        linked.eventernoteAccount = Stamped("reader", at: earlier)
        linked.eventernoteProfile = LinkedProfile(name: "Reader")
        let searched = LibrarySettings()
        context.insert(searched)
        searched.groups = Stamped([PerformerGroup(name: "MyGO!!!!!", members: ["羊宮妃那"])], at: later)
        searched.searches = Stamped(["MyGO"], at: later)
        try context.save()

        #expect(try LibraryDatabase.deduplicate(in: context))
        let rows = try context.fetch(FetchDescriptor<LibrarySettings>())
        #expect(rows.count == 1)
        #expect(rows.first?.account == "reader")
        #expect(rows.first?.eventernoteProfile?.name == "Reader")
        #expect(rows.first?.groups.value.map(\.name) == ["MyGO!!!!!"])
        #expect(rows.first?.recentSearches == ["MyGO"])
        withExtendedLifetime(database) {}
    }

    /// One device searching and another reading the account, before either has
    /// heard of the other.
    @Test func twoRowsOfRecentsKeepWhatEachWroteLast() throws {
        let (database, context) = try database()
        for (searches, searched, read) in [(["MyGO"], later, earlier), (["Roselia"], earlier, later)] {
            let row = LibraryRecents()
            context.insert(row)
            row.searches = Stamped(searches, at: searched)
            row.lastImported = read
        }
        try context.save()

        #expect(try LibraryDatabase.deduplicate(in: context))
        let rows = try context.fetch(FetchDescriptor<LibraryRecents>())
        #expect(rows.map(\.recentSearches) == [["MyGO"]])
        #expect(rows.map(\.lastImported) == [later])
        #expect(rows.map(\.lastRefreshed) == [.distantPast])
        withExtendedLifetime(database) {}
    }

    /// Of two accounts the one read last, with nothing of the other.
    @Test func twoRowsOfRecentsKeepOneAccount() throws {
        let (database, context) = try database()
        for (account, read) in [("one", earlier), ("two", later)] {
            let row = LibraryRecents()
            context.insert(row)
            row.account = account
            row.profile = LinkedProfile(name: account, avatarURL: URL(string: "https://example.com/\(account).png"))
            row.lastImported = read
            if account == "one" { row.lastRefreshed = read }
        }
        try context.save()

        #expect(try LibraryDatabase.deduplicate(in: context))
        let rows = try context.fetch(FetchDescriptor<LibraryRecents>())
        #expect(rows.map(\.account) == ["two"])
        #expect(rows.first?.profile == LinkedProfile(name: "two", avatarURL: URL(string: "https://example.com/two.png")))
        #expect(rows.map(\.lastImported) == [later])
        #expect(rows.map(\.lastRefreshed) == [.distantPast])
        withExtendedLifetime(database) {}
    }

    /// What a build before ``LibraryRecents`` kept on the settings is read
    /// until something later is written, and goes into a backup.
    @Test func whatAnOlderBuildKeptOnTheSettingsIsRead() throws {
        let (database, context) = try database()
        let settings = LibrarySettings()
        context.insert(settings)
        settings.searches = Stamped(["MyGO"], at: earlier)
        settings.lastRefreshed = earlier
        settings.lastImported = later
        try context.save()

        let held = try LibraryDatabase.archive(in: context)
        #expect(held.recentSearches == Stamped(["MyGO"], at: earlier))
        #expect(held.lastRefreshed == earlier)
        #expect(held.lastImported == later)
        // Nothing later in it, so nothing to write.
        #expect(try LibraryDatabase.apply(held, to: context) == false)

        let row = LibraryRecents()
        row.searches = Stamped(["Roselia"], at: later)
        let recents = Recents(row, settings: settings)
        #expect(recents.searches.value == ["Roselia"])
        #expect(recents.lastRefreshed == earlier)
        #expect(Recents(nil, settings: nil).lastImported == nil)
        withExtendedLifetime(database) {}
    }

    @Test func aReadWhoseEventHasGoneIsDeleted() throws {
        let (database, context) = try database()
        let past = Date.now.addingTimeInterval(-30 * 24 * 60 * 60)
        for (id, day) in [("gone", past), ("ahead", ahead)] {
            let mark = FollowingReadMark(eventID: id)
            context.insert(mark)
            mark.read = Stamped(FollowingRead(fingerprint: "x", day: day), at: earlier)
        }
        try context.save()

        #expect(try LibraryDatabase.pruneReads(in: context))
        #expect(try context.fetch(FetchDescriptor<FollowingReadMark>()).map(\.eventID) == ["ahead"])
        withExtendedLifetime(database) {}
    }

    // MARK: - What older builds kept

    /// A row as the builds before entries left it: the heart and the tracking
    /// record on the event's own row.
    private func legacyRow(_ id: Event.ID, in context: ModelContext) -> LibraryEvent {
        let row = LibraryEvent(eventID: id)
        context.insert(row)
        row.write(Fixtures.event(id: id))
        row.isFavorite = true
        row.favoriteChanged = earlier
        row.note = "front row"
        row.trackingChanged = earlier
        return row
    }

    @Test func whatAnOlderBuildKeptBecomesAnEntry() throws {
        let (database, context) = try database()
        let row = legacyRow("1", in: context)
        // On the row as the first builds kept it, and newer in its own record.
        row.inLibrary = true
        row.inLibraryChanged = earlier
        let membership = LibraryMembership(eventID: "1")
        context.insert(membership)
        membership.inLibrary = false
        membership.changed = later
        try context.save()

        #expect(try LibraryDatabase.adoptLegacyRecords(in: context))
        let entry = try #require(try entries("1", in: context).first)
        #expect(entry.inLibrary == false)
        #expect(entry.isFavorite)
        #expect(entry.tracking.note == "front row")
        #expect(entry.modified == later.toTheMillisecond)
        #expect(entry.kept?.title == "Live")
        withExtendedLifetime(database) {}
    }

    /// A device reinstalled, or newly set up, opens its store empty and only
    /// then hears from iCloud what an older build left there. Taken in once
    /// per device, on that first empty open, it was never taken in at all.
    @Test func whatAnOlderBuildLeftIsTakenInWhenItLandsLater() throws {
        let (database, context) = try database()
        let row = legacyRow("1", in: context)
        row.inLibrary = true
        row.inLibraryChanged = earlier
        let membership = LibraryMembership(eventID: "2")
        context.insert(membership)
        membership.inLibrary = true
        membership.changed = earlier
        try context.save()

        // What every import from iCloud is followed by.
        try LibraryDatabase.settle(in: context)
        let entry = try #require(try entries("1", in: context).first)
        #expect(entry.inLibrary)
        #expect(entry.tracking.note == "front row")
        #expect(try entries("2", in: context).map(\.inLibrary) == [true])

        // And the next import finds nothing more to do.
        #expect(try LibraryDatabase.adoptLegacyRecords(in: context) == false)
        withExtendedLifetime(database) {}
    }

    /// A plan's rows can land before its entry. What an older build left knows
    /// nothing of a plan, and is applied with no merge to settle it.
    @Test func takingInAnOlderRecordLeavesAPlanThatLandedFirst() throws {
        let (database, context) = try database()
        _ = legacyRow("1", in: context)
        let time = EventReminder(title: "物販開始", day: CalendarDay(year: 2027, month: 5, day: 9),
                                 minute: 12 * 60, lead: 30)
        var plan: [String: [String: LibraryPlanItem]] = [:]
        LibraryDatabase.writePlan([time], for: "1", rows: &plan, dated: earlier, in: context)
        try context.save()

        #expect(try LibraryDatabase.adoptLegacyRecords(in: context))
        let held = LibraryDatabase.planIndex(try context.fetch(FetchDescriptor<LibraryPlanItem>()))["1"]
        #expect(LibraryDatabase.planItems(EventReminder.self, in: held) == [time])
        #expect(held?[time.id.uuidString]?.isRemoved == false)
        #expect(try entries("1", in: context).first?.tracking.note == "front row")
        withExtendedLifetime(database) {}
    }

    /// An entry already there is the reader's answer, whatever an older build
    /// left beside it.
    @Test func anEntryAlreadyThereIsLeftAlone() throws {
        let (database, context) = try database()
        _ = legacyRow("1", in: context)
        let entry = LibraryEntry(eventID: "1")
        context.insert(entry)
        entry.inLibrary = true
        entry.modified = earlier
        try context.save()

        #expect(try LibraryDatabase.adoptLegacyRecords(in: context) == false)
        #expect(try entries("1", in: context).map(\.isFavorite) == [false])
        withExtendedLifetime(database) {}
    }

    /// A removal an older build left, with nothing else said of the event,
    /// needs no entry — and makes none, so it is not found unanswered and
    /// taken in again on every open and every import.
    @Test func aBareRemovalAnOlderBuildLeftIsNotTakenInOverAndOver() throws {
        let (database, context) = try database()
        let membership = LibraryMembership(eventID: "1")
        context.insert(membership)
        membership.inLibrary = false
        membership.changed = earlier
        try context.save()

        #expect(try LibraryDatabase.adoptLegacyRecords(in: context) == false)
        #expect(try entries("1", in: context).isEmpty)
        withExtendedLifetime(database) {}
    }

    @Test func aReadAnOlderBuildKeptOnTheRowBecomesAMark() throws {
        let (database, context) = try database()
        let row = LibraryEvent(eventID: "3")
        context.insert(row)
        row.readFingerprint = "x"
        row.readDay = ahead
        row.readChanged = earlier
        try context.save()

        #expect(try LibraryDatabase.adoptLegacyRecords(in: context))
        let marks = try context.fetch(FetchDescriptor<FollowingReadMark>())
        #expect(marks.map(\.read?.value.fingerprint) == ["x"])
        withExtendedLifetime(database) {}
    }

    /// The builds before entries dropped the facts of an event nothing kept by
    /// clearing a flag, and left the columns: an event taken out there and
    /// kept again here still has something to show.
    @Test func factsAnOlderBuildDroppedAreReadBack() throws {
        let (database, context) = try database()
        let row = LibraryEvent(eventID: "1")
        context.insert(row)
        row.write(Fixtures.event(id: "1", title: "Live"))
        row.hasFacts = false
        #expect(row.facts?.title == "Live")
        #expect(LibraryEvent(eventID: "2").facts == nil)
        withExtendedLifetime(database) {}
    }

    // MARK: - How sync stands

    @Test func deletingTheZoneFromICloudIsItsOwnStatus() {
        #expect(LibraryDatabase.status(for: CKError(.userDeletedZone)) == .cloudDataDeleted)
    }

    /// A partial failure says what went wrong inside it: iCloud full, as a
    /// batch of exports says it, and not the records only turned away with it.
    @Test func aPartialFailureIsReadByWhatFailedInsideIt() {
        let full = CKError(.partialFailure, userInfo: [CKPartialErrorsByItemIDKey: [
            CKRecord.ID(recordName: "a"): CKError(.batchRequestFailed),
            CKRecord.ID(recordName: "b"): CKError(.quotaExceeded),
        ]])
        #expect(LibraryDatabase.status(for: full) == .iCloudFull)
        let offline = CKError(.partialFailure, userInfo: [CKPartialErrorsByItemIDKey: [
            CKRecord.ID(recordName: "a"): CKError(.networkUnavailable),
        ]])
        #expect(LibraryDatabase.status(for: offline) == .offline)
    }

    /// The deletion usually arrives as one record's answer inside a partial
    /// failure rather than as the whole error.
    @Test func aDeletedZoneInsideAPartialFailureIsFound() {
        let zone = CKRecordZone.ID(zoneName: "com.apple.coredata.cloudkit.zone")
        let error = CKError(.partialFailure, userInfo: [CKPartialErrorsByItemIDKey: [zone: CKError(.userDeletedZone)]])
        #expect(LibraryDatabase.status(for: error) == .cloudDataDeleted)
    }

    typealias Outcomes = LibraryDatabase.SyncOutcomes

    /// An export that succeeds says nothing about the import that failed.
    @Test func anImportThatFailedStaysSaidPastAnExport() {
        var outcomes = Outcomes()
        outcomes.record(.import, failure: .failed("refused"))
        outcomes.record(.export, failure: nil)
        #expect(outcomes.status == .failed("refused"))
        outcomes.record(.import, failure: nil)
        #expect(outcomes.status == .synced)
    }

    /// The other device's writes keep arriving while this one's are refused:
    /// iCloud Full stays said until an export gets through.
    @Test func iCloudFullStaysSaidPastAnImport() {
        var outcomes = Outcomes()
        outcomes.record(.export, failure: .iCloudFull)
        outcomes.record(.import, failure: nil)
        #expect(outcomes.status == .iCloudFull)
        outcomes.record(.export, failure: nil)
        #expect(outcomes.status == .synced)
    }

    /// Offline is over once anything gets through.
    @Test func beingOfflineEndsWithAnySuccess() {
        var outcomes = Outcomes()
        outcomes.record(.import, failure: .offline)
        #expect(outcomes.status == .offline)
        outcomes.record(.export, failure: nil)
        #expect(outcomes.status == .synced)
    }

    @Test func otherErrorsKeepTheirStatus() {
        #expect(LibraryDatabase.status(for: CKError(.quotaExceeded)) == .iCloudFull)
        #expect(LibraryDatabase.status(for: CKError(.networkUnavailable)) == .offline)
        #expect(LibraryDatabase.status(for: CKError(.notAuthenticated)) == .signedOut)
    }

    // MARK: - The library file

    private func file() throws -> LibraryFile {
        let directory = FileManager.default.temporaryDirectory
            .appending(path: "LibraryDatabaseTests-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        var file = LibraryFile()
        file.url = directory.appending(path: "library.json")
        return file
    }

    private func exists(_ url: URL) -> Bool {
        FileManager.default.fileExists(atPath: url.path(percentEncoded: false))
    }

    @Test func theLibraryFileMovesInOnceAndIsSetAside() throws {
        let file = try file()
        defer { try? FileManager.default.removeItem(at: file.url.deletingLastPathComponent()) }
        file.save(library())
        let (database, context) = try database()

        database.moveIn(from: file)
        #expect(Answers(try LibraryDatabase.archive(in: context)) == Answers(library()))
        #expect(!exists(file.url))
        #expect(exists(file.retiredURL))

        let again = database.moveIn(from: file)
        #expect(again?.archive.holdsNothing == true)
        #expect(Answers(try LibraryDatabase.archive(in: context)) == Answers(library()))
    }

    /// A store that already holds a newer answer — synced in from another
    /// device — keeps it.
    @Test func movingInMergesWithWhatTheStoreHolds() throws {
        let file = try file()
        defer { try? FileManager.default.removeItem(at: file.url.deletingLastPathComponent()) }
        file.save(library())
        let (database, context) = try database()
        var kept = LibraryArchive()
        kept.membership["1"] = Stamped(true, at: earlier)
        try stored(kept, in: context)
        let entry = try #require(try entries("1", in: context).first)
        let now = Date.now
        entry.give(LibraryEntry.Answers(inLibrary: false), dated: [.inLibrary: now])
        entry.modified = now.toTheMillisecond
        try context.save()

        database.moveIn(from: file)
        let archive = try LibraryDatabase.archive(in: context)
        #expect(!archive.isInLibrary("1"))
        #expect(archive.isInLibrary("2"))
    }
}
