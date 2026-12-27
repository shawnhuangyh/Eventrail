import Foundation
import SwiftData
import Testing
@testable import Eventrail

/// A round for several events is one row whichever of them it is written
/// from, in the record of each, and is applied for in groups
/// (``LotteryGroup``): DAY1 and DAY2 each their own lottery, and a pass —
/// 2DAYS通しチケット — one more, counted once wherever things are added up
/// across events, with one price.
@MainActor
struct PassTests {
    let won = LotteryChoice(seatClass: "一般席", quantity: 1)

    /// A round applied for with a pass alone.
    func pass(for shows: [String], won: Bool = false, price: Money? = nil,
              payment: TicketMoment? = nil) -> LotteryEntry {
        var entry = LotteryEntry(round: "最速先行抽選")
        entry.setShows(shows)
        entry.addPass()
        for show in shows { entry.removeGroups(for: show) }
        entry.price = price
        return answering(entry, for: LotteryGroup.pass) {
            $0.applications = 2
            $0.choices = [self.won]
            $0.payment = payment
            if won { $0.result = .won(self.won.id) }
        }
    }

    /// `entry` with its draw for `show` changed.
    func answering(_ entry: LotteryEntry, for show: String, _ change: (inout LotteryEntry) -> Void) -> LotteryEntry {
        var entry = entry
        entry.change(entry.draw(for: show)?.part, change)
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

        written = answering(written, for: LotteryGroup.pass) { $0.result = .won(won.id) }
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

    /// A round cut down to one show since the backup stays that show's alone
    /// once the backup is restored: put back on the other as well, the two
    /// shared an id, and which was kept went by the order a set ran in — so
    /// this is asked of several pairs.
    @Test func aRoundCutDownSinceABackupStaysCutDown() async throws {
        for pair in 0..<12 {
            let ids = ["\(pair)1", "\(pair)2"]
            let shows = ids.enumerated().map { Fixtures.event(id: $1, date: Fixtures.day(fromToday: 30 + $0)) }
            let store = store()
            for show in shows { store.toggleLibraryMembership(show) }
            var round = LotteryEntry(round: "最速先行抽選", choices: [won])
            round.setShows(ids)
            store.setTracking(Tracking(lotteries: [round]), for: shows[0])
            #expect(store.tracking(for: shows[1]).lotteries.count == 1)
            let file = try await store.backup().write()
            defer { try? FileManager.default.removeItem(at: file) }

            var record = store.tracking(for: shows[0])
            record.lotteries[0].setShows([ids[0]])
            store.setTracking(record, for: shows[0])
            let cut = store.tracking(for: shows[0]).lotteries
            _ = try store.restore(from: file)

            #expect(store.tracking(for: shows[0]).lotteries == cut)
            #expect(store.tracking(for: shows[1]).lotteries.isEmpty)
        }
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

        written = answering(written, for: LotteryGroup.pass) { $0.result = .won(won.id) }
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
        let id = record.draws[0].id
        let owners = SharedRounds.owners(in: [later, past, ahead]) { _ in record }
        #expect(owners[id] == "2")
        let over = SharedRounds.owners(in: [past]) { _ in record }
        #expect(over[id] == "1")
        #expect(record.counted(on: "3", owners: owners).draws.isEmpty)
        #expect(record.counted(on: "2", owners: owners).draws.map(\.id) == [id])
    }

    /// The Tickets list and the to-dos have the pass once.
    @Test func theTicketsListHasAPassOnce() {
        let written = pass(for: ["1", "2"], won: true, price: Money(amount: 17600, currency: "JPY"),
                           payment: TicketMoment(day: CalendarDay(Fixtures.day(fromToday: 10))))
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

    // MARK: Drawn apart

    /// The round of a 抽選券 good for both days: DAY1 S席 then 一般席, DAY2 the
    /// same, and a pass where `withPass`.
    func bothDays(withPass: Bool = false) -> LotteryEntry {
        var entry = LotteryEntry(round: "最速先行抽選", applications: 3, day: CalendarDay(Fixtures.day(fromToday: -1)),
                                 choices: [LotteryChoice(seatClass: "S席", quantity: 2),
                                           LotteryChoice(seatClass: "一般席", quantity: 2)])
        entry.addShow("2", besides: "1")
        if withPass { entry.addPass() }
        return entry
    }

    /// `entry` with the draw for `show` won with its choice at `index`.
    func winning(_ entry: LotteryEntry, for show: String, with index: Int = 0) -> LotteryEntry {
        answering(entry, for: show) { $0.result = .won($0.choices[index].id) }
    }

    func read(_ entry: LotteryEntry, on show: String) -> Tracking {
        var copy = entry
        copy.readOn = show
        return Tracking(lotteries: [copy])
    }

    /// DAY1 and DAY2 each have their own first and second choice; the second
    /// day starts with the classes the first was applied for.
    @Test func eachShowHasItsOwnRankedChoices() throws {
        let entry = bothDays()
        #expect(entry.groups.map(\.show) == ["1", "2"])
        let one = try #require(entry.draw(for: "1")), two = try #require(entry.draw(for: "2"))
        #expect(one.choices.map(\.seatClass) == ["S席", "一般席"])
        #expect(two.choices.map(\.seatClass) == ["S席", "一般席"])
        #expect(Set(entry.groups.flatMap(\.choices).map(\.id)).count == 4)
        #expect(entry.choices.isEmpty)
        #expect(one.applications == 3 && two.applications == 3)
        #expect(!one.spansShows && !one.isPass)
        #expect(one.id != two.id && one.roundID == entry.id && two.roundID == entry.id)
        // The same each time it is read.
        #expect(entry.draw(for: "2")?.id == two.id)
    }

    /// Won for DAY1 S席, DAY2 is still waiting; won for DAY2 S席 too, both are
    /// — each event its own ticket, and neither a pass.
    @Test func oneDaysResultSaysNothingOfTheOthers() throws {
        var entry = winning(bothDays(), for: "1")
        #expect(read(entry, on: "1").hasTicket)
        #expect(!read(entry, on: "2").hasTicket)
        #expect(entry.draw(for: "2")?.isPending == true)
        #expect(entry.isPending)

        entry = winning(entry, for: "2")
        let one = try #require(entry.draw(for: "1")), two = try #require(entry.draw(for: "2"))
        #expect(one.outcome == .won(one.choices[0].id))
        #expect(two.outcome == .won(two.choices[0].id))
        #expect(read(entry, on: "1").hasTicket && read(entry, on: "2").hasTicket)
        #expect(read(entry, on: "1").passHeld == nil)

        entry = answering(entry, for: "1") { $0.result = .lost }
        #expect(read(entry, on: "1").lotteryStanding == .lost)
        #expect(read(entry, on: "2").lotteryStanding == .won)
        #expect(entry.isWon)
    }

    /// Within a day, one choice is won: the other takes its place.
    @Test func aDaysOwnChoicesShutEachOtherOut() throws {
        let entry = winning(winning(winning(bothDays(), for: "2"), for: "1"), for: "1", with: 1)
        #expect(entry.draw(for: "1")?.wonChoice?.seatClass == "一般席")
        #expect(entry.draw(for: "2")?.wonChoice?.seatClass == "S席")
        // And one taken out takes only its own day's win with it.
        let first = try #require(entry.draw(for: "1")).choices[1].id
        let less = answering(entry, for: "1") { $0.removeChoice(first) }
        #expect(less.draw(for: "1")?.isPending == true)
        #expect(less.draw(for: "2")?.isWon == true)
        #expect(less.groups.map(\.choices.count) == [1, 2])
    }

    /// A win's payment is its own order: DAY1 paid, DAY2 still owes.
    @Test func eachWinIsPaidForOnItsOwn() {
        let due = TicketMoment(day: CalendarDay(Fixtures.day(fromToday: 5)))
        var entry = winning(winning(bothDays(), for: "1"), for: "2")
        for show in ["1", "2"] { entry = answering(entry, for: show) { $0.payment = due } }
        entry = answering(entry, for: "1") { $0.payment?.done = .now }
        #expect(read(entry, on: "1").hasTicket)
        #expect(!read(entry, on: "2").hasTicket)
        #expect(read(entry, on: "2").winAwaitsPayment)
        let list = TicketTodoList(events: [day1, day2]) { self.read(entry, on: $0.id) }
        #expect(list.open.map(\.event.id) == ["2"])
        #expect(list.done.isEmpty == false)
    }

    /// What the draws share is the round's: changed on one, it is every one's;
    /// its own answers stay its own.
    @Test func whatTheDrawsShareIsOneAnswer() {
        let closes = LotteryDeadline(day: CalendarDay(Fixtures.day(fromToday: 3)))
        let entry = answering(bothDays(withPass: true), for: "2") {
            $0.deadline = closes
            $0.applications = 7
        }
        #expect(entry.everyDraw.map(\.deadline) == [closes, closes, closes])
        #expect(entry.everyDraw.map(\.applications) == [3, 7, 1])
        #expect(entry.everyDraw.map(\.isPass) == [false, false, true])
    }

    // MARK: The pass

    /// A second show makes no pass (Shawn): one is a group of its own, which
    /// can be won beside a day's, or be all that was applied for.
    @Test func aPassIsAGroupTheReaderAdds() {
        var entry = bothDays()
        #expect(!entry.hasPass && !entry.isPass)
        entry.addPass()
        #expect(entry.groups.map(\.show) == ["1", "2", LotteryGroup.pass])
        #expect(entry.hasPass && !entry.isPass)
        #expect(entry.draw(for: LotteryGroup.pass)?.isPass == true)
        #expect(entry.draw(for: LotteryGroup.pass)?.shows == ["1", "2"])

        let won = winning(entry, for: LotteryGroup.pass)
        #expect(read(won, on: "1").passHeld != nil && read(won, on: "2").passHeld != nil)
        #expect(!read(won, on: "1").holdsTicketOfItsOwn)
        #expect(read(winning(won, for: "1"), on: "1").passHeld == nil)

        entry.removeGroups(for: "1")
        entry.removeGroups(for: "2")
        #expect(entry.isPass)
        #expect(entry.groups.map(\.show) == [LotteryGroup.pass])
        // One more show is one more the pass covers.
        entry.addShow("3", besides: "1")
        #expect(entry.isPass && entry.shows == ["1", "2", "3"])
    }

    // MARK: Groups

    /// Any group can go but the last (Shawn), a day's with the other day
    /// still named: that day has nothing drawn for it.
    @Test func anyGroupCanGoButTheLast() {
        var entry = bothDays()
        entry.removeGroups(for: "2")
        #expect(entry.groups.map(\.show) == ["1"] && entry.shows == ["1", "2"])
        #expect(read(entry, on: "2").draws.isEmpty)
        #expect(read(entry, on: "2").lotteryStanding == nil)
        #expect(read(entry, on: "1").lotteryStanding == .pending)
        entry.removeGroups(for: "1")
        #expect(entry.groups.map(\.show) == ["1"])
        // Put back, and for the pass instead.
        let id = entry.addGroup(for: "2", on: "1")
        #expect(entry.groups.map(\.show) == ["1", "2"])
        entry.setShow(LotteryGroup.pass, of: id)
        #expect(entry.groups.map(\.show) == ["1", LotteryGroup.pass])
        // None is for a show the round is not.
        entry.setShow("9", of: id)
        entry.addGroup(for: "9", on: "1")
        #expect(entry.groups.map(\.show) == ["1", LotteryGroup.pass, LotteryGroup.pass])
    }

    /// DAY1 S席 and DAY1 一般席, applied for apart: one won is the other's
    /// loss, until it is taken back — and says nothing of DAY2.
    @Test func ofAShowsGroupsOneIsWon() throws {
        var entry = LotteryEntry(round: "最速先行抽選", choices: [LotteryChoice(seatClass: "S席", quantity: 2)])
        let general = entry.addGroup(on: "1")
        entry.addShow("2", besides: "1")
        #expect(entry.groups.map(\.show) == ["1", "1", "2", "2"])
        #expect(Set(entry.groups.map(\.id)).count == 4)
        #expect(entry.groups.map { $0.choices.map(\.seatClass) } == [["S席"], [""], ["S席"], [""]])

        entry = winning(entry, for: "1")
        #expect(entry.everyDraw.map(\.isWon) == [true, false, false, false])
        #expect(entry.everyDraw.map(\.isPending) == [false, false, true, true])
        let lost = try #require(entry.draw(of: general))
        #expect(lost.outcome == .lost && lost.part?.isShutOut == true)
        // Read, not written: writing the group for another reason keeps it so.
        entry.change(lost.part) { $0.applications = 5 }
        #expect(entry.groups[1].result == .pending && entry.groups[1].applications == 5)
        #expect(answering(entry, for: "1") { $0.result = .pending }.isPending)

        // Won with the other after all, the first is not.
        entry.change(lost.part) { $0.result = .won($0.choices[0].id) }
        #expect(entry.everyDraw.map(\.outcome).prefix(2) == [.lost, .won(entry.groups[1].choices[0].id)])
        #expect(read(entry, on: "1").draws.filter(\.isWon).count == 1)
        #expect(!read(entry, on: "2").hasTicket)
    }

    /// A group's payment falls by its own show, whichever show's sheet the
    /// round is opened from; what the groups share, and a pass's, by the last.
    @Test func aRoundsDaysGoUpToTheShowTheyAreFor() throws {
        let entry = bothDays(withPass: true)
        let held = [day1.id: day1, day2.id: day2]
        func last(_ draw: LotteryEntry, on event: Event) -> Date? { draw.lastDay(on: event) { held[$0] } }
        for event in [day1, day2] {
            #expect(last(entry, on: event) == day2.localDay)
            #expect(last(try #require(entry.draw(for: "1")), on: event) == day1.localDay)
            #expect(last(try #require(entry.draw(for: "2")), on: event) == day2.localDay)
            #expect(last(try #require(entry.draw(for: LotteryGroup.pass)), on: event) == day2.localDay)
        }
        #expect(last(LotteryEntry(), on: day1) == day1.localDay)
        // A show this device can't name has no day to stop at.
        #expect(entry.lastDay(on: day1) { _ in nil } == nil)
        #expect(entry.draw(for: "1")?.lastDay(on: day1) { _ in nil } == day1.localDay)
    }

    /// Two groups for one event's round, with no other show: written and read
    /// as they are, and one left is the round itself again.
    @Test func aRoundOfOneEventHasGroupsToo() throws {
        let seat = LotteryChoice(seatClass: "S席", quantity: 2)
        let round = LotteryEntry(round: "最速先行抽選", applications: 3, choices: [seat])
        var entry = round
        let id = entry.addGroup(on: "1")
        #expect(!entry.spansShows && entry.groups.map(\.show) == ["1", "1"])
        #expect(entry.groups[1].choices.map(\.quantity) == [2])
        entry.change(entry.draw(of: id)?.part) { $0.choices[0].seatClass = "一般席" }
        let read = try #require(LotteryEntry.entry(inRow: LotteryEntry.rowText(of: entry)))
        #expect(read == entry)
        #expect(self.read(entry, on: "1").draws.count == 2)
        entry.removeGroup(id)
        #expect(entry == round)
        #expect(LotteryEntry.rowText(of: entry) == LotteryEntry.rowText(of: round))
    }

    /// The event's own cost is the pass's once the pass is its only ticket,
    /// and its own again once the pass goes.
    @Test func theCostGoesWithThePass() {
        var record = Tracking(lotteries: [LotteryEntry(round: "最速先行抽選", choices: [won], result: .won(won.id))])
        record.cost = 17600
        record.currency = "JPY"
        var entry = record.lotteries[0]
        entry.addShow("2", besides: "1")
        entry = record.put(entry, on: "1")
        #expect(record.cost == 17600 && entry.price == nil)
        // Beside DAY1's own ticket, a pass says nothing of its cost.
        var both = record
        var withPass = entry
        withPass.addPass()
        #expect(both.put(withPass, on: "1").price == nil)
        #expect(both.cost == 17600)

        withPass.removeGroups(for: "1")
        withPass.removeGroups(for: "2")
        entry = record.put(withPass, on: "1")
        #expect(record.cost == nil && entry.price == Money(amount: 17600, currency: "JPY"))

        entry.addGroup(for: "1", on: "1")
        entry.removeGroups(for: LotteryGroup.pass)
        entry = record.put(entry, on: "1")
        #expect(record.cost == 17600 && entry.price == nil)
    }

    // MARK: The round's shows

    /// A round won before it was given a second show was won for the first,
    /// with a choice listed or none, and so a seat got first come; the show
    /// added is still to come.
    @Test func aWinIsStillItsEventsOnceThereIsASecondShow() {
        let seat = LotteryChoice(seatClass: "S席")
        let rounds = [LotteryEntry(round: "最速先行抽選", choices: [seat], result: .won(seat.id)),
                      LotteryEntry(round: "最速先行抽選", result: .won(nil))]
        for var entry in rounds {
            entry.addShow("2", besides: "1")
            #expect(entry.draw(for: "1")?.isWon == true)
            #expect(entry.draw(for: "2")?.isPending == true)
            #expect(read(entry, on: "1").hasTicket && !read(entry, on: "2").hasTicket)
        }
    }

    /// A show taken off the round takes its draw with it, and leaves the
    /// others as they were; one left is a round of that event as it stands.
    @Test func aShowTakenOffTakesItsDrawAlone() {
        var entry = winning(winning(bothDays(withPass: true), for: "1", with: 1), for: "2")
        entry.addShow("3", besides: "1")
        #expect(entry.groups.map(\.show) == ["1", "2", "3", LotteryGroup.pass])
        entry.setShows(["1", "3"])
        #expect(entry.groups.map(\.show) == ["1", "3", LotteryGroup.pass])
        #expect(entry.draw(for: "1")?.wonChoice?.seatClass == "一般席")

        entry.setShows(["1"])
        #expect(entry.groups.isEmpty && entry.shows.isEmpty)
        #expect(entry.choices.map(\.seatClass) == ["S席", "一般席"])
        #expect(entry.choices.map(\.show) == [nil, nil])
        #expect(entry.outcome == .won(entry.choices[1].id))
        #expect(entry.applications == 3)

        var pass = pass(for: ["1", "2"], won: true)
        pass.setShows(["1"])
        #expect(pass.isWon && !pass.isPass && pass.applications == 2)
    }

    // MARK: Written down

    /// The draws come back as written, whichever event they are read on; a
    /// choice on a round of one event is the text it was.
    @Test func theDrawsComeBackAsWritten() throws {
        #expect(!LotteryEntry.rowText(of: LotteryEntry(choices: [LotteryChoice(seatClass: "S席")])).contains("show\""))
        #expect(!LotteryEntry.rowText(of: LotteryEntry(choices: [LotteryChoice(seatClass: "S席")])).contains("draws"))
        var written = winning(answering(bothDays(withPass: true), for: "2") { $0.result = .lost }, for: "1", with: 1)
        written = answering(written, for: "1") { $0.payment = TicketMoment(day: CalendarDay(Fixtures.day(fromToday: 5))) }
        let read = try #require(LotteryEntry.entry(inRow: LotteryEntry.rowText(of: written)))
        #expect(read == written)
        #expect(read.everyDraw.map(\.id) == written.everyDraw.map(\.id))
        var elsewhere = written
        elsewhere.readOn = "2"
        #expect(elsewhere == written)
        #expect(LotteryEntry.rowText(of: elsewhere) == LotteryEntry.rowText(of: written))
    }

    /// The first builds with groups wrote one for each show, by its id, their
    /// choices beside them by show.
    @Test func groupsWrittenByShowKeepTheirChoices() throws {
        let written = winning(bothDays(withPass: true), for: "2", with: 1)
        var whole = try #require(try JSONSerialization.jsonObject(with: Data(LotteryEntry.rowText(of: written).utf8))
            as? [String: Any])
        whole["draws"] = try #require(whole["draws"] as? [[String: Any]]).map { group in
            group.filter { $0.key != "choices" && $0.key != "id" }
        }
        let text = String(decoding: try JSONSerialization.data(withJSONObject: whole), as: UTF8.self)
        #expect(LotteryEntry.entry(inRow: text) == written)
    }

