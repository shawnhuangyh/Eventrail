import SwiftUI

/// The ticket, on the sheet of an event the reader keeps: where it seats them
/// and what it cost, where it came from, and what it still asks before it is
/// in hand — with the way to its ticket stub.
///
/// **Apart from the lotteries** (Shawn), which are on a card of their own
/// (``EventLotteriesCard``): a win is a line here, and a ticket bought —
/// 一般発売, 見切れ席, リセール, or a sale still to come — is added here, since
/// nobody drew it (``Tracking/ticketSources``). Each part opens what it is
/// about: the seat and the price Ticket Details (``TicketDetailsView``), a
/// line its round's page (``LotteryEntryView``), a payment or a pickup its
/// to-do (``TicketTodoSheet``).
struct EventTicketCard: View {
    @Environment(EventStore.self) private var store
    /// Declared to be drawn again as the day turns — see ``EnvironmentValues/today``.
    @Environment(\.today) private var today
    /// And as a round turns between midnights — see ``EnvironmentValues/ticketsTurn``.
    @Environment(\.ticketsTurn) private var ticketsTurn

    let event: Event
    /// The clock the sheet prints on.
    let clock: TimeDisplay
    let open: (EventRecordSheet) -> Void
    let makeStub: () -> Void

    private var isAhead: Bool { event.isUpcoming }

    var body: some View {
        let tracking = store.tracking(for: event)
        let sources = tracking.ticketSources
        VStack(alignment: .leading, spacing: 12) {
            CardHeader(title: "Ticket") {
                HStack(spacing: 10) {
                    let (standing, tint) = standing(tracking)
                    standing
                        .scalingFont(size: 13, weight: .semibold)
                        .foregroundStyle(tint)
                    if !sources.isEmpty {
                        CardAddButton(label: "Add Ticket") { open(.adding(.sales)) }
                    }
                }
            }
            if tracking.hasTicket { held(tracking) }
            if sources.isEmpty {
                CardNote("A lottery you win puts its ticket here. If you bought one, add it.")
                TicketForm.addButton("Add Ticket") { open(.adding(.sales)) }
            } else {
                VStack(spacing: 0) {
                    ForEach(sources) { source in
                        row(source)
                        if source.isWon { step(after: source, tracking) }
                    }
                }
                .padding(.vertical, -4)
            }
            if TicketStubFace.offered(for: tracking) {
                Divider()
                stubRow(tracking)
            }
        }
        .padding(18)
        .panel(cornerRadius: 28)
        .padding(.horizontal, 18)
    }

    /// Where the ticket stands, in a word: been, held, won and still to be
    /// paid for, given up, or none. A lottery still waiting is the Lotteries
    /// card's to say.
    private func standing(_ tracking: Tracking) -> (Text, Color) {
        if tracking.hasTicket {
            return isAhead ? (Text("Ticketed"), .trackTicket) : (Text("Attended"), .trackAttended)
        }
        if tracking.winAwaitsPayment {
            return isAhead ? (Text("Awaiting Payment"), .trackInterest) : (Text("Not Paid"), .secondary)
        }
        // Won, and its payment given up.
        if tracking.draws.contains(where: \.isWon) { return (Text("Not Paid"), .secondary) }
        return (isAhead ? Text("No ticket yet") : Text("No Ticket"), .secondary)
    }

    // MARK: - The ticket held

