import Foundation
import SwiftData
import Testing
@testable import Eventrail

/// An event's own rounds and their order (``Tracking/saleOrder``; Shawn):
/// the rounds its sale runs, set for it alone, which its chips offer and
/// its rounds are listed in.
@MainActor
struct EventRoundsTests {
    let fc = SaleRound(name: "FC先行", isFirstCome: false)
    var catalog: [SaleRound] { SaleRounds.builtIn + [fc] }

    /// The event's order lists its rounds, and a round it doesn't name comes
    /// after every one it does, in the order it was written.
    @Test func anEventsRoundsAreListedInItsOrder() {
        var record = Tracking(lotteries: [LotteryEntry(round: "見切れ席"), LotteryEntry(round: "一般発売"),
                                          LotteryEntry(round: "FC先行"), LotteryEntry(round: "最速先行抽選")])
        record.saleOrder = ["FC先行", "最速先行抽選", "一般発売"]
        #expect(record.lotteriesInOrder.map(\.round) == ["FC先行", "最速先行抽選", "一般発売", "見切れ席"])
        #expect(record.roundOrder == ["FC先行", "最速先行抽選", "一般発売"])
    }

    /// Its chips are the rounds of the library's list it names, in its order
    /// — one the list no longer holds left out — or the whole list where it
    /// names none.
    @Test func anEventsChipsAreTheRoundsItNames() {
        let own = Tracking(saleOrder: ["FC先行", "最速先行抽選", "リセール"])
        #expect(own.saleRounds(from: catalog).map(\.name) == ["FC先行", "最速先行抽選"])
        #expect(Tracking().saleRounds(from: catalog) == catalog)
    }

    /// On Tickets, one event's rounds stand in its order.
    @Test func ticketsListsAnEventsRoundsInItsOrder() {
        let event = Fixtures.event(id: "1", date: Fixtures.day(fromToday: 30))
        var record = Tracking(lotteries: [LotteryEntry(round: "最速先行抽選", applications: 1),
                                          LotteryEntry(round: "FC先行", applications: 1)])
        record.saleOrder = ["FC先行", "最速先行抽選"]
        let rounds = TicketRoundList(events: [event]) { _ in record }.rounds
        #expect(rounds.sortedIndirectly(by: TicketRoundList.byEvent).map(\.entry.round) == ["FC先行", "最速先行抽選"])
        let rows = LotteryList(events: [event]) { _ in record }.rows
        #expect(rows.map(\.entry.round) == ["FC先行", "最速先行抽選"])
    }

    /// Kept on the event's entry, through the store, and read back.
    @Test func anEventsOrderIsKept() {
        let store = EventStore(database: LibraryDatabase(at: .memory, syncing: false), libraryFile: nil,
                               calendar: nil, venues: nil, pageReads: nil, editHistories: nil, readCopies: nil)
        let event = Fixtures.event(id: "1", date: Fixtures.day(fromToday: 30))
        store.toggleLibraryMembership(event)
        store.setTracking(Tracking(saleOrder: ["FC先行", "一般発売"]), for: event)
        #expect(store.tracking(for: event).saleOrder == ["FC先行", "一般発売"])
        // Not a ticket written down: the past event still asks about one.
        #expect(store.tracking(for: event).isTicketBlank)
        // Something written down all the same: a record of it alone is kept.
        #expect(!store.tracking(for: event).isEmpty)
        store.setTracking(Tracking(), for: event)
        #expect(store.tracking(for: event).saleOrder.isEmpty)
    }

    /// A record an older build wrote says nothing of the order, so a backup
    /// of it leaves the order this device holds; one that says it is taken.
    @Test func aRecordWithoutAnOrderLeavesTheOneHeld() throws {
        let database = LibraryDatabase(at: .memory, syncing: false)
        let context = database.context
        let entry = LibraryEntry(eventID: "1")
        context.insert(entry)
        entry.inLibrary = true
        entry.tracking = Tracking(saleOrder: ["FC先行"])
        try context.save()

        let older = try JSONDecoder().decode(Tracking.self, from: Data(#"{"note":"front row"}"#.utf8))
        #expect(!older.says(.saleOrder))
        var archive = LibraryArchive()
        archive.tracking["1"] = Stamped(older, at: .now)
        try LibraryDatabase.apply(archive, to: context)
        #expect(entry.tracking.note == "front row")
        #expect(entry.tracking.saleOrder == ["FC先行"])

        let newer = try JSONDecoder().decode(Tracking.self, from: Data(#"{"saleOrder":["一般発売"]}"#.utf8))
        archive.tracking["1"] = Stamped(newer, at: .now.addingTimeInterval(1))
        try LibraryDatabase.apply(archive, to: context)
        #expect(entry.tracking.saleOrder == ["一般発売"])
        withExtendedLifetime(database) {}
    }
}
