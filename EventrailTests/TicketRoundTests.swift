import Foundation
import Testing
@testable import Eventrail

/// Every round from its entry to its ticket, read off the record — see
/// ``TicketRound`` and ``TicketRoundList``.
@MainActor
struct TicketRoundTests {
    /// Wednesday, November 11, 2026, 17:42 in Tokyo.
    let now = Fixtures.date(2026, 11, 11, 17, 42)
    let show = Fixtures.event(id: "show", date: Fixtures.date(2026, 11, 28))
    let tour = Fixtures.event(id: "tour", date: Fixtures.date(2027, 3, 20))
    let gone = Fixtures.event(id: "gone", date: Fixtures.date(2026, 11, 1))

    static func day(_ month: Int, _ day: Int) -> CalendarDay {
        CalendarDay(year: 2026, month: month, day: day)
    }

    static let seats = LotteryChoice(seatClass: "S席", quantity: 2)

    func round(_ entry: LotteryEntry, for event: Event? = nil) -> TicketRound {
        TicketRound(event: event ?? show, entry: entry, cost: nil, at: now)
    }

    func won(payment: TicketMoment? = nil, pickup: TicketMoment? = nil) -> LotteryEntry {
        var entry = LotteryEntry(round: LotteryRound.first.rawValue, day: Self.day(11, 2), choices: [Self.seats],
                                 result: .won(Self.seats.id))
        entry.payment = payment
        entry.pickup = pickup
        return entry
    }

    // MARK: - Where a round stands

    @Test func aLotteryWaitsUntilItsResultsDayComes() {
        let ahead = LotteryEntry(round: LotteryRound.earliest.rawValue, day: Self.day(11, 20))
        let out = LotteryEntry(round: LotteryRound.earliest.rawValue, day: Self.day(11, 9))
        #expect(round(ahead).stage == .awaitingResults)
        #expect(round(LotteryEntry(round: LotteryRound.earliest.rawValue)).stage == .awaitingResults)
        #expect(round(out).stage == .resultsOut)
        #expect(round(out).urgency == .needsYou)
        #expect(round(out).waiting == .results)
    }

    /// A time written beside the results day is when they are out: until
    /// then the round is still awaiting them, as its reminder waits.
    @Test func aResultsTimeIsWhenTheyAreOut() {
        let entry = LotteryEntry(round: LotteryRound.earliest.rawValue, day: Self.day(11, 11), minute: 18 * 60)
        let before = TicketRound(event: show, entry: entry, cost: nil, at: now)
        #expect(before.stage == .awaitingResults)
        #expect(before.urgency != .needsYou)
        let after = TicketRound(event: show, entry: entry, cost: nil, at: Fixtures.date(2026, 11, 11, 18, 1))
        #expect(after.stage == .resultsOut)
        #expect(after.urgency == .needsYou)
    }

    /// On a clock behind the hall's, results announced in the hall's morning
    /// are out the evening before: Won and Lost are offered from that moment.
    @Test func aResultsTimePassedCanBeAnsweredOnAnEarlierDayHere() {
        let entry = LotteryEntry(round: LotteryRound.earliest.rawValue, day: Self.day(11, 12), minute: 10 * 60)
        let hall = Fixtures.tokyo
        // 10:30 at the hall: out, whatever this device's day.
        #expect(entry.canBeDrawn(asOf: Fixtures.date(2026, 11, 12, 10, 30), in: hall))
        #expect(entry.resultsAreOut(asOf: Fixtures.date(2026, 11, 12, 10, 30), in: hall))
        // The evening before at the hall: neither.
        #expect(!entry.resultsAreOut(asOf: now, in: hall))
    }

    /// What the Me tab's badge waits for between midnights: a results time,
    /// or a payment coming under 72 hours — the soonest still to come.
    @Test func theNextTurnIsTheSoonestResultsTimeOrUrgentPayment() {
        let results = LotteryEntry(round: LotteryRound.earliest.rawValue, day: Self.day(11, 14), minute: 12 * 60)
        let payment = won(payment: TicketMoment(day: Self.day(11, 20), minute: 21 * 60))
        let records: [Event.ID: Tracking] = [
            "show": Tracking(lotteries: [results]),
            "tour": Tracking(lotteries: [payment]),
        ]
        let turn = TicketRoundList.nextTurn(in: [show, tour], after: now) { records[$0.id] ?? Tracking() }
        // The results at noon on the 14th, before the payment turns urgent
        // at 21:00 on the 17th.
        #expect(turn == Fixtures.date(2026, 11, 14, 12, 0))
        let later = TicketRoundList.nextTurn(in: [show, tour], after: Fixtures.date(2026, 11, 14, 12, 0)) {
            records[$0.id] ?? Tracking()
        }
        #expect(later == Fixtures.date(2026, 11, 17, 21, 0))
        // A day alone turns at midnight, which the root already counts.
        let dayAlone = LotteryEntry(round: LotteryRound.earliest.rawValue, day: Self.day(11, 14))
        #expect(TicketRoundList.nextTurn(in: [show], after: now) { _ in Tracking(lotteries: [dayAlone]) } == nil)
    }

