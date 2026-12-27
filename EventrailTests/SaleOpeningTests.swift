import Foundation
import Testing
import UserNotifications
@testable import Eventrail

/// When a round opens — a lottery starting to take applications, a
/// first-come sale going on sale — how it is kept, what it makes of a
/// first-come round, and the notification ahead of it (``SaleOpening``,
/// ``LotteryOpeningAlert``).
struct SaleOpeningTests {
    static let event = LotteryReminderTests.event
    static let seat = LotteryChoice(seatClass: "S席", quantity: 2)

    /// `days` from today on Tokyo's calendar, the hall's, at `minute` on its
    /// clock — or the day alone.
    static func opening(inDays days: Int, at minute: Int? = nil) -> SaleOpening {
        SaleOpening(day: CalendarDay(Fixtures.day(fromToday: days), in: .gregorian(in: Fixtures.tokyo)), minute: minute)
    }

    static func sale(opening: SaleOpening?, result: LotteryResult = .pending) -> LotteryEntry {
        var entry = LotteryEntry(round: LotteryRound.generalSale.rawValue, applications: 0, choices: [seat],
                                 result: result)
        entry.opens = opening
        return entry
    }

    static func row(_ entry: LotteryEntry, for event: Event = event) -> LotteryRow {
        LotteryRow(event: event, entry: entry)
    }

    // MARK: - Kept

    /// Left out where nothing is written, so a round from before it is the
    /// same text; read back as it went in.
    @Test func itRidesInTheRoundsTextOnlyWhereWritten() throws {
        let plain = LotteryEntry(id: UUID(uuidString: "00000000-0000-0000-0000-000000000002")!, round: "最速先行抽選")
        #expect(!LotteryEntry.rowText(of: plain).contains("opens"))
        var opening = plain
        opening.opens = SaleOpening(day: CalendarDay(year: 2026, month: 12, day: 20), minute: 600)
        let text = LotteryEntry.rowText(of: opening)
        #expect(text.contains(#""opens":{"day":"2026-12-20","minute":600}"#))
        #expect(try #require(LotteryEntry.entry(inRow: text)) == opening)
    }

    /// A day alone opens at ten, when nearly every sale does.
    @Test func aDayAloneOpensAtTen() {
        let day = CalendarDay(year: 2026, month: 12, day: 20)
        #expect(SaleOpening(day: day).date(in: Fixtures.tokyo) == Fixtures.date(2026, 12, 20, 10))
        #expect(SaleOpening(day: day, minute: 12 * 60).date(in: Fixtures.tokyo) == Fixtures.date(2026, 12, 20, 12))
    }

    // MARK: - A first-come round planned

    /// Without an opening a first-come round is a seat got, as every one
    /// written before there was an opening to write was; with one, a plan,
    /// waiting until the reader says how it went.
    @Test func aFirstComeRoundWithAnOpeningIsAPlan() {
        let got = Self.sale(opening: nil)
        #expect(got.outcome == .won(Self.seat.id))
        #expect(!got.isPlannedSale)

        let planned = Self.sale(opening: Self.opening(inDays: 5))
        #expect(planned.outcome == .pending)
        #expect(planned.isPlannedSale)
        #expect(!planned.isWon)
        #expect(!planned.holdsTicket)
        #expect(Tracking(lotteries: [planned]).lotteryStanding == .pending)
        #expect(!Tracking(lotteries: [planned]).hasTicket)

        // Got: with the seat written, whatever the result named.
        #expect(Self.sale(opening: Self.opening(inDays: -1), result: .won(nil)).outcome == .won(Self.seat.id))
        #expect(Self.sale(opening: Self.opening(inDays: -1), result: .won(nil)).holdsTicket)
        #expect(Self.sale(opening: Self.opening(inDays: -1), result: .lost).outcome == .lost)
        // Never a lottery figure.
        #expect(!planned.isLottery)
    }

    /// With no day written it reads as got, but nobody has said so: its page
    /// offers the days ahead for it to go on sale on.
    @Test func aFirstComeRoundJustAddedIsUnanswered() {
        #expect(Self.sale(opening: nil).isUnanswered)
        #expect(Self.sale(opening: Self.opening(inDays: 5)).isUnanswered)
        #expect(!Self.sale(opening: Self.opening(inDays: -1), result: .won(nil)).isUnanswered)
        #expect(!Self.sale(opening: Self.opening(inDays: -1), result: .lost).isUnanswered)
    }

    /// A lottery's results day left on a round made a first-come one since
    /// is no results day.
    @Test func aRoundNoLongerALotteryHasNoResultsAhead() {
        var entry = Self.sale(opening: Self.opening(inDays: 2))
        entry.day = Self.opening(inDays: 5).day
        #expect(entry.isPlannedSale)
        #expect(Tracking(lotteries: [entry]).nextResults() == nil)
    }

    /// Its result can be given once it is on sale: from the start of the day
    /// with a day alone, from the moment written with a time.
    @Test func itCanBeAnsweredOnceItIsOnSale() {
        let zone = Fixtures.tokyo
        #expect(!Self.sale(opening: Self.opening(inDays: 2)).canBeDrawn(in: zone))
        #expect(Self.sale(opening: Self.opening(inDays: 0)).canBeDrawn(in: zone))
        #expect(Self.sale(opening: Self.opening(inDays: 0)).resultsAreOut(in: zone))
        let tenAM = Self.sale(opening: SaleOpening(day: CalendarDay(year: 2026, month: 12, day: 20), minute: 600))
        #expect(!tenAM.resultsAreOut(asOf: Fixtures.date(2026, 12, 20, 9, 59), in: zone))
        #expect(tenAM.resultsAreOut(asOf: Fixtures.date(2026, 12, 20, 10), in: zone))
    }

