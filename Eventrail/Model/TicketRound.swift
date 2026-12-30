import Foundation

/// One round tried for, from its entry to its ticket in hand — a lottery
/// applied for and waiting on its result, then for a round won, its payment
/// and its pickup — as the Tickets card on the Me tab and the screen behind
/// it (``TicketsView``) draw it: one card through Applied → Won → Paid →
/// Issued, from the design canvas's Tickets page.
///
/// What the Lotteries and Ticket To-Dos screens were apart, as one plan.
/// **Nothing here is kept**: it is a round's own record read back — its
/// result (``LotteryEntry/outcome``), and once it is won, the to-do its
/// payment and pickup make (``TicketTodo``) — so the list, the round's own
/// page and the notifications cannot disagree.
///
/// Read at a moment (`now`), which every part of it is worked out against:
/// where it stands, the dates still ahead and how soon they are.
nonisolated struct TicketRound: Identifiable, Hashable, Sendable {
    let event: Event
    let entry: LotteryEntry
    /// What one ticket costs, where written on Ticket Details.
    let cost: Money?
    /// Where it stands.
    let stage: Stage
    /// Whether the event is over. Its round is only looked back on, under
    /// Done with Show Past: nothing on it is answered or marked.
    let isOver: Bool
    /// The dates still ahead, the next first — see ``Line``.
    let plan: [Line]
    /// How soon the next of them asks for the reader.
    let urgency: Urgency
    /// The page it is applied for or bought on (``LotteryEntry/link``), while
    /// it still can be: a lottery until it closes or its results are out, a
    /// first-come round planned until the reader says how it went.
    let page: URL?
    /// Whether it can still be applied for, or bought: when ``page`` is shown.
    let isOpen: Bool
    /// Its place among its event's rounds, in the order the event's sale
    /// runs them (``Tracking/lotteriesInOrder``).
    var order = 0

    /// The to-do's own id, and the lottery row's: one round, one id.
    var id: String { "\(event.id)/\(entry.id.uuidString)" }

    /// Where a round stands.
    nonisolated enum Stage: Hashable, Sendable {
        /// A lottery waiting on its result, its results still to come — the
        /// day, or the time written beside it — or no day written.
        case awaitingResults
        /// A lottery waiting on its result with its results out: the time
        /// written beside the day passed, or with none, the day come — today
        /// included, since results out today can be in already
        /// (``LotteryEntry/resultsAreOut(asOf:in:)``).
        case resultsOut
        /// Won, with no payment or pickup written — or, once its event is
        /// over, won and nothing more said of it.
        case won
        case awaitingPayment
        /// Won and, where a payment is written, paid; its ticket still to be
        /// issued.
        case awaitingPickup
        /// Paid for, with no pickup written: nothing more to do.
        case paid
        case issued
        /// Its payment not made in time (``TicketTodo/State/notPaid``).
        case notPaid
        case lost
        /// Still waiting on a result once its event was over: nobody wrote
        /// one down.
        case noResult

        /// Whether nothing more is asked of it, wherever its event stands.
        var isFinished: Bool {
            switch self {
            case .paid, .issued, .notPaid, .lost, .noResult: true
            case .awaitingResults, .resultsOut, .won, .awaitingPayment, .awaitingPickup: false
            }
        }
    }

    /// Which of the chips a round still in progress falls under: the step it
    /// is waiting on.
    nonisolated enum Waiting: CaseIterable, Identifiable, Hashable, Sendable {
        case results, pay, pickUp

        var id: Self { self }
    }

    /// How soon a round in progress asks for the reader.
    ///
    /// In the order the list runs, which its raw value is.
    nonisolated enum Urgency: Int, Hashable, Sendable {
        /// Its results are out, or its payment is under
        /// ``TicketTodo/urgency`` away, or past.
        case needsYou
        /// Its next date is within seven days.
        case thisWeek
        /// Further off, or with no date written.
        case later
    }

    /// One date still ahead, as a card lists them: the next drawn bold.
    nonisolated struct Line: Hashable, Sendable {
        nonisolated enum Kind: Hashable, Sendable {
            /// When the round starts taking applications, or a first-come
            /// round goes on sale (``SaleOpening``).
            case opens
            /// When the round stops taking applications (``LotteryDeadline``).
            case closes
            case results
            case payment
            case pickup
        }

        let kind: Kind
        /// The day on the hall's calendar; nil where none is written — a
        /// results day not announced, a payment deadline not written.
        let day: CalendarDay?
        /// The time on it, on the hall's clock; nil for a day alone.
        let minute: Int?
        /// The moment it falls on, on the hall's clock — a day alone at the
        /// minute it is read as — and nil with no day.
        let date: Date?
    }

    /// One step of the way, as the card's bar draws it.
    nonisolated struct Step: Identifiable, Hashable, Sendable {
        nonisolated enum Name: Hashable, Sendable {
            case applied, bought, results, won, paid, issued
        }

        let name: Name
        let status: TicketTodo.Step.Status

        var id: Name { name }
    }

    init(event: Event, entry: LotteryEntry, cost: Money?, at now: Date = .now) {
        self.event = event
        self.entry = entry
        self.cost = cost
        let isOver = !event.isUpcoming(at: now)
        self.isOver = isOver
        let todo = entry.isWon && (entry.payment != nil || entry.pickup != nil)
            ? TicketTodo(event: event, entry: entry, cost: cost) : nil
        let stage = Self.stage(of: entry, todo: todo, isOver: isOver, in: event.timeZone, at: now)
        self.stage = stage
        let plan = isOver ? [] : Self.plan(of: entry, at: stage, in: event.timeZone, at: now)
        self.plan = plan
        urgency = Self.urgency(of: stage, todo: todo, next: plan.first, at: now)
        isOpen = Self.canBeTriedFor(entry, at: stage, in: event.timeZone, at: now)
        page = isOpen ? entry.link : nil
    }

    /// Whether it is in progress: something still asked of it, for an event
    /// still ahead.
    var isInProgress: Bool { !isOver && !stage.isFinished }

    /// The to-do its payment and pickup make, once it is won with either
    /// written.
    var todo: TicketTodo? {
        guard entry.isWon, entry.payment != nil || entry.pickup != nil else { return nil }
        return TicketTodo(event: event, entry: entry, cost: cost)
    }

    /// Whether there are serial codes still to be put in for it, while they
    /// can be: what Fill In is offered for (``SerialCodesView``).
    var hasCodesToFillIn: Bool { isOpen && entry.nextCodeEntry != nil }

    /// The step it is waiting on, while it is in progress.
    var waiting: Waiting? {
        guard isInProgress else { return nil }
        return switch stage {
        case .awaitingResults, .resultsOut: .results
        case .won, .awaitingPayment: .pay
        case .awaitingPickup: .pickUp
        default: nil
        }
    }

    /// The next date ahead — what the list goes by.
    var next: Line? { plan.first }

    /// Whether a result can be given from the list: waiting on one, for an
    /// event still ahead, with its results day come or none written
    /// (``LotteryEntry/canBeDrawn(asOf:)``).
    func canBeDrawn(asOf now: Date = .now) -> Bool {
        !isOver && entry.isPending && entry.canBeDrawn(asOf: now, in: event.timeZone)
    }

    /// Whether it is a payment under ``TicketTodo/urgency`` away, or past:
    /// drawn in red, and counted on the Me tab's badge.
    var isUrgentPayment: Bool { stage == .awaitingPayment && urgency == .needsYou }

    /// When it was finished, for Done: the last step reached; for a round
    /// lost, or looked back on, its results day; else the event's day — and
    /// whether that is a moment the reader marked rather than a day written.
    fileprivate var finish: (date: Date, isMarked: Bool) {
        switch stage {
        case .paid, .issued, .notPaid:
            if let finished = todo?.finished { return (finished, true) }
        default: break
        }
        return (entry.answerDay?.date(in: .gregorian(in: event.timeZone)) ?? event.date, false)
    }

    /// The steps from the entry to the ticket, as the card's bar draws them:
    /// Applied (Bought for a first-come round), the results (Won once won),
    /// Paid — left out where a pickup is written with no payment — and
    /// Issued.
    var steps: [Step] {
        let (results, paid, issued): (TicketTodo.Step.Status, TicketTodo.Step.Status, TicketTodo.Step.Status) =
            switch stage {
            case .awaitingResults, .resultsOut, .lost, .noResult: (.now, .ahead, .ahead)
            case .won, .awaitingPayment, .notPaid: (.done, .now, .ahead)
            case .awaitingPickup: (.done, .done, .now)
            case .paid: (.done, .done, .ahead)
            case .issued: (.done, .done, .done)
            }
        // A first-come round planned is bought only once it is got.
        var steps = [Step(name: entry.isFirstCome ? .bought : .applied,
                          status: entry.isFirstCome && !entry.isWon ? .now : .done)]
        if !entry.isFirstCome {
            steps.append(Step(name: results == .done ? .won : .results, status: results))
        }
        if !(entry.payment == nil && entry.pickup != nil) {
            steps.append(Step(name: .paid, status: paid))
        }
        steps.append(Step(name: .issued, status: issued))
        return steps
    }

    // MARK: - Working it out

    /// `zone` is the hall's, which a results time is written on.
    private static func stage(of entry: LotteryEntry, todo: TicketTodo?, isOver: Bool, in zone: TimeZone,
                              at now: Date) -> Stage {
        switch entry.outcome {
        case .pending:
            if isOver { return .noResult }
            return entry.resultsAreOut(asOf: now, in: zone) ? .resultsOut : .awaitingResults
        case .lost:
            return .lost
        case .won:
            guard let todo else { return .won }
            switch todo.state {
            case .issued: return .issued
            case .notPaid: return .notPaid
            case .paid where todo.pickup == nil: return .paid
            case .awaitingPayment: return isOver ? .won : .awaitingPayment
            case .paid, .awaitingPickup: return isOver ? .won : .awaitingPickup
            }
        }
    }

    /// The dates still ahead for a round at `stage`, soonest first: while it
    /// waits on its result, its applications' opening and close while each
    /// is ahead and its results day — for a first-come round planned, the
    /// moment it goes on sale; once won, its payment — with none written, a
    /// line saying so — and its pickup, each while it is not reached.
    private static func plan(of entry: LotteryEntry, at stage: Stage, in zone: TimeZone, at now: Date) -> [Line] {
        func line(_ kind: Line.Kind, _ moment: TicketMoment?, _ stage: TicketStage) -> Line? {
            guard let moment, moment.done == nil else { return nil }
            return Line(kind: kind, day: moment.day, minute: moment.minute,
                        date: moment.day.date(at: moment.minute ?? stage.dayAloneMinute, in: zone))
        }
        let results = Line(kind: .results, day: entry.day, minute: entry.day == nil ? nil : entry.minute,
                           date: entry.day.map { $0.date(at: entry.minute ?? 0, in: zone) })
        let opens = entry.opens.map { Line(kind: .opens, day: $0.day, minute: $0.minute, date: $0.date(in: zone)) }
        switch stage {
        case .awaitingResults where entry.isFirstCome, .resultsOut where entry.isFirstCome:
            return opens.map { [$0] } ?? []
        case .awaitingResults:
            var lines: [Line] = []
            if let opens, let date = opens.date, date > now { lines.append(opens) }
            if let deadline = entry.deadline, deadline.date(in: zone) > now {
                lines.append(Line(kind: .closes, day: deadline.day, minute: deadline.minute,
                                  date: deadline.date(in: zone)))
            }
            lines.append(results)
            // No results day sorts last: there is nothing yet to count to.
            return lines.sorted { ($0.date ?? .distantFuture) < ($1.date ?? .distantFuture) }
        case .resultsOut:
            return [results]
        case .won:
            return [Line(kind: .payment, day: nil, minute: nil, date: nil)]
        case .awaitingPayment, .awaitingPickup:
            return [line(.payment, entry.payment, .payment), line(.pickup, entry.pickup, .pickup)]
                .compactMap { $0 }
        case .paid, .issued, .notPaid, .lost, .noResult:
            return []
        }
    }

    /// Whether `entry` can still be applied for, or bought.
    private static func canBeTriedFor(_ entry: LotteryEntry, at stage: Stage, in zone: TimeZone,
                                      at now: Date) -> Bool {
        switch stage {
        case .awaitingResults: entry.isFirstCome || entry.deadline.map { $0.date(in: zone) > now } ?? true
        case .resultsOut: entry.isFirstCome
        default: false
        }
    }

    private static func urgency(of stage: Stage, todo: TicketTodo?, next: Line?, at now: Date) -> Urgency {
        if stage == .resultsOut { return .needsYou }
        if stage == .awaitingPayment, todo?.isUrgent(at: now) == true { return .needsYou }
        guard let date = next?.date else { return .later }
        return date.timeIntervalSince(now) < 7 * 24 * 3600 ? .thisWeek : .later
    }
}