    @Test func aWinMovesOnThroughItsSteps() {
        let payment = TicketMoment(day: Self.day(11, 20))
        var paid = payment
        paid.done = now
        var issued = TicketMoment(day: Self.day(11, 25))
        issued.done = now
        #expect(round(won()).stage == .won)
        #expect(round(won()).waiting == .pay)
        #expect(round(won(payment: payment)).stage == .awaitingPayment)
        #expect(round(won(payment: paid, pickup: TicketMoment(day: Self.day(11, 25)))).stage == .awaitingPickup)
        #expect(round(won(payment: paid, pickup: TicketMoment(day: Self.day(11, 25)))).waiting == .pickUp)
        #expect(round(won(payment: paid)).stage == .paid)
        #expect(round(won(payment: paid, pickup: issued)).stage == .issued)
        #expect(round(LotteryEntry(round: LotteryRound.first.rawValue, day: Self.day(11, 2), result: .lost)).stage == .lost)
    }

    /// A round of an event over is only looked back on: one nobody answered
    /// is No Result, a win with a step still open is a win, and neither is
    /// in progress.
    @Test func anEventOverLeavesNothingInProgress() {
        let unanswered = round(LotteryEntry(round: LotteryRound.earliest.rawValue, day: Self.day(10, 20)), for: gone)
        #expect(unanswered.stage == .noResult)
        #expect(!unanswered.isInProgress)
        let unpaid = round(won(payment: TicketMoment(day: Self.day(10, 25))), for: gone)
        #expect(unpaid.stage == .won)
        #expect(!unpaid.isInProgress)
        #expect(unpaid.plan.isEmpty)
        #expect(!unanswered.canBeDrawn(asOf: now))
    }

    @Test func aFirstComeSeatIsAWinStraightAway() {
        let bought = round(LotteryEntry(round: LotteryRound.generalSale.rawValue, choices: [Self.seats]))
        #expect(bought.stage == .won)
        #expect(bought.steps.map(\.name) == [.bought, .paid, .issued])
        #expect(bought.steps.map(\.status) == [.done, .now, .ahead])
    }

    // MARK: - The dates ahead

    @Test func aLotteryListsItsCloseWhileAheadThenItsResults() {
        var entry = LotteryEntry(round: LotteryRound.earliest.rawValue, day: Self.day(11, 20), minute: 18 * 60)
        entry.deadline = LotteryDeadline(day: Self.day(11, 14))
        #expect(round(entry).plan.map(\.kind) == [.closes, .results])
        // Counted to the next of them: the close, three days off.
        #expect(round(entry).urgency == .thisWeek)
        entry.deadline = LotteryDeadline(day: Self.day(11, 10))
        #expect(round(entry).plan.map(\.kind) == [.results])
        #expect(round(entry).urgency == .later)
        // Nothing announced: a line saying so, and nothing to count to.
        let undated = round(LotteryEntry(round: LotteryRound.earliest.rawValue))
        #expect(undated.plan.map(\.kind) == [.results])
        #expect(undated.next?.day == nil)
        #expect(undated.urgency == .later)
        #expect(undated.canBeDrawn(asOf: now))
    }

    @Test func aWinListsWhatIsStillToDo() {
        let both = round(won(payment: TicketMoment(day: Self.day(11, 13)), pickup: TicketMoment(day: Self.day(11, 25))))
        #expect(both.plan.map(\.kind) == [.payment, .pickup])
        #expect(both.urgency == .needsYou)
        #expect(both.isUrgentPayment)
        // A win with nothing written says so.
        #expect(round(won()).plan.map { [$0.kind == .payment, $0.day == nil] } == [[true, true]])
        let pickup = round(won(pickup: TicketMoment(day: Self.day(11, 15))))
        #expect(pickup.urgency == .thisWeek)
        #expect(pickup.steps.map(\.name) == [.applied, .won, .issued])
        #expect(pickup.steps.map(\.status) == [.done, .done, .now])
    }

