import Foundation
import Testing
@testable import Eventrail

struct LotteryListTests {
    /// A results day `offset` days from the reader's today.
    static func day(_ offset: Int) -> CalendarDay {
        CalendarDay(Calendar.current.date(byAdding: .day, value: offset, to: .now)!)
    }

    static let soon = Fixtures.event(id: "soon", date: Fixtures.day(fromToday: 20))
    static let later = Fixtures.event(id: "later", date: Fixtures.day(fromToday: 90))
    static let gone = Fixtures.event(id: "gone", date: Fixtures.day(fromToday: -3))

    static let sChoice = LotteryChoice(seatClass: "S席", quantity: 2)

    static let records: [Event.ID: Tracking] = [
        "soon": Tracking(lotteries: [
            LotteryEntry(round: "最速先行抽選", applications: 3, day: day(-2), choices: [sChoice]),
            LotteryEntry(round: "プレイガイド先行", day: day(5)),
            // First come, first served: a seat got, not a draw.
            LotteryEntry(round: "一般発売", choices: [LotteryChoice()]),
        ]),
        "later": Tracking(lotteries: [
            LotteryEntry(round: "最速先行抽選", day: day(-10), result: .lost),
            LotteryEntry(round: "プレイガイド先行", day: day(-1), result: .won(nil)),
            LotteryEntry(round: "プレイガイド二次先行"),
            LotteryEntry(round: "最速先行抽選", day: day(0)),
            // A ticket carried over from before entries: no round to wait on.
            .ticketHeld,
        ]),
        "gone": Tracking(lotteries: [LotteryEntry(round: "最速先行抽選", day: day(-20))]),
    ]

    let list = LotteryList(events: [Self.soon, Self.later, Self.gone]) {
        Self.records[$0.id] ?? Tracking()
    }

    @Test func listsTheLotteryRoundsOfEventsStillAhead() {
        #expect(list.rows.count == 6)
        #expect(!list.rows.contains { $0.event.id == "gone" })
        #expect(!list.rows.contains { $0.entry.isFirstCome })
        #expect(!list.rows.contains { $0.entry.id == LotteryEntry.carriedOverTicketID })
    }

    @Test func aCountCarriedOverIsAWaitingLottery() {
        let carried = LotteryList(events: [Self.soon]) { _ in
            Tracking(lotteries: LotteryEntry.carriedOver(count: 4))
        }
        #expect(carried.rows.map(\.entry.applications) == [4])
        #expect(carried.next.count == 1)
    }

    @Test func theWidgetListsTheWaitingSoonestFirst() {
        let next = list.next
        #expect(next.map(\.entry.day) == [Self.day(-2), Self.day(0), Self.day(5), nil])
        #expect(next.first?.isResultsOut() == true)
        #expect(next[2].isResultsOut() == false)
    }

    @Test func aResultCanBeGivenOnlyOnceItsDayHasCome() {
        #expect(LotteryEntry(day: Self.day(1)).canBeDrawn() == false)
        #expect(LotteryEntry(day: Self.day(0)).canBeDrawn())
        #expect(LotteryEntry(day: Self.day(-4)).canBeDrawn())
        #expect(LotteryEntry().canBeDrawn())
    }

    @Test func aWinGivenFromTheListSettlesTheTicketsClass() {
        let entry = LotteryEntry(round: "最速先行抽選", day: Self.day(-1), choices: [Self.sChoice])
        let record = Tracking(lotteries: [entry])
        let won = record.givingResult(.won(Self.sChoice.id), toLottery: entry.id)
        #expect(won.hasTicket)
        #expect(won.seatClass == "S席")
        #expect(record.givingResult(.lost, toLottery: UUID()) == record)
    }

    /// The event's sheet has a card for each: what was drawn on one, what the
    /// ticket came from on the other, and a win on both.
    @Test func theLotteriesAndTheTicketsSourcesAreListedApart() {
        let lost = LotteryEntry(round: LotteryRound.allCases[0].rawValue, applications: 2, result: .lost)
        let won = LotteryEntry(round: LotteryRound.allCases[1].rawValue, applications: 1, result: .won(nil))
        let waiting = LotteryEntry(applications: 1)
        var bought = LotteryEntry(applications: 0)
        bought.choose(SaleRound(.generalSale))
        let record = Tracking(lotteries: [lost, won, waiting, bought, .ticketHeld])
        #expect(Set(record.lotteriesDrawn.map(\.id)) == [lost.id, won.id, waiting.id])
        #expect(Set(record.ticketSources.map(\.id)) == [won.id, bought.id, LotteryEntry.carriedOverTicketID])
    }

    /// Only a ticket held with nothing said of how: not a lottery with no
    /// round named, nor a sale.
    @Test func aBareTicketIsOneWithNoRoundNamed() {
        #expect(LotteryEntry.ticketHeld.isBareTicket)
        #expect(!LotteryEntry(applications: 1).isBareTicket)
        var named = LotteryEntry.ticketHeld
        named.choose(SaleRound(.generalSale))
        #expect(!named.isBareTicket)
    }

    @Test func takingTheTicketAwayWithASeatWrittenIsAskedAbout() {
        let entry = LotteryEntry(round: "最速先行抽選", day: Self.day(-1), choices: [Self.sChoice],
                                 result: .won(Self.sChoice.id))
        var record = Tracking(lotteries: [entry])
        record.settleSeatClass(since: Tracking())
        let lost = record.givingResult(.lost, toLottery: entry.id)
        #expect(!lost.leavesSeatOrCostBehind(since: record))
        #expect(lost.seatClass.isEmpty)

        record.seat = "1階 L列 23番"
        let lostWithSeat = record.givingResult(.lost, toLottery: entry.id)
        #expect(lostWithSeat.leavesSeatOrCostBehind(since: record))
        #expect(lostWithSeat.clearingSeatAndCost.seat.isEmpty)
    }
}
