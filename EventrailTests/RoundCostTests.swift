import Foundation
import Testing
@testable import Eventrail

/// What a round cost beside its ticket's price — applying in it, or a
/// second-hand ticket's markup (``LotteryEntry/extraCost``) — shared among
/// its shows, and what each ticket came to with it (``TicketSpending``).
@MainActor
struct RoundCostTests {
    private func yen(_ amount: Decimal) -> Money { Money(amount: amount, currency: "JPY") }

    private var lost: LotteryEntry { LotteryEntry(round: "最速先行抽選", result: .lost) }
    private var won: LotteryEntry { LotteryEntry(round: "プレイガイド先行", result: .won(nil)) }
    private var resale: LotteryEntry {
        var entry = LotteryEntry()
        entry.choose(SaleRound(.resale))
        return entry
    }

    private let events = [Fixtures.event(id: "1", date: Fixtures.date(2025, 4, 29)),
                          Fixtures.event(id: "2", date: Fixtures.date(2025, 4, 30))]

    /// What each ticket of `records`' events came to, by the event it is on.
    private func paid(_ records: [String: Tracking]) -> [String: Decimal] {
        let held = events.filter { records[$0.id] != nil }
        let tickets = TicketSpending.all(in: held) { records[$0.id] ?? Tracking() }
        return Dictionary(uniqueKeysWithValues: tickets.map {
            ($0.event.id + ($0.pass == nil ? "" : " pass"), $0.paid(orIn: "JPY", at: nil)?.amount ?? -1)
        })
    }

    /// A round for both shows, as the store reads it on `show`.
    private func read(_ round: LotteryEntry, on show: String) -> LotteryEntry {
        var round = round
        round.readOn = show
        return round
    }

    /// A round for both shows, with a group for each and the groups named in
    /// `winning` won.
    private func round(_ round: LotteryEntry, withPass: Bool = false, winning: Set<String>) -> LotteryEntry {
        var round = round
        round.result = .pending
        round.setShows(["1", "2"])
        if withPass { round.addPass() }
        for index in round.groups.indices {
            round.groups[index].result = winning.contains(round.groups[index].show) ? .won(nil) : .lost
        }
        return round
    }

    // MARK: What a round cost

    /// Only a lottery has the cost of one, and only a ticket bought
    /// second-hand a markup (Shawn). What was written while the round was
    /// another kind is kept, and counts for nothing.
    @Test func eachKindOfRoundHasItsOwnCost() {
        var entry = won
        entry.lotteryCost = yen(5000)
        entry.markup = yen(3000)
        #expect(entry.extraCost == yen(5000))
        entry.choose(SaleRound(.resale))
        #expect(entry.extraCost == yen(3000))
        entry.choose(SaleRound(.generalSale))
        #expect(entry.extraCost == nil)
        entry.choose(SaleRound(.earliest))
        #expect(entry.extraCost == yen(5000))
    }

    @Test func aRoundsCostIsSharedEvenlyAmongItsShows() {
        var entry = lost
        entry.lotteryCost = yen(5000)
        #expect(entry.extraCostPerShow == yen(5000))
        entry.setShows(["1", "2"])
        #expect(entry.extraCostPerShow == yen(2500))
        // A third group for one of them changes nothing.
        entry.addGroup(for: "1", on: "1")
        #expect(entry.extraCostPerShow == yen(2500))
        entry.setShows(["1", "2", "3", "4"])
        #expect(entry.extraCostPerShow == yen(1250))
    }