    // MARK: - The list

    func list(_ records: [Event.ID: Tracking]) -> TicketRoundList {
        TicketRoundList(events: [show, tour, gone], at: now) { records[$0.id] ?? Tracking() }
    }

    @Test func theListLeavesATicketHeldWithNothingSaidOut() {
        let rounds = list(["show": Tracking(lotteries: [.ticketHeld])]).rounds
        #expect(rounds.isEmpty)
    }

    @Test func inProgressGoesByWhatNeedsTheReaderThenTheSoonest() {
        let out = LotteryEntry(round: LotteryRound.earliest.rawValue, day: Self.day(11, 9))
        let later = LotteryEntry(round: LotteryRound.first.rawValue, day: Self.day(12, 20))
        let due = won(payment: TicketMoment(day: Self.day(11, 13)))
        let list = list(["show": Tracking(lotteries: [later, due]), "tour": Tracking(lotteries: [out])])
        #expect(list.inProgress.map(\.entry.id) == [out.id, due.id, later.id])
        #expect(list.inProgressGroups(waitingOn: nil, by: .step).map(\.kind) == [.needsYou, .later])
        #expect(list.inProgressGroups(waitingOn: .pay, by: .step).flatMap(\.rounds).map(\.entry.id) == [due.id])
        #expect(list.resultsOut == 1)
        #expect(list.paymentsDueSoon == 1)
        let byEvent = list.inProgressGroups(waitingOn: nil, by: .event)
        #expect(byEvent.flatMap(\.rounds).map(\.event.id) == ["show", "show", "tour"])
    }

    @Test func doneHoldsThePastOnlyWhenAskedFor() {
        var paid = TicketMoment(day: Self.day(11, 5))
        paid.done = Fixtures.date(2026, 11, 6, 12)
        let lost = LotteryEntry(round: LotteryRound.earliest.rawValue, day: Self.day(10, 2), result: .lost)
        let list = list(["show": Tracking(lotteries: [won(payment: paid), lost]),
                         "gone": Tracking(lotteries: [LotteryEntry(round: LotteryRound.earliest.rawValue,
                                                                   day: Self.day(10, 20))])])
        #expect(Set(list.done().map(\.stage)) == [.paid, .lost])
        #expect(list.done(showingPast: true).count == 3)
        // The latest finished first, a month apart.
        let months = list.doneGroups(by: .step, in: .gregorian(in: Fixtures.tokyo))
        #expect(months.map { $0.rounds.map(\.stage) } == [[.paid], [.lost]])
    }

    /// A round lost on the 1st is filed under the month its results day is
    /// in at the hall, not under the evening before on a reader's clock west
    /// of Tokyo.
    @Test func aRoundLostOnTheFirstStaysInItsMonthWestOfTokyo() throws {
        let first = LotteryEntry(round: LotteryRound.earliest.rawValue, day: Self.day(11, 1), result: .lost)
        let fifth = LotteryEntry(round: LotteryRound.first.rawValue, day: Self.day(11, 5), result: .lost)
        let list = list(["show": Tracking(lotteries: [first, fifth])])
        let shanghai = try #require(TimeZone(identifier: "Asia/Shanghai"))
        let months = list.doneGroups(by: .step, in: .gregorian(in: shanghai))
        let november = Fixtures.date(2026, 11, 1).formatted(.gregorian(in: Fixtures.tokyo).month(.wide).year())
        #expect(months.map(\.kind) == [.month(november.localizedUppercase)])
        #expect(months.first?.rounds.count == 2)
    }

    /// A sale missed is filed by the day it went on sale, whatever results
    /// day is left on it from when it was a lottery.
    @Test func aSaleMissedIsFiledByTheDayItWentOnSale() {
        var sale = LotteryEntry(round: LotteryRound.generalSale.rawValue, day: Self.day(11, 5), result: .lost)
        sale.opens = SaleOpening(day: Self.day(10, 20))
        let october = Fixtures.date(2026, 10, 20).formatted(.gregorian(in: Fixtures.tokyo).month(.wide).year())
        let months = list(["show": Tracking(lotteries: [sale])]).doneGroups(by: .step, in: .gregorian(in: Fixtures.tokyo))
        #expect(months.map(\.kind) == [.month(october.localizedUppercase)])
    }

    // MARK: - From the list

    func kept(_ record: Tracking) -> EventStore {
        let store = EventStore(database: LibraryDatabase(at: .memory, syncing: false), libraryFile: nil,
                               calendar: nil, venues: nil, pageReads: nil, editHistories: nil, accountEvents: nil)
        store.toggleLibraryMembership(show)
        store.setTracking(record, for: show)
        return store
    }

