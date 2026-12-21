import Foundation
import SwiftData
import Testing
@testable import Eventrail

/// A pass — 2DAYS通しチケット — is one round for several events: one row
/// whichever of them it is written from, in the record of each, counted once
/// wherever things are added up across events, with one price.
@MainActor
struct PassTests {
    let won = LotteryChoice(seatClass: "一般席", quantity: 1)

    func pass(for shows: [String], won: Bool = false, price: Money? = nil) -> LotteryEntry {
        var entry = LotteryEntry(round: "最速先行抽選", applications: 2, choices: [self.won],
                                 result: won ? .won(self.won.id) : .pending)
        entry.setShows(shows)
        entry.price = price
        return entry
    }

    func store() -> EventStore {
        EventStore(database: LibraryDatabase(at: .memory, syncing: false), libraryFile: nil,
                   calendar: nil, venues: nil, pageReads: nil, editHistories: nil, readCopies: nil)
    }

    let day1 = Fixtures.event(id: "1", title: "MyGO!!!!! 10th LIVE【DAY1】", venue: "Kアリーナ横浜",
                              date: Fixtures.day(fromToday: 30), performers: ["MyGO!!!!!"])
    let day2 = Fixtures.event(id: "2", title: "MyGO!!!!! 10th LIVE【DAY2】", venue: "Kアリーナ横浜",
                              date: Fixtures.day(fromToday: 31), performers: ["MyGO!!!!!"])

    // MARK: The round

    /// A round of one event is the same text it was before passes, so it is
    /// not a change to send; a pass's shows and price come back as written.
    @Test func aPassComesBackAsWrittenAndARoundOfOneEventIsUnchanged() throws {
        let single = LotteryEntry(round: "最速先行抽選")
        let text = LotteryEntry.rowText(of: single)
        #expect(!text.contains("shows") && !text.contains("cost") && !text.contains("currency"))

        let written = pass(for: ["1", "2"], price: Money(amount: 17600, currency: "JPY"))
        let read = try #require(LotteryEntry.entry(inRow: LotteryEntry.rowText(of: written)))
        #expect(read == written)
        #expect(read.spansShows)
        #expect(read.price == Money(amount: 17600, currency: "JPY"))
    }

    /// Shows are set without repeats, and one left is no pass.
    @Test func oneShowLeftIsARoundOfThatEvent() {
        var entry = LotteryEntry()
        entry.setShows(["1", "2", "1"])
        #expect(entry.shows == ["1", "2"])
        entry.setShows(["1"])
        #expect(entry.shows.isEmpty)
        #expect(!entry.spansShows)
    }

    // MARK: Rows

    func rows(in context: ModelContext) throws -> [String: [String: LibraryLottery]] {
        LibraryDatabase.lotteryIndex(try context.fetch(FetchDescriptor<LibraryLottery>()))
    }

    func tracking(_ id: String, in context: ModelContext) throws -> Tracking {
        let rows = try rows(in: context)
        return LibraryDatabase.tracking(of: nil, rows: rows[id], shared: LibraryDatabase.sharedIndex(rows)[id])
    }

    func write(_ list: [LotteryEntry], for id: String, in context: ModelContext) throws {
        var rows = try rows(in: context)
        var shared = LibraryDatabase.sharedIndex(rows)
        LibraryDatabase.writeRounds(list, for: id, rows: &rows, shared: &shared, entry: nil, dated: .now, in: context)
    }