    @Test func readsBackFromItsRow() throws {
        var entry = lost
        entry.lotteryCost = Money(amount: try #require(Decimal(string: "12.5")), currency: "USD")
        entry.markup = yen(-600)
        let text = LotteryEntry.rowText(of: entry)
        #expect(text.contains(#""lotteryCost":{"amount":"12.5","currency":"USD"}"#))
        #expect(LotteryEntry.entry(inRow: text) == entry)
        // A round from before them is the same text.
        #expect(!LotteryEntry.rowText(of: lost).contains("Cost"))
        // One this build can't read costs the amount, not the round.
        let odd = try JSONDecoder().decode(LotteryEntry.self, from: Data(#"{"round":"FC先行","lotteryCost":5000}"#.utf8))
        #expect(odd.round == "FC先行")
        #expect(odd.lotteryCost == nil)
    }

    /// The cost is the whole round's: no group says it again, and one
    /// changed leaves it.
    @Test func aGroupChangedLeavesTheRoundsCost() throws {
        var entry = lost
        entry.lotteryCost = yen(5000)
        entry.setShows(["1", "2"])
        entry.addPass()
        #expect(entry.everyDraw.allSatisfy { $0.extraCost == nil })
        for draw in entry.everyDraw {
            let record = Tracking(lotteries: [entry]).updatingLottery(draw.id) { $0.applications = 3 }
            #expect(record.lotteries[0].lotteryCost == yen(5000))
        }
    }

    // MARK: What a ticket came to

    @Test func aTicketCountsEveryLotteryTriedForIt() {
        var first = lost, second = won
        first.lotteryCost = yen(5000)
        second.lotteryCost = yen(1000)
        var record = Tracking(lotteries: [first, second])
        record.price = yen(9900)
        #expect(paid(["1": record]) == ["1": 15900])
        // The ticket prints its price alone.
        #expect(record.ticketPrice == yen(9900))
        // With no price written, the lotteries were still paid for.
        record.price = nil
        #expect(paid(["1": record]) == ["1": 6000])
        #expect(paid(["1": Tracking(lotteries: [won])]).isEmpty)
    }

    @Test func aSecondHandTicketCountsItsMarkup() {
        var first = lost, bought = resale
        first.lotteryCost = yen(5000)
        bought.markup = yen(3000)
        var record = Tracking(lotteries: [first, bought])
        record.price = yen(9900)
        #expect(paid(["1": record]) == ["1": 17900])
        // Sold under its price, and never for less than nothing.
        record.lotteries[1].markup = yen(-1900)
        #expect(paid(["1": record]) == ["1": 13000])
        record.lotteries[1].markup = yen(-20000)
        #expect(paid(["1": record]) == ["1": 5000])
        // A markup over a price nobody wrote says nothing.
        record.price = nil
        record.lotteries = [bought]
        #expect(paid(["1": record]).isEmpty)
        // One still to be paid for is no ticket yet.
        bought.payment = TicketMoment(day: CalendarDay(year: 2026, month: 12, day: 1))
        record.price = yen(9900)
        record.lotteries = [won, bought]
        #expect(paid(["1": record]) == ["1": 9900])
    }

    /// Each show's ticket has its own share, and a show with no ticket keeps
    /// its share from the other's.
    @Test func eachShowTakesItsShare() {
        var both = round(lost, winning: ["1", "2"])
        both.lotteryCost = yen(6000)
        var first = Tracking(lotteries: [read(both, on: "1")]), second = Tracking(lotteries: [read(both, on: "2")])
        first.price = yen(9900)
        second.price = yen(8800)
        #expect(paid(["1": first, "2": second]) == ["1": 12900, "2": 11800])
        #expect(paid(["1": first]) == ["1": 12900])
    }

    /// A pass is counted once, with its whole price and all of its round's
    /// cost no other ticket took — whether or not its other show is here.
    @Test func aPassHasWhatIsLeftOfItsRound() {
        var entry = round(lost, withPass: true, winning: [LotteryGroup.pass])
        entry.lotteryCost = yen(6000)
        entry.price = yen(17600)
        let first = Tracking(lotteries: [read(entry, on: "1")])
        var second = Tracking(lotteries: [read(entry, on: "2")])
        #expect(paid(["1": first, "2": second]) == ["1 pass": 23600])
        #expect(paid(["1": first]) == ["1 pass": 23600])
        // What another round cost one of its shows went to the pass too.
        var other = lost
        other.lotteryCost = yen(500)
        second.lotteries.append(other)
        #expect(paid(["1": first, "2": second]) == ["1 pass": 24100])
        // A show with a ticket of its own takes its share with it.
        second.lotteries[1].result = .won(nil)
        second.price = yen(8800)
        #expect(paid(["1": first, "2": second]) == ["1 pass": 20600, "2": 12300])
    }

    @Test func aPassBoughtSecondHandHasTheWholeMarkup() {
        var entry = resale
        entry.setShows(["1", "2"])
        entry.addPass()
        for show in ["1", "2"] { entry.removeGroups(for: show) }
        entry.markup = yen(2400)
        entry.price = yen(17600)
        #expect(paid(["1": Tracking(lotteries: [read(entry, on: "1")]),
                      "2": Tracking(lotteries: [read(entry, on: "2")])]) == ["1 pass": 20000])
    }

    // MARK: The Passport

    @Test func thePassportCountsAllOfIt() {
        var both = round(lost, winning: ["1", "2"])
        both.lotteryCost = yen(5000)
        let stats = PassportStats(events: events) { event in
            var record = Tracking(lotteries: [self.read(both, on: event.id)])
            record.price = self.yen(event.id == "1" ? 9900 : 8000)
            return record
        }
        #expect(stats.ticketSpending == 22900)
        #expect(stats.tickets.map(\.paid.amount) == [12400, 10500])
        #expect(stats.paidSpending == yen(22900))
        #expect(!stats.isConverted)
    }