    /// The row of an earlier build, whose round had one result for all its
    /// shows. JSON as it wrote it: the keys this build leaves out.
    func older(_ entry: LotteryEntry, result: String = "pending", won: UUID? = nil) throws -> LotteryEntry {
        var whole = try #require(try JSONSerialization.jsonObject(with: Data(LotteryEntry.rowText(of: entry).utf8))
            as? [String: Any])
        whole["draws"] = nil
        whole["shows"] = ["1", "2"]
        whole["result"] = result
        whole["wonChoice"] = won?.uuidString
        let text = String(decoding: try JSONSerialization.data(withJSONObject: whole), as: UTF8.self)
        let read = try #require(LotteryEntry.entry(inRow: text))
        // The same wherever and whenever it is read, and written as it reads.
        #expect(LotteryEntry.entry(inRow: text) == read)
        #expect(LotteryEntry.entry(inRow: LotteryEntry.rowText(of: read)) == read)
        return read
    }

    /// 第1希望 東京, 第2希望 大阪, ranked across the two: 大阪 won, and 東京
    /// lost. Still waiting, each is the first choice of its own draw.
    @Test func anEarlierRoundRankedAcrossShowsIsDrawnApart() throws {
        let choices = [LotteryChoice(seatClass: "S席", quantity: 2, show: "1"),
                       LotteryChoice(seatClass: "A席", quantity: 2, show: "2")]
        var entry = LotteryEntry(round: "最速先行抽選", applications: 2, choices: choices)
        entry.payment = TicketMoment(day: CalendarDay(Fixtures.day(fromToday: 5)))
        let won = try older(entry, result: "won", won: choices[1].id)
        #expect(won.groups.map(\.show) == ["1", "2"])
        #expect(won.draw(for: "1")?.outcome == .lost)
        #expect(won.draw(for: "2")?.outcome == .won(choices[1].id))
        #expect(won.draw(for: "1")?.payment == nil && won.draw(for: "2")?.payment != nil)

        entry.payment = nil
        let waiting = try older(entry)
        #expect(waiting.everyDraw.map { $0.choices.map(\.seatClass) } == [["S席"], ["A席"]])
        #expect(waiting.everyDraw.map(\.isPending) == [true, true])
        #expect(try older(entry, result: "lost").everyDraw.map(\.outcome) == [.lost, .lost])
    }

    /// A choice that named no show was a pass's where it won, or has a price;
    /// waiting, nobody said so, and it is each show's own.
    @Test func anEarlierChoiceNamingNoShowIsAPassOnlyWhereItWas() throws {
        let seat = LotteryChoice(seatClass: "S席")
        var entry = LotteryEntry(round: "最速先行抽選", choices: [seat])
        let waiting = try older(entry)
        #expect(waiting.groups.map(\.show) == ["1", "2"])
        #expect(waiting.everyDraw.map { $0.choices.map(\.seatClass) } == [["S席"], ["S席"]])

        entry.price = Money(amount: 17600, currency: "JPY")
        #expect(try older(entry).isPass)
        let won = try older(entry, result: "won", won: seat.id)
        #expect(won.isPass && won.isWon)
        #expect(won.draw(for: LotteryGroup.pass)?.price == entry.price)

        #expect(try older(LotteryEntry(round: "最速先行抽選"), result: "won").isPass)
        let sale = try older(LotteryEntry(round: "一般発売", choices: [seat]))
        #expect(sale.isPass && sale.isWon)
        let said = LotteryEntry(round: "最速先行抽選", choices: [LotteryChoice(seatClass: "S席", show: LotteryGroup.pass)])
        #expect(try older(said).isPass)
    }

    // MARK: Through the store

    /// Won from DAY2's card, it is DAY2's ticket alone and leaves DAY1 as it
    /// was; taken back, both wait.
    @Test func aWinGivenOnOneDaysCardIsThatDaysAndComesBackWithUndo() throws {
        let store = store()
        store.toggleLibraryMembership(day1)
        store.remember([day2])
        store.setTracking(Tracking(lotteries: [bothDays()]), for: day1)
        #expect(store.isInLibrary(day2))

        let list = TicketRoundList(events: [day1, day2]) { store.tracking(for: $0) }
        #expect(Set(list.rounds.map(\.event.id)) == ["1", "2"])
        let card = try #require(list.rounds.first { $0.event.id == "2" })
        let undo = try #require(store.give(.won(card.entry.choices[0].id), toRound: card.entry.id, of: day2))
        #expect(!store.tracking(for: day1).hasTicket)
        #expect(store.tracking(for: day1).draws.map(\.isPending) == [true])
        #expect(store.tracking(for: day2).hasTicket)
        #expect(store.tracking(for: day2).ticketClass == "S席")

        store.take(back: undo)
        #expect(store.tracking(for: day2).draws.map(\.isPending) == [true])
        #expect(store.tracking(for: day1).lotteries == store.tracking(for: day2).lotteries)
    }

    /// A notification, a widget or a card names a draw; its page is the
    /// whole round's.
    @Test func aDrawsIdFindsItsRound() throws {
        let entry = bothDays(withPass: true)
        let record = read(entry, on: "1")
        for draw in entry.everyDraw { #expect(record.round(holding: draw.id)?.id == entry.id) }
        #expect(record.round(holding: entry.id) == entry)
        #expect(record.round(holding: UUID()) == nil)
    }

    /// Two days' draws share their days, and what comes at one is told once
    /// (``LotteryRow/oncePerRound(_:_:)``).
    @Test func theirNotificationsComeOnce() {
        var entry = bothDays(withPass: true)
        entry.day = CalendarDay(Fixtures.day(fromToday: 9))
        entry.deadline = LotteryDeadline(day: CalendarDay(Fixtures.day(fromToday: 5)))
        let list = LotteryList(events: [day1, day2]) { self.read(entry, on: $0.id) }
        #expect(list.rows.count == 3)
        #expect(LotteryReminder.due(in: list).count == 1)
        #expect(LotteryDeadlineAlert.due(in: list, lead: 60).count == 1)
        // Until the last of them has its result.
        let half = winning(entry, for: "1")
        let left = LotteryList(events: [day1, day2]) { self.read(half, on: $0.id) }
        #expect(LotteryReminder.due(in: left).count == 1)
    }

    /// The Passport counts a win for each day, each at its event's own cost.
    @Test func thePassportCountsEachDaysDraw() {
        let first = Fixtures.event(id: "1", date: Fixtures.date(2025, 4, 29))
        let second = Fixtures.event(id: "2", date: Fixtures.date(2025, 4, 30))
        let entry = winning(winning(bothDays(), for: "1"), for: "2", with: 1)
        let stats = PassportStats(events: [first, second]) { event in
            var record = self.read(entry, on: event.id)
            record.cost = event.id == "1" ? 13200 : 9900
            return record
        }
        #expect(stats.lotteryTally.rounds == 2)
        #expect(stats.lotteryTally.won == 2)
        #expect(stats.lotteryEntries == 6)
        #expect(Set(stats.tickets.map(\.event.id)) == ["1", "2"])
        #expect(stats.ticketSpending == 23100)
    }

    /// S席, A席 and 一般席 of DAY1, drawn together with A席 won, are one round
    /// won (Shawn), all their applications spent on it, whichever is listed
    /// first — and DAY2's groups are a round of its own, lost.
    @Test(arguments: [["S席", "A席", "一般席"], ["A席", "一般席", "S席"]])
    func thePassportCountsAShowsGroupsAsOneRound(classes: [String]) {
        let first = Fixtures.event(id: "1", date: Fixtures.date(2025, 4, 29))
        let second = Fixtures.event(id: "2", date: Fixtures.date(2025, 4, 30))
        var entry = LotteryEntry(round: "最速先行抽選")
        entry.setShows(["1", "2"])
        entry.groups = ["1", "2"].flatMap { show in
            classes.map { seatClass in
                let choice = LotteryChoice(seatClass: seatClass)
                let isWon = show == "1" && seatClass == "A席"
                return LotteryGroup(id: "\(show)\(seatClass)", show: show, applications: seatClass == "A席" ? 5 : 2,
                                    choices: [choice], result: isWon ? .won(choice.id) : show == "1" ? .pending : .lost)
            }
        }
        let stats = PassportStats(events: [first, second]) { self.read(entry, on: $0.id) }

        #expect(stats.lotteryTally == PassportStats.LotteryTally(won: 1, lost: 1))
        #expect(stats.lotteryRounds.map(\.tally.rounds) == [2])
        #expect(stats.roundsToWin == 1)
        #expect(stats.lotteryEntries == 18)
        #expect(stats.entriesToWin == 9)
        #expect(stats.namedWins == 1 && stats.firstChoiceWins == 1 && !stats.hasRankedChoices)
        #expect(stats.topLotteries.first { $0.event.id == "1" }?.choices.map { $0.count { $0 == .won } } == [1])

        // By class as in any round won: A席 won, S席 won lower, and 一般席, won
        // higher, lost only on DAY2 — each with its own applications.
        func seat(_ name: String) -> PassportStats.SeatTally? { stats.lotterySeats.first { $0.seatClass == name } }
        #expect(seat("A席") == PassportStats.SeatTally(seatClass: "A席", won: 1, lost: 1))
        #expect(seat("S席") == PassportStats.SeatTally(seatClass: "S席", otherSeat: 1, lost: 1))
        #expect(seat("一般席") == PassportStats.SeatTally(seatClass: "一般席", lost: 1))
        let upper = stats.seatEvents["S席"]?.first { $0.event.id == "1" }
        #expect(upper?.entries == 2)
        #expect(upper?.choices.first?.contains(.otherSeat) == true && upper?.choices.first?.contains(.won) == false)
    }

    /// With none won, a group left without a result may have been: the round
    /// is not said to be lost.
    @Test func aRoundIsLostOnlyWhereEveryGroupWas() {
        let event = Fixtures.event(id: "1", date: Fixtures.date(2025, 4, 29))
        var entry = LotteryEntry(round: "最速先行抽選", choices: [LotteryChoice(seatClass: "S席")])
        entry.addGroup(on: "1")
        entry.groups[0].result = .lost
        func tally() -> PassportStats.LotteryTally {
            PassportStats(events: [event]) { self.read(entry, on: $0.id) }.lotteryTally
        }
        #expect(tally() == PassportStats.LotteryTally(unknown: 1))
        entry.groups[1].result = .lost
        #expect(tally() == PassportStats.LotteryTally(lost: 1))
    }
}