    /// The seat, and under it its class and the price, on the ticket's own
    /// colour — green once the reader has been. What isn't written yet asks.
    private func held(_ tracking: Tracking) -> some View {
        let tint: Color = isAhead ? .trackTicket : .trackAttended
        let seatClass = tracking.ticketClass
        return Button { open(.details) } label: {
            HStack(spacing: 13) {
                Image(systemName: "sofa")
                    .font(.system(size: 19))
                    .foregroundStyle(tint)
                    .frame(width: 28)
                VStack(alignment: .leading, spacing: 5) {
                    Group {
                        if tracking.seat.isEmpty {
                            Text("Add Seat").foregroundStyle(Color.brandTint)
                        } else {
                            Text(verbatim: tracking.seat)
                        }
                    }
                    .scalingFont(size: 17, weight: .bold)
                    .lineLimit(2)
                    HStack(spacing: 7) {
                        if !seatClass.isEmpty {
                            TicketForm.seatClassBadge(seatClass)
                            LotteryText.seatClass(seatClass)
                            Text(verbatim: "·")
                        }
                        if let price = tracking.ticketPrice {
                            Text(verbatim: price.formatted)
                        } else {
                            Text("Add Cost").foregroundStyle(Color.brandTint)
                        }
                    }
                    .scalingFont(size: 13.5, weight: .medium)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                }
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
                RowChevron()
            }
            .padding(14)
            .background(tint.opacity(0.1), in: .rect(cornerRadius: 18, style: .continuous))
            .contentShape(.rect(cornerRadius: 18, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityHint(Text("Opens the ticket details"))
    }

    // MARK: - Where it came from

    /// A round the ticket came from, or a sale it is to be bought in: opens
    /// its page. Once a sale planned is on, whether it was got is given here.
    private func row(_ source: LotteryEntry) -> some View {
        let isOut = isAhead && source.isPending && source.resultsAreOut(in: event.timeZone)
        // A sale still to come waits on no result: its line says when it opens.
        let isSettled = !source.isWon && !(isAhead && source.isPending)
        return HStack(spacing: 10) {
            Button { open(.round(source)) } label: {
                HStack(spacing: 10) {
                    rowSymbol(source.isBareTicket ? "ticket" : source.isFirstCome ? "cart" : "checkmark.seal")
                    VStack(alignment: .leading, spacing: 2) {
                        (source.isBareTicket ? Text("Ticket Source") : LotteryText.round(of: source))
                            .scalingFont(size: 14.5, weight: .semibold)
                        if let detail = detail(of: source) {
                            detail
                                .scalingFont(size: 12.5)
                                .monospacedDigit()
                                .foregroundStyle(source.isBareTicket ? AnyShapeStyle(Color.brandTint)
                                                 : AnyShapeStyle(.secondary))
                                .lineLimit(1)
                        }
                    }
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    if isSettled { LotteryResultPill(entry: source, isEventAhead: isAhead) }
                    if !isOut { RowChevron() }
                }
                .padding(.vertical, 8)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .combine)
            if isOut {
                RoundResultControl(round: TicketRound(event: event, entry: source, cost: nil), style: .menu)
            }
        }
    }

    private func rowSymbol(_ name: String, tint: Color? = nil) -> some View {
        Image(systemName: name)
            .scalingFont(size: 14, weight: .semibold)
            .foregroundStyle(tint.map { AnyShapeStyle($0) } ?? AnyShapeStyle(.tertiary))
            .frame(width: 20)
            .accessibilityHidden(true)
    }

    /// "Won · S席 × 2", "Bought · S席 × 1", or when a sale planned opens.
    private func detail(of source: LotteryEntry) -> Text? {
        if source.isBareTicket { return Text("Add how you got it") }
        guard source.isWon else { return LotteryText.opening(of: source, at: event, on: clock) }
        var line = source.isFirstCome ? Text("Bought") : Text("Won")
        if let choice = source.wonChoice { line = Text("\(line) · \(LotteryText.won(choice))") }
        if source.isPass { line = Text("\(line) · \(PassShows.caption(of: source, from: event, in: store))") }
        return line
    }

    // MARK: - What it still asks

    /// The payment and the pickup of a win: where they stand, marked with the
    /// check beside them, and opening their to-do. For one with neither
    /// written, while the event is ahead, a way to say it.
    @ViewBuilder
    private func step(after source: LotteryEntry, _ tracking: Tracking) -> some View {
        if source.payment != nil || source.pickup != nil {
            todoRow(TicketTodo(event: event, entry: source, cost: source.isPass ? source.price : tracking.price))
        } else if isAhead, !source.isBareTicket {
            Menu {
                Button("Add Payment Deadline", systemImage: "calendar.badge.clock") { open(.deadline(source)) }
                Button("Paid by Card", systemImage: "creditcard") {
                    withAnimation(.snappy) {
                        _ = store.payByCard(TicketRound(event: event, entry: source, cost: tracking.price))
                    }
                }
            } label: {
                HStack(spacing: 10) {
                    rowSymbol(TicketTodoText.symbol(of: .pay))
                    Text("Payment")
                        .scalingFont(size: 14.5, weight: .semibold)
                        .foregroundStyle(Color.primary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Text("Add")
                        .scalingFont(size: 14.5, weight: .medium)
                        .foregroundStyle(Color.brandTint)
                    RowChevron()
                }
                .padding(.vertical, 8)
                .contentShape(.rect)
            }
            .menuOrder(.fixed)
            .buttonStyle(.plain)
        }
    }

    private func todoRow(_ todo: TicketTodo) -> some View {
        let tint: Color = switch todo.state {
        case .notPaid: .secondary
        case .paid, .issued: .trackAttended
        default: TicketTodoText.tint(of: todo.kind)
        }
        return HStack(spacing: 10) {
            Button { open(.todo(TicketTodoLink(todo))) } label: {
                HStack(spacing: 10) {
                    rowSymbol(TicketTodoText.symbol(of: todo.kind), tint: tint)
                    VStack(alignment: .leading, spacing: 2) {
                        TicketTodoText.name(of: todo.state)
                            .scalingFont(size: 14.5, weight: .semibold)
                            .foregroundStyle(tint)
                        if let current = todo.current {
                            TicketTodoText.when(current, of: todo, on: clock)
                                .scalingFont(size: 12.5)
                                .monospacedDigit()
                                .foregroundStyle(isAhead && todo.isUrgent() ? AnyShapeStyle(.red) : AnyShapeStyle(.secondary))
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    if todo.isDone { RowChevron() }
                }
                .padding(.vertical, 8)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .combine)
            if let action = TicketTodoText.action(of: todo) {
                Button {
                    withAnimation(.snappy) { _ = store.advance(todo) }
                } label: {
                    action
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(Color.brandTint)
                        .padding(.horizontal, 13)
                        .frame(height: 34)
                        .background(Color.brandTint.opacity(0.12), in: .capsule)
                        .contentShape(.capsule)
                }
                .buttonStyle(.plain)
                .fixedSize()
            }
        }
    }

    // MARK: - The ticket stub

    /// Opens ``TicketStubView``: the ticket as a keepsake image, with or
    /// without a seat written down — saying to mask the seat only where
    /// there is one. Offered only with a ticket — see
    /// ``TicketStubFace/offered(for:)``.
    private func stubRow(_ tracking: Tracking) -> some View {
        Button(action: makeStub) {
            HStack(spacing: 13) {
                // The label's own colours, an ink-dark square in either mode.
                Image(systemName: "ticket")
                    .font(.system(size: 18))
                    .foregroundStyle(Color(.systemBackground))
                    .frame(width: 38, height: 38)
                    .background(Color(.label), in: .rect(cornerRadius: 11, style: .continuous))
                VStack(alignment: .leading, spacing: 4) {
                    Text("Ticket Stub")
                        .scalingFont(size: 15, weight: .bold)
                    Text(tracking.seat.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                         ? "A keepsake image to save or share"
                         : "A keepsake image to share — mask the seat first")
                        .scalingFont(size: 12, weight: .medium)
                        .foregroundStyle(.secondary)
                }
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
                RowChevron()
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
    }
}

#Preview {
    ScrollView {
        ForEach(PreviewData.events) { event in
            EventTicketCard(event: event, clock: .venue) { _ in } makeStub: {}
        }
    }
    .library(EventStore.preview)
}