    /// What applying cost is counted with the tickets or left out, as the
    /// reader has it (Shawn); a markup is what the ticket cost, and stays.
    /// Left out, an event with nothing else written has no ticket to count,
    /// and there is still a cost to offer.
    @Test func applyingIsCountedOnlyWhereTheReaderHasIt() {
        var both = round(lost, winning: ["1"]), bought = resale
        both.lotteryCost = yen(5000)
        bought.markup = yen(700)
        func stats(counting: Bool) -> PassportStats {
            PassportStats(events: events, countsLotteryCost: counting) { event in
                var record = Tracking(lotteries: [self.read(both, on: event.id), bought])
                record.price = event.id == "1" ? self.yen(9900) : nil
                if event.id == "2" { record.lotteries.removeLast() }
                return record
            }
        }
        #expect(stats(counting: true).ticketSpending == 15600)
        #expect(stats(counting: true).tickets.count == 2)
        #expect(stats(counting: false).ticketSpending == 10600)
        #expect(stats(counting: false).tickets.map(\.event.id) == ["1"])
        #expect(stats(counting: false).hasLotteryCost)
        #expect(!PassportStats(events: events) { _ in Tracking() }.hasLotteryCost)
    }

    /// What the event's own card adds to its price: its even share, the whole
    /// of it for a pass, and amounts in several currencies side by side.
    @Test func theTicketHeldHasItsShareOfApplying() {
        var both = round(lost, winning: ["1", "2"])
        both.lotteryCost = yen(5000)
        var own = lost
        own.lotteryCost = yen(300)
        let record = Tracking(lotteries: [read(both, on: "1"), own])
        #expect(TicketSpending.held(for: events[0], among: [events[0]]) { _ in record }?.lotteries == [yen(2500), yen(300)])

        var pass = round(lost, withPass: true, winning: [LotteryGroup.pass])
        pass.lotteryCost = yen(6000)
        pass.price = yen(17600)
        for event in events {
            let spent = TicketSpending.held(for: event, among: events) { Tracking(lotteries: [read(pass, on: $0.id)]) }
            #expect(spent?.price == yen(17600))
            #expect(spent?.lotteries == [yen(6000)])
        }

        let abroad = Money(amount: 10, currency: "USD")
        #expect(Money.totals(of: [yen(9900), abroad, yen(100)]) == [yen(10000), abroad])
    }

    /// A lottery paid for in another currency than the ticket is put into the
    /// Passport's, and left out with no rate to do it by.
    @Test func costsInSeveralCurrenciesAreConverted() {
        var entry = won
        entry.lotteryCost = Money(amount: 10, currency: "USD")
        var record = Tracking(lotteries: [entry])
        record.price = yen(9900)
        let rates = CurrencyRates(base: "USD", rates: ["JPY": 150, "TWD": 30], published: .now, readAt: .now)
        let stats = PassportStats(events: [events[0]], rates: rates) { _ in record }
        #expect(stats.ticketSpending == 11400)
        #expect(stats.tickets.first?.isMixed == true)
        #expect(stats.paidSpending == nil)
        #expect(!stats.showsPaid)
        #expect(stats.isConverted)
        #expect(stats.ticketTypes.first?.paidSpent == nil)
        let abroad = PassportStats(events: [events[0]], currency: "TWD", rates: rates) { _ in record }
        #expect(abroad.ticketSpending == 2280)
        let unread = PassportStats(events: [events[0]]) { _ in record }
        #expect(unread.tickets.isEmpty)
        #expect(unread.unconvertedTickets == 1)
    }

    // MARK: The price

    /// A price moves with the ticket as a round is given a pass and as it
    /// loses it; what the round cost stays on the round.
    @Test func thePriceMovesWithThePassAndTheCostStays() {
        var entry = won
        entry.lotteryCost = yen(5000)
        var record = Tracking(lotteries: [entry])
        record.price = yen(9900)

        var withPass = entry
        withPass.setShows(["1", "2"])
        withPass.addPass()
        for show in ["1", "2"] { withPass.removeGroups(for: show) }
        record.put(withPass, on: "1")
        #expect(record.price == nil)
        #expect(record.lotteries[0].price == yen(9900))
        #expect(record.lotteries[0].lotteryCost == yen(5000))

        record.put(entry, on: "1")
        #expect(record.price == nil)
        #expect(record.lotteries[0].lotteryCost == yen(5000))
    }

    /// Clearing the seat and the price leaves the round's cost, which was
    /// paid, ticket or none.
    @Test func clearingTheCostLeavesTheRounds() {
        var entry = lost
        entry.lotteryCost = yen(5000)
        var after = Tracking(lotteries: [entry])
        #expect(!after.leavesSeatOrCostBehind(since: Tracking(lotteries: [won])))
        after.price = yen(9900)
        #expect(after.leavesSeatOrCostBehind(since: Tracking(lotteries: [won])))
        #expect(after.clearingSeatAndCost.price == nil)
        #expect(after.clearingSeatAndCost.lotteries[0].lotteryCost == yen(5000))
    }
}
