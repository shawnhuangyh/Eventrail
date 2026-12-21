import SwiftUI

/// Every lottery round entered for an event still ahead, as one list — what
/// the results-day reminders, the deadlines' alerts and the Lotteries widget
/// are read from (``LotteryReminders``, ``WidgetLink``).
///
/// Read off the same record the ticket sheet writes (``Tracking/lotteries``),
/// so nothing here is kept: a result recorded anywhere is the round's own.
///
/// Lottery rounds alone (``LotteryEntry/isLottery``): a first-come round is a
/// seat got rather than a draw waiting on anything, and a ticket carried over
/// from before entries has no round to wait for. An event whose day is over
/// leaves the list. The Tickets screen reads every round, first come and
/// over included, through ``TicketRoundList``.
///
/// `tracking` is a closure rather than the store, as ``PassportStats`` takes
/// it, so the whole type stays `nonisolated` and testable.
nonisolated struct LotteryList {
    let rows: [LotteryRow]

    init(events: some Sequence<Event>, tracking: (Event) -> Tracking) {
        // A pass once, on the first of its events still to come.
        rows = SharedRounds.counted(in: events.filter(\.isUpcoming), tracking: tracking).flatMap { event, record in
            record.drawsInOrder.enumerated()
                .filter(\.element.isLottery)
                .map { LotteryRow(event: event, entry: $0.element, order: $0.offset) }
        }
    }

    /// The rounds still waiting, by the day their results come out — the
    /// soonest first, so a day already gone leads — and a round with no day
    /// written after every one with a day. What the Lotteries widget lists.
    var next: [LotteryRow] {
        rows.filter(\.entry.isPending).sorted(by: LotteryRow.byResultsDay)
    }
}

/// One round, and the event it was entered for.
nonisolated struct LotteryRow: Identifiable, Hashable {
    let event: Event
    let entry: LotteryEntry
    /// Its place among its event's rounds, in the order the event's sale
    /// runs them (``Tracking/lotteriesInOrder``).
    var order = 0

    var id: String { "\(event.id)/\(entry.id)" }

    /// Every round of `events` that `isWanted` takes, first-come rounds
    /// included, which a ``LotteryList`` leaves out — a round of several
    /// events once, on the first still to come.
    static func rows(in events: some Sequence<Event>, where isWanted: (LotteryEntry) -> Bool,
                     tracking: (Event) -> Tracking) -> [LotteryRow] {
        SharedRounds.counted(in: events, tracking: tracking).flatMap { event, record in
            record.draws.filter(isWanted).map { LotteryRow(event: event, entry: $0) }
        }
    }

    /// What `alert` makes of each of `rows`, the first alone of each round:
    /// the draws of a round for several shows share its days, and its
    /// opening, its deadline and its results are one moment to hear of.
    static func oncePerRound<Alert>(_ rows: [LotteryRow], _ alert: (LotteryRow) -> Alert?) -> [Alert] {
        var heard = Set<LotteryEntry.ID>()
        return rows.compactMap { row in
            guard !heard.contains(row.entry.roundID), let alert = alert(row) else { return nil }
            heard.insert(row.entry.roundID)
            return alert
        }
    }

    /// Whether the event is over. Its rounds are only looked back on: one
    /// still pending is No Result — the ticket sheet's word for it — rather
    /// than out.
    var isOver: Bool { !event.isUpcoming }

    /// Whether the round is still waiting and its results are out
    /// (``LotteryEntry/resultsAreOut(asOf:in:)``), for an event still ahead.
    func isResultsOut(asOf now: Date = .now) -> Bool {
        guard !isOver, entry.isPending else { return false }
        return entry.resultsAreOut(asOf: now, in: event.timeZone)
    }

    /// The results day, soonest first and no day last, then the event.
    static func byResultsDay(_ lhs: LotteryRow, _ rhs: LotteryRow) -> Bool {
        switch (lhs.entry.day, rhs.entry.day) {
        case let (left?, right?) where left != right: return left < right
        case (.some, nil): return true
        case (nil, .some): return false
        default: return byEvent(lhs, rhs)
        }
    }

    /// The event, then the order the sale runs its rounds in.
    private static func byEvent(_ lhs: LotteryRow, _ rhs: LotteryRow) -> Bool {
        if lhs.event.sortDate != rhs.event.sortDate { return lhs.event.sortDate < rhs.event.sortDate }
        if lhs.event.id != rhs.event.id { return lhs.event.id < rhs.event.id }
        return byRound(lhs, rhs)
    }

    private static func byRound(_ lhs: LotteryRow, _ rhs: LotteryRow) -> Bool {
        lhs.order < rhs.order
    }
}

nonisolated extension LotteryEntry {
    /// Whether a result can be given yet: not while the results day written
    /// down is still to come, since nothing has been drawn to win or lose.
    /// Pending can always be given.
    ///
    /// From the start of the day on this device's clock, since a reader can
    /// hear early — or, where a time is written beside the day, from that
    /// moment on `zone`'s clock (the hall's) if it comes first: on a clock
    /// behind the hall's, results announced in the hall's morning are out the
    /// evening before.
    ///
    /// For a first-come round planned (``isPlannedSale``), the day it goes on
    /// sale, read the same way (``answerDay``).
    func canBeDrawn(asOf now: Date = .now, in zone: TimeZone? = nil) -> Bool {
        guard let day = answerDay else { return true }
        if let zone, let announced = answerDate(in: zone), announced <= now { return true }
        return day.daysAway(from: now) <= 0
    }

    /// Whether its results are out by `now`: from the moment written beside
    /// the results day, on `zone`'s clock — the hall's — or, where only the
    /// day is written, from its start on this device's clock, since they may
    /// come at any hour of it. False with no results day. Whether the round
    /// is still waiting is the caller's to ask.
    ///
    /// What makes a round Results Out (``TicketRound/Stage/resultsOut``) and
    /// puts it under Needs You: a round whose results come at 18:00 is still
    /// awaiting them at noon, as its reminder (``LotteryReminder``) says.
    /// For a first-come round planned, whether it is on sale.
    func resultsAreOut(asOf now: Date = .now, in zone: TimeZone) -> Bool {
        guard let day = answerDay else { return false }
        if let announced = answerDate(in: zone) { return announced <= now }
        return day.daysAway(from: now) <= 0
    }
}

nonisolated extension Tracking {
    /// The record with one lottery's result given — from the Tickets list,
    /// which records a result without opening the ticket sheet — and the
    /// ticket's class settled from the rounds as the sheet settles it on
    /// saving (``settleSeatClass(since:)``). The same record where there is no
    /// such lottery.
    func givingResult(_ result: LotteryResult, toLottery id: LotteryEntry.ID) -> Tracking {
        var record = updatingLottery(id) { $0.result = result }
        guard record != self else { return self }
        record.settleSeatClass(since: self)
        return record
    }

    /// Whether going from `earlier` to this took the ticket away — its last
    /// win taken out, or put back to Pending or Lost — with a seat or a cost
    /// still written for it. The two are asked only once there is a ticket,
    /// so kept, they would be kept out of sight; whoever takes the ticket
    /// away asks whether to clear them too.
    func leavesSeatOrCostBehind(since earlier: Tracking) -> Bool {
        earlier.hasTicket && !hasTicket && (!seat.isEmpty || cost != nil)
    }

    /// This, with the seat and the cost cleared.
    var clearingSeatAndCost: Tracking {
        var record = self
        record.seat = ""
        record.cost = nil
        record.currency = ""
        return record
    }
}