    /// A win given from a card settles the ticket's class; Undo takes the
    /// win back, and the class with it.
    @Test func aResultGivenComesBackWithUndo() throws {
        let entry = LotteryEntry(round: LotteryRound.earliest.rawValue, day: Self.day(11, 9), choices: [Self.seats])
        let store = kept(Tracking(lotteries: [entry]))
        let undo = try #require(store.give(.won(Self.seats.id), toRound: entry.id, of: show))
        #expect(undo.mark == .won)
        #expect(store.tracking(for: show).seatClass == "S席")
        store.take(back: undo)
        #expect(store.tracking(for: show).lotteries[0].result == .pending)
        #expect(store.tracking(for: show).seatClass.isEmpty)
    }

    @Test func aRoundLostStepsBackToWaiting() {
        let lost = LotteryEntry(round: LotteryRound.earliest.rawValue, day: Self.day(11, 9), result: .lost)
        let store = kept(Tracking(lotteries: [lost]))
        store.stepBack(TicketRound(event: show, entry: lost, cost: nil))
        #expect(store.tracking(for: show).lotteries[0].result == .pending)
    }

    /// One lost to another group's win for the same show has nothing of its
    /// own to take back.
    @Test func aRoundShutOutStepsBackToNothing() throws {
        var entry = LotteryEntry(round: LotteryRound.earliest.rawValue, day: Self.day(11, 9),
                                 choices: [LotteryChoice(seatClass: "S席")], result: .won(nil))
        entry.addGroup(on: show.id)
        let store = kept(Tracking(lotteries: [entry]))
        let lost = try #require(store.tracking(for: show).draws.last)
        #expect(lost.part?.isShutOut == true && lost.outcome == .lost)
        store.stepBack(TicketRound(event: show, entry: lost, cost: nil))
        #expect(store.tracking(for: show).lotteries == [entry])
    }

    // MARK: - What the Me card reads

    /// The Me card looks through the events ahead alone, so a round in
    /// progress has to be found there and read the same: one of a single
    /// event, a pass with a show already over, and a draw won for either day.
    @Test func theEventsAheadHoldEveryRoundInProgress() {
        func spanning(_ shows: [Event], wonFor show: Event? = nil, payment: TicketMoment? = nil) -> LotteryEntry {
            var entry = LotteryEntry(round: LotteryRound.first.rawValue, day: Self.day(11, 2))
            entry.setShows(shows.map(\.id))
            guard let show else {
                entry.addPass()
                for show in shows { entry.removeGroups(for: show.id) }
                return entry
            }
            for draw in entry.everyDraw {
                entry.change(draw.part) {
                    guard draw.part?.show == show.id else { return $0.result = .lost }
                    $0.result = .won(nil)
                    $0.payment = payment
                }
            }
            return entry
        }
        func draw(_ entry: LotteryEntry, for show: String) -> LotteryEntry.ID? { entry.draw(for: show)?.id }
        let due = TicketMoment(day: Self.day(11, 13))
        let pass = spanning([gone, show]), ahead = spanning([gone, tour], wonFor: tour, payment: due)
        let over = spanning([gone, show], wonFor: gone, payment: due)
        let alone = won(payment: due)
        let records: [Event.ID: Tracking] = [
            gone.id: Tracking(lotteries: [pass, ahead, over, won(payment: due)]),
            show.id: Tracking(lotteries: [pass, over, alone]),
            tour.id: Tracking(lotteries: [ahead]),
        ]
        func tracking(_ event: Event) -> Tracking {
            var record = records[event.id]!
            for index in record.lotteries.indices { record.lotteries[index].readOn = event.id }
            return record
        }
        let whole = TicketRoundList(events: [gone, show, tour], at: now, tracking: tracking)
        let upcoming = TicketRoundList(events: [show, tour], at: now, tracking: tracking)
        #expect(whole.inProgress.map(\.id) == upcoming.inProgress.map(\.id))
        #expect(whole.inProgress.map(\.event.id) == upcoming.inProgress.map(\.event.id))
        #expect(Set(upcoming.inProgress.map(\.entry.id)) == [draw(pass, for: LotteryGroup.pass), draw(ahead, for: tour.id), alone.id])
        #expect(whole.paymentsDueSoon == upcoming.paymentsDueSoon)
        #expect(whole.resultsOut == upcoming.resultsOut)
    }
}