// MARK: - The list

/// Every round tried for across the library, as the Me card samples it and
/// the screen behind it lists it: those still in progress, by what they ask
/// next, and those done — lost, paid for, issued, not paid — by when.
///
/// `tracking` is handed over rather than the store, as ``LotteryList`` takes
/// it, so the whole of this stays `nonisolated` and testable.
nonisolated struct TicketRoundList {
    /// Every round, in progress or not, of every event, over or not.
    let rounds: [TicketRound]
    /// Those still in progress, by their next step: the ones that need the
    /// reader, then the soonest.
    let inProgress: [TicketRound]

    init(events: some Sequence<Event>, at now: Date = .now, tracking: (Event) -> Tracking) {
        var rounds: [TicketRound] = []
        // A pass once, on the first of its events still to come.
        for (event, record) in SharedRounds.counted(in: events, at: now, tracking: tracking) {
            for (order, entry) in record.drawsInOrder.enumerated() where Self.isTriedFor(entry) {
                var round = TicketRound(event: event, entry: entry,
                                        cost: entry.isPass ? entry.price : record.price, at: now)
                round.order = order
                rounds.append(round)
            }
        }
        self.rounds = rounds
        inProgress = rounds.filter(\.isInProgress).sortedIndirectly(by: Self.byNextStep)
    }

    /// Whether an entry is a round tried for: a lottery or a first-come sale
    /// — or anything with a payment or a pickup written. Not a ticket held
    /// with nothing said of how (``LotteryEntry/ticketHeld``), which every
    /// event gone to would otherwise list.
    static func isTriedFor(_ entry: LotteryEntry) -> Bool {
        entry.isLottery || entry.isFirstCome || entry.payment != nil || entry.pickup != nil
    }

    /// The next moment after `now` that a round of `events` turns by the
    /// clock alone, between midnights — its results out at the time written
    /// beside its day (``LotteryEntry/resultsAreOut(asOf:in:)``), a sale
    /// planned going on sale at the time written (``LotteryEntry/opens``), or a
    /// payment owed coming under ``TicketTodo/urgency`` — or nil where none
    /// will. What the Me tab's badge and the Tickets card wait for
    /// (``SwiftUI/EnvironmentValues/ticketsTurn``): nothing else draws them
    /// again as a payment turns urgent at two in the afternoon.
    static func nextTurn(in events: some Sequence<Event>, after now: Date = .now,
                         tracking: (Event) -> Tracking) -> Date? {
        var next: Date?
        func consider(_ moment: Date?) {
            guard let moment, moment > now else { return }
            next = min(next ?? moment, moment)
        }
        for event in events where event.isUpcoming(at: now) {
            let record = tracking(event)
            for entry in record.draws where (entry.isLottery || entry.isFirstCome) && entry.isPending {
                consider(entry.answerDate(in: event.timeZone))
            }
            for todo in TicketTodoList.todos(for: event, tracking: record) where !todo.isDone && todo.kind == .pay {
                consider(todo.due?.addingTimeInterval(-TicketTodo.urgency))
            }
        }
        return next
    }

    /// Those in progress waiting on `waiting`, or all of them.
    func inProgress(waitingOn waiting: TicketRound.Waiting?) -> [TicketRound] {
        waiting.map { waiting in inProgress.filter { $0.waiting == waiting } } ?? inProgress
    }

    /// Those done, of events still ahead — and of events over too where
    /// `showingPast` says so.
    func done(showingPast: Bool = false) -> [TicketRound] {
        rounds.filter { !$0.isInProgress && (showingPast || !$0.isOver) }
    }

    /// The rounds whose results are out, waiting to be written down.
    var resultsOut: Int { inProgress.count { $0.stage == .resultsOut } }

    /// The payments under ``TicketTodo/urgency`` away: what the Me tab's
    /// badge counts.
    var paymentsDueSoon: Int { inProgress.count(where: \.isUrgentPayment) }

    /// Those in progress, under the chip `waiting`, cut the way `order` says:
    /// by their next step into Needs You, This Week and Later, or by the
    /// month of the event, soonest first.
    func inProgressGroups(waitingOn waiting: TicketRound.Waiting?, by order: TicketOrder) -> [TicketRoundGroup] {
        let shown = inProgress(waitingOn: waiting)
        switch order {
        case .step:
            return [TicketRound.Urgency.needsYou, .thisWeek, .later].compactMap { urgency in
                let rounds = shown.filter { $0.urgency == urgency }
                guard !rounds.isEmpty else { return nil }
                let kind: TicketRoundGroup.Kind = switch urgency {
                case .needsYou: .needsYou
                case .thisWeek: .thisWeek
                case .later: .later
                }
                return TicketRoundGroup(kind: kind, rounds: rounds)
            }
        case .event:
            return TicketRoundGroup.bucketedByEvent(shown.sortedIndirectly(by: Self.byEvent))
        }
    }

    /// Those done, by the month they were finished in, the latest first — or
    /// by the month of the event: the soonest first, and where the past is
    /// shown, reading back from now, as My Events' Past does.
    func doneGroups(by order: TicketOrder, showingPast: Bool = false,
                    in calendar: Calendar = .gregorian()) -> [TicketRoundGroup] {
        let shown = done(showingPast: showingPast)
        switch order {
        case .step:
            // When each was finished is a calendar's work, so it is asked
            // once a round rather than at every comparison.
            let sorted = shown.map { (round: $0, finish: $0.finish) }.sortedIndirectly { lhs, rhs in
                lhs.finish.date != rhs.finish.date ? lhs.finish.date > rhs.finish.date
                    : Self.byEvent(lhs.round, rhs.round)
            }
            var labels = MonthGroupLabels()
            // A step reached goes under its month on the reader's clock,
            // where it was marked; a results day or an event's day under its
            // month on the hall's, where it is written. Read on the reader's,
            // midnight at a hall in Tokyo is the evening before anywhere west
            // of it, and a round lost on the 1st went under the month before.
            return TicketRoundGroup.bucketed(sorted.map { round, finish in
                (round, labels.label(of: finish.date, in: finish.isMarked ? calendar.timeZone : round.event.timeZone))
            })
        case .event:
            let sorted = showingPast ? shown.sortedIndirectly { Self.byEvent($1, $0) }
                : shown.sortedIndirectly(by: Self.byEvent)
            return TicketRoundGroup.bucketedByEvent(sorted)
        }
    }

    /// The ones that need the reader first, then the soonest next date — no
    /// date last — then the event and the order the sale runs its rounds in.
    static func byNextStep(_ lhs: TicketRound, _ rhs: TicketRound) -> Bool {
        if lhs.urgency != rhs.urgency { return lhs.urgency.rawValue < rhs.urgency.rawValue }
        let left = lhs.next?.date ?? .distantFuture, right = rhs.next?.date ?? .distantFuture
        return left != right ? left < right : byEvent(lhs, rhs)
    }

    /// The event, soonest first, then the order the sale runs its rounds in.
    static func byEvent(_ lhs: TicketRound, _ rhs: TicketRound) -> Bool {
        if lhs.event.sortDate != rhs.event.sortDate { return lhs.event.sortDate < rhs.event.sortDate }
        if lhs.event.id != rhs.event.id { return lhs.event.id < rhs.event.id }
        return lhs.order != rhs.order ? lhs.order < rhs.order : lhs.entry.id.uuidString < rhs.entry.id.uuidString
    }
}