    /// Written from DAY1, the pass is one row of no event's, and DAY2 reads
    /// it; changed from DAY2, it is the same row changed.
    @Test func aPassIsOneRowEveryOneOfItsEventsReads() throws {
        let database = LibraryDatabase(at: .memory, syncing: false)
        let context = database.context
        let own = LotteryEntry(round: "プレイガイド先行")
        var written = pass(for: ["1", "2"])
        try write([own, written], for: "1", in: context)

        let all = try context.fetch(FetchDescriptor<LibraryLottery>())
        #expect(all.filter { $0.eventID == LibraryLottery.sharedEventID }.count == 1)
        #expect(all.filter { $0.eventID == "1" }.map(\.entryID) == [own.id.uuidString])
        #expect(try tracking("1", in: context).lotteries.map(\.id) == [own.id, written.id])
        #expect(try tracking("2", in: context).lotteries.map(\.id) == [written.id])

        written.result = .won(won.id)
        try write([written], for: "2", in: context)
        #expect(try tracking("1", in: context).lotteries.last?.isWon == true)
        #expect(try context.fetch(FetchDescriptor<LibraryLottery>())
            .filter { $0.eventID == LibraryLottery.sharedEventID }.count == 1)
    }

    /// A round of DAY1 given DAY2 moves to the pass's row, its id kept; a
    /// pass taken out of one event's list goes from every one.
    @Test func aRoundMovesIntoAPassAndAPassTakenOutGoesEverywhere() throws {
        let database = LibraryDatabase(at: .memory, syncing: false)
        let context = database.context
        var round = LotteryEntry(round: "最速先行抽選")
        try write([round], for: "1", in: context)
        round.setShows(["1", "2"])
        try write([round], for: "1", in: context)

        let own = try rows(in: context)["1"]?[round.id.uuidString]
        #expect(own?.isRemoved == true)
        #expect(try tracking("1", in: context).lotteries.map(\.id) == [round.id])
        #expect(try tracking("2", in: context).lotteries.map(\.id) == [round.id])

        try write([], for: "2", in: context)
        #expect(try tracking("1", in: context).lotteries.isEmpty)
        #expect(try tracking("2", in: context).lotteries.isEmpty)
    }

    /// A backup carries the pass in each event's record; read back, it is
    /// one row again.
    @Test func aPassInABackupIsOneRowAgain() throws {
        let from = LibraryDatabase(at: .memory, syncing: false)
        for id in ["1", "2"] {
            let entry = LibraryEntry(eventID: id)
            entry.inLibrary = true
            from.context.insert(entry)
        }
        let written = pass(for: ["1", "2"], won: true, price: Money(amount: 17600, currency: "JPY"))
        try write([written], for: "1", in: from.context)
        try from.context.save()
        let archive = try LibraryDatabase.archive(in: from.context)
        #expect(archive.tracking["1"]?.value.lotteries == [written])
        #expect(archive.tracking["2"]?.value.lotteries == [written])

        let to = LibraryDatabase(at: .memory, syncing: false)
        try LibraryDatabase.apply(archive, to: to.context)
        let rows = try to.context.fetch(FetchDescriptor<LibraryLottery>()).filter { !$0.isRemoved }
        #expect(rows.count == 1)
        #expect(rows.first?.eventID == LibraryLottery.sharedEventID)
        #expect(try tracking("2", in: to.context).lotteries == [written])
    }

    // MARK: The store

    /// A pass saved on DAY1 naming DAY2 — a Following date — adds DAY2 to
    /// the library, and won and paid gives both their ticket.
    @Test func aPassSavedAddsItsOtherShowsAndGivesEachATicket() {
        let store = store()
        store.toggleLibraryMembership(day1)
        store.remember([day2])
        #expect(!store.isInLibrary(day2))

        store.setTracking(Tracking(lotteries: [pass(for: ["1", "2"], won: true)]), for: day1)
        #expect(store.isInLibrary(day2))
        #expect(store.tracking(for: day1).hasTicket)
        #expect(store.tracking(for: day2).hasTicket)
        #expect(store.tracking(for: day2).passHeld != nil)
    }

    /// Taking one show out of the library leaves the pass to the other;
    /// taking out the last takes the pass.
    @Test func aPassGoesWithTheLastOfItsShows() {
        let store = store()
        store.toggleLibraryMembership(day1)
        store.toggleLibraryMembership(day2)
        let written = pass(for: ["1", "2"], won: true)
        store.setTracking(Tracking(lotteries: [written]), for: day1)

        store.remove([day1])
        #expect(store.tracking(for: day2).lotteries.map(\.id) == [written.id])
        store.remove([day2])
        #expect(store.tracking(for: day2).lotteries.isEmpty)
        #expect(store.tracking(for: day1).lotteries.isEmpty)
    }

    /// A show taken out of the library while a pass still names it is not
    /// put back by the pass being written again.
    @Test func aShowTakenOutIsNotPutBackByThePass() {
        let store = store()
        store.toggleLibraryMembership(day1)
        store.toggleLibraryMembership(day2)
        var written = pass(for: ["1", "2"])
        store.setTracking(Tracking(lotteries: [written]), for: day1)
        store.remove([day1])

        written.result = .won(won.id)
        store.setTracking(store.tracking(for: day2).updatingLottery(written.id) { $0 = written }, for: day2)
        #expect(!store.isInLibrary(day1))
        #expect(store.tracking(for: day2).hasTicket)
    }

    // MARK: Counted once

    /// Over many events a pass is counted on the first still to come — and,
    /// with that one over, on the next.
    @Test func aPassIsCountedOnTheFirstOfItsShowsStillToCome() {
        let past = Fixtures.event(id: "1", date: Fixtures.day(fromToday: -3))
        let ahead = Fixtures.event(id: "2", date: Fixtures.day(fromToday: 3))
        let later = Fixtures.event(id: "3", date: Fixtures.day(fromToday: 4))
        let written = pass(for: ["1", "2", "3"])
        let record = Tracking(lotteries: [written])
        let owners = SharedRounds.owners(in: [later, past, ahead]) { _ in record }
        #expect(owners[written.id] == "2")
        let over = SharedRounds.owners(in: [past]) { _ in record }
        #expect(over[written.id] == "1")
        #expect(record.counted(on: "3", owners: owners).lotteries.isEmpty)
        #expect(record.counted(on: "2", owners: owners).lotteries.map(\.id) == [written.id])
    }

    /// The Tickets list and the to-dos have the pass once.
    @Test func theTicketsListHasAPassOnce() {
        var written = pass(for: ["1", "2"], won: true, price: Money(amount: 17600, currency: "JPY"))
        written.payment = TicketMoment(day: CalendarDay(Fixtures.day(fromToday: 10)))
        let record = Tracking(lotteries: [written])
        let list = TicketRoundList(events: [day1, day2]) { _ in record }
        #expect(list.rounds.count == 1)
        #expect(list.rounds.first?.event.id == "1")
        #expect(list.rounds.first?.cost == Money(amount: 17600, currency: "JPY"))
        #expect(TicketTodoList(events: [day1, day2]) { _ in record }.open.count == 1)
    }

    /// The Passport counts a pass as one round and one ticket, at its whole
    /// price, on the first of its shows — and an event's own cost only where
    /// its ticket is its own.
    @Test func thePassportCountsAPassOnce() {
        let first = Fixtures.event(id: "1", date: Fixtures.date(2025, 4, 29))
        let second = Fixtures.event(id: "2", date: Fixtures.date(2025, 4, 30))
        let written = pass(for: ["1", "2"], won: true, price: Money(amount: 17600, currency: "JPY"))
        var day2 = Tracking(lotteries: [written])
        // Left over from before it was a pass: its ticket is the pass, so
        // this is no ticket of its own.
        day2.cost = 8800
        let stats = PassportStats(events: [first, second]) { event in
            event.id == "1" ? Tracking(lotteries: [written]) : day2
        }
        #expect(stats.lotteryTally.rounds == 1)
        #expect(stats.lotteryEntries == 2)
        #expect(stats.tickets.count == 1)
        #expect(stats.ticketSpending == 17600)
        #expect(stats.tickets.first?.event.id == "1")
        #expect(stats.tickets.first?.shows == ["1", "2"])
    }

    // MARK: Prices and names

    /// An event whose ticket is a pass alone prints the pass's price; one
    /// with a ticket of its own, its own.
    @Test func aShowsTicketPriceIsThePassWhereThePassIsItsTicket() {
        let price = Money(amount: 17600, currency: "JPY")
        var record = Tracking(lotteries: [pass(for: ["1", "2"], won: true, price: price)])
        #expect(record.ticketPrice == price)
        record.lotteries.append(LotteryEntry(round: "一般発売"))
        record.cost = 9900
        #expect(record.ticketPrice == Money(amount: 9900, currency: "JPY"))
    }

    @Test func showsAreNamedByWhatTheirTitlesDifferIn() {
        #expect(ShowNames.labels(of: ["MyGO!!!!! 10th LIVE【DAY1】", "MyGO!!!!! 10th LIVE【DAY2】"])
            == ["DAY1", "DAY2"])
        #expect(ShowNames.labels(of: ["TOUR 2027 東京公演", "TOUR 2027 大阪公演"]) == ["東京公演", "大阪公演"])
        #expect(ShowNames.labels(of: ["Live", "Live"]) == nil)
        #expect(ShowNames.labels(of: ["Live"]) == nil)
    }

    /// The shows offered beside DAY1: DAY2 first, nothing past three months
    /// off or sharing nobody and no hall.
    @Test func theShowsOfferedAreNearAndShareABillOrAHall() {
        let farOff = Fixtures.event(id: "3", venue: "Kアリーナ横浜", date: Fixtures.day(fromToday: 130),
                                    performers: ["MyGO!!!!!"])
        let unrelated = Fixtures.event(id: "4", venue: "Elsewhere", date: Fixtures.day(fromToday: 31),
                                       performers: ["Someone"])
        let sameHall = Fixtures.event(id: "5", venue: "Kアリーナ横浜", date: Fixtures.day(fromToday: 40))
        let offered = SharedRounds.candidates(for: day1, among: [farOff, unrelated, sameHall, day2, day1],
                                              excluding: [])
        #expect(offered.map(\.id) == ["2", "5"])
    }

    // MARK: Choices for different shows

    let tokyo = Fixtures.event(id: "1", title: "TOUR 2027 東京公演", venue: "東京ガーデンシアター",
                               date: Fixtures.day(fromToday: 30), performers: ["MyGO!!!!!"])
    let osaka = Fixtures.event(id: "2", title: "TOUR 2027 大阪公演", venue: "大阪城ホール",
                               date: Fixtures.day(fromToday: 45), performers: ["MyGO!!!!!"])

    /// 第1希望 東京, 第2希望 大阪.
    func acrossShows(wonWith index: Int? = nil) -> LotteryEntry {
        var first = LotteryChoice(seatClass: "S席", quantity: 2)
        first.show = "1"
        var second = LotteryChoice(seatClass: "S席", quantity: 2)
        second.show = "2"
        var entry = LotteryEntry(round: "最速先行抽選", applications: 1, choices: [first, second])
        entry.setShows(["1", "2"])
        if let index { entry.result = .won(entry.choices[index].id) }
        return entry
    }

    func read(_ entry: LotteryEntry, on show: String) -> LotteryEntry {
        var copy = entry
        copy.readOn = show
        return copy
    }

    /// A choice's show is written only where it names one, so a choice
    /// written before is the same text; read back, it is as written.
    @Test func aChoicesShowComesBackAsWrittenAndAnOlderChoiceIsUnchanged() throws {
        let plain = LotteryChoice(seatClass: "S席")
        #expect(!LotteryEntry.rowText(of: LotteryEntry(choices: [plain])).contains("show\""))
        let written = acrossShows()
        let read = try #require(LotteryEntry.entry(inRow: LotteryEntry.rowText(of: written)))
        #expect(read.choices.map(\.show) == ["1", "2"])
        // Where it was read is no answer: not written, not compared.
        #expect(self.read(written, on: "2") == written)
        #expect(!LotteryEntry.rowText(of: self.read(written, on: "2")).contains("readOn"))
    }

    /// Won with 第2希望, the round gives 大阪 its ticket and 東京 none —
    /// there it went as a loss — while its own page says it was won.
    @Test func aChoiceWonForOneShowIsThatShowsTicketAlone() {
        let won = acrossShows(wonWith: 1)
        #expect(won.showWon == "2")
        #expect(!won.isPass)
        #expect(read(won, on: "2").holdsTicket)
        #expect(read(won, on: "2").wonChoice?.show == "2")
        #expect(!read(won, on: "1").holdsTicket)
        #expect(read(won, on: "1").outcome == .lost)
        #expect(read(won, on: "1").isWonForAnotherShow)
        #expect(read(won, on: "1").roundOutcome == .won(won.choices[1].id))
        // Waiting, it is pending everywhere.
        #expect(read(acrossShows(), on: "1").isPending)
        #expect(read(acrossShows(), on: "2").isPending)
    }

    /// A round whose choices name no show is a pass; won with a choice
    /// naming none beside one that names a show, the win is a pass too.
    @Test func aRoundIsAPassWhereItsWinNamesNoShow() {
        #expect(pass(for: ["1", "2"]).isPass)
        #expect(!acrossShows().isPass)
        var mixed = acrossShows()
        mixed.choices[0].show = nil
        mixed.result = .won(mixed.choices[0].id)
        #expect(mixed.isPass)
        #expect(mixed.showWon == nil)
        #expect(read(mixed, on: "2").holdsTicket)
    }

    /// A show taken off the round frees the choices that named it.
    @Test func aShowTakenOffFreesItsChoices() {
        var entry = acrossShows()
        entry.setShows(["1", "3"])
        #expect(entry.choices.map(\.show) == ["1", nil])
        entry.setShows(["1"])
        #expect(entry.choices.map(\.show) == [nil, nil])
    }

    /// Saved through the store from 東京 and won for 大阪, the ticket is
    /// 大阪's — and the round counted on 大阪, at 大阪's own cost.
    @Test func aChoiceWonThroughTheStoreGivesItsShowTheTicket() {
        let store = store()
        store.toggleLibraryMembership(tokyo)
        store.remember([osaka])
        store.setTracking(Tracking(lotteries: [acrossShows(wonWith: 1)]), for: tokyo)
        #expect(store.isInLibrary(osaka))
        #expect(!store.tracking(for: tokyo).hasTicket)
        #expect(store.tracking(for: osaka).hasTicket)
        #expect(store.tracking(for: osaka).ticketClass == "S席")
        #expect(store.tracking(for: osaka).passHeld == nil)

        var record = store.tracking(for: osaka)
        record.cost = 9900
        store.setTracking(record, for: osaka)
        let list = TicketRoundList(events: [tokyo, osaka]) { store.tracking(for: $0) }
        #expect(list.rounds.map(\.event.id) == ["2"])
        #expect(list.rounds.first?.cost == Money(amount: 9900, currency: "JPY"))
    }

    /// Counted on the show its choice won, and on none of a list that
    /// leaves that show out.
    @Test func aWonChoiceIsCountedOnItsShowOrNowhere() {
        let won = acrossShows(wonWith: 1)
        let owners = SharedRounds.owners(in: [tokyo, osaka]) { _ in Tracking(lotteries: [won]) }
        #expect(owners[won.id] == "2")
        let without = SharedRounds.owners(in: [tokyo]) { _ in Tracking(lotteries: [won]) }
        #expect(Tracking(lotteries: [won]).counted(on: "1", owners: without).lotteries.isEmpty)
    }

    /// The Passport counts the round once, as won, and its ticket at the
    /// won show's own cost.
    @Test func thePassportCountsAWonChoiceOnItsShow() {
        let tokyo = Fixtures.event(id: "1", date: Fixtures.date(2025, 4, 29))
        let osaka = Fixtures.event(id: "2", date: Fixtures.date(2025, 5, 14))
        let won = acrossShows(wonWith: 1)
        let stats = PassportStats(events: [tokyo, osaka]) { event in
            var record = Tracking(lotteries: [self.read(won, on: event.id)])
            if event.id == "2" { record.cost = 9900 }
            return record
        }
        #expect(stats.lotteryTally.rounds == 1)
        #expect(stats.lotteryTally.won == 1)
        #expect(stats.tickets.map(\.event.id) == ["2"])
        #expect(stats.ticketSpending == 9900)
        #expect(stats.tickets.first?.shows == [])
    }
}