    // MARK: - On the Tickets screen

    /// Waiting on its sale, then on sale and needing the reader; its one date
    /// the opening, and Bought still to come.
    @MainActor
    @Test func aPlannedSaleWaitsOnItsOpeningThenNeedsTheReader() {
        let show = Fixtures.event(id: "show", date: Fixtures.date(2026, 12, 28))
        var entry = Self.sale(opening: SaleOpening(day: CalendarDay(year: 2026, month: 12, day: 20), minute: 600))
        let before = TicketRound(event: show, entry: entry, cost: nil, at: Fixtures.date(2026, 12, 19, 12))
        #expect(before.stage == .awaitingResults)
        #expect(before.plan.map(\.kind) == [.opens])
        #expect(before.plan.first?.date == Fixtures.date(2026, 12, 20, 10))
        #expect(before.steps.first == TicketRound.Step(name: .bought, status: .now))
        #expect(before.isInProgress)

        let open = TicketRound(event: show, entry: entry, cost: nil, at: Fixtures.date(2026, 12, 20, 10, 5))
        #expect(open.stage == .resultsOut)
        #expect(open.urgency == .needsYou)
        #expect(open.canBeDrawn(asOf: Fixtures.date(2026, 12, 20, 10, 5)))

        entry.result = .lost
        let missed = TicketRound(event: show, entry: entry, cost: nil, at: Fixtures.date(2026, 12, 20, 10, 5))
        #expect(missed.stage == .lost)
        #expect(!missed.isInProgress)

        // The list turns as it goes on sale.
        let turn = TicketRoundList.nextTurn(in: [show], after: Fixtures.date(2026, 12, 19, 12)) { _ in
            Tracking(lotteries: [Self.sale(opening: SaleOpening(day: CalendarDay(year: 2026, month: 12, day: 20),
                                                                minute: 600))])
        }
        #expect(turn == Fixtures.date(2026, 12, 20, 10))
    }

    /// A lottery whose applications open ahead lists the opening first.
    @MainActor
    @Test func aLotteryListsItsOpeningWhileItIsAhead() {
        let show = Fixtures.event(id: "show", date: Fixtures.date(2026, 12, 28))
        var entry = LotteryEntry(round: LotteryRound.first.rawValue, day: CalendarDay(year: 2026, month: 12, day: 10),
                                 deadline: LotteryDeadline(day: CalendarDay(year: 2026, month: 12, day: 5)))
        entry.opens = SaleOpening(day: CalendarDay(year: 2026, month: 12, day: 1))
        let ahead = TicketRound(event: show, entry: entry, cost: nil, at: Fixtures.date(2026, 11, 28))
        #expect(ahead.plan.map(\.kind) == [.opens, .closes, .results])
        let opened = TicketRound(event: show, entry: entry, cost: nil, at: Fixtures.date(2026, 12, 2))
        #expect(opened.plan.map(\.kind) == [.closes, .results])
    }

    // MARK: - The notification

    /// Owed for a lottery still waiting and for a sale planned, ahead of its
    /// opening; not for a round answered, an opening gone by, or one past the
    /// event's day.
    @Test func anOpeningAheadIsWarnedOf() throws {
        let lottery = LotteryEntry(round: "最速先行抽選", opens: Self.opening(inDays: 3, at: 600))
        let sale = Self.sale(opening: Self.opening(inDays: 3, at: 600))
        let answered = Self.sale(opening: Self.opening(inDays: 3, at: 600), result: .won(nil))
        let gone = LotteryEntry(round: "最速先行抽選", opens: Self.opening(inDays: -1))
        let rows = LotteryOpeningAlert.rows(in: [Self.event]) { _ in
            Tracking(lotteries: [lottery, sale, answered, gone, LotteryEntry(round: "プレイガイド先行")])
        }
        #expect(rows.count == 4)
        let due = LotteryOpeningAlert.due(in: rows, lead: 30)
        #expect(Set(due.map(\.entryID)) == [lottery.id, sale.id])
        let alert = try #require(due.first { $0.entryID == sale.id })
        #expect(alert.date == Self.opening(inDays: 3, at: 600).date(in: Self.event.timeZone).addingTimeInterval(-30 * 60))
        #expect(alert.isTimeSensitive)
        #expect(alert.title != (try #require(due.first { $0.entryID == lottery.id })).title)
        let request = alert.request
        #expect(request.content.userInfo[LotteryReminder.entryKey] as? String == sale.id.uuidString)
        #expect(request.content.body.contains(LotteryRound.label(of: sale.round)))
        #expect(alert.isScheduled(as: request))

        let moved = Fixtures.event(id: "live", title: "MyGO!!!!! 9th LIVE", date: Fixtures.day(fromToday: 2))
        #expect(LotteryOpeningAlert(Self.row(sale, for: moved), lead: 30) == nil)
    }

    /// It shares the lotteries' limit, and none come where Settings says No
    /// Alert.
    @Test func itSharesTheLotteriesLimit() {
        let sale = Self.sale(opening: Self.opening(inDays: 3, at: 600))
        let rows = [Self.row(sale)]
        let list = LotteryReminderTests.list([])
        #expect(LotteryAlert.due(in: list, opening: rows, deadlineLead: nil, openingLead: 30).count == 1)
        #expect(LotteryAlert.due(in: list, opening: rows, deadlineLead: nil, openingLead: nil).isEmpty)
        #expect(LotteryAlert.isOwn(LotteryOpeningAlert.identifier(of: sale.id, at: Self.event.id)))
    }
}