/// A run of rounds under one header.
nonisolated struct TicketRoundGroup: Identifiable {
    let kind: Kind
    let rounds: [TicketRound]

    var id: Kind { kind }

    nonisolated enum Kind: Hashable {
        case needsYou, thisWeek, later
        /// A month, as the list's months are written.
        case month(String)
    }

    /// By the month of each round's event, as ``Event/monthGroupLabel`` names it.
    static func bucketedByEvent(_ rounds: [TicketRound]) -> [TicketRoundGroup] {
        var labels = MonthGroupLabels()
        return bucketed(rounds.map { ($0, labels.label(of: $0.event)) })
    }

    /// Rounds already in order, cut wherever the month they fall under
    /// changes.
    static func bucketed(_ rounds: [(round: TicketRound, month: String)]) -> [TicketRoundGroup] {
        var order: [String] = []
        var buckets: [String: [TicketRound]] = [:]
        for (round, key) in rounds {
            if buckets[key] == nil { order.append(key) }
            buckets[key, default: []].append(round)
        }
        return order.map { TicketRoundGroup(kind: .month($0), rounds: buckets[$0] ?? []) }
    }
}

/// Which half of the Tickets screen is on screen.
nonisolated enum TicketsHalf: CaseIterable, Identifiable {
    case inProgress, done

    var id: Self { self }
}

/// How the Tickets screen is put in order — the capsule at its foot: by the
/// step (the next one on In Progress, the last one reached on Done), or by
/// the event.
nonisolated enum TicketOrder: CaseIterable, Identifiable {
    case step, event

    var id: Self { self }
}
