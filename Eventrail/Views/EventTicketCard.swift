import SwiftUI

/// Getting into an event, whole, on the sheet of one the reader keeps: the
/// ticket held, and under it every round of the sale they are in or were —
/// lotteries and first-come alike, in the order the sale runs them — each with
/// how it went.
///
/// **One card, one way in** (Shawn): Add Lottery or Ticket asks which round it
/// is, drawn or first come. But each thing done about one opens by itself, and
/// from here rather than from inside another: what a round is, on its own page
/// (``LotteryEntryView``); putting its serial codes in, with Enter Codes
/// (``SerialCodesView``); how it went, with Record, on the row; what a win has
/// to be paid and picked up, its to-do (``TicketTodoSheet``); and the seat and
/// the price of the ticket, Ticket Details (``TicketDetailsView``).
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
    /// Handed how to take back a result given or a step marked on the card.
    let marked: (TicketTodoUndo?) -> Void

    @State private var isConfirmingAnother = false

    private var isAhead: Bool { event.isUpcoming }

    /// The title, the app's word for all of it rather than for the one ticket.
    private static let title: LocalizedStringKey = "event.tickets"

    var body: some View {
        let tracking = store.tracking(for: event)
        let rounds = tracking.lotteriesInOrder
        VStack(alignment: .leading, spacing: 12) {
            CardHeader(title: Self.title) {
                // With a ticket, the ticket says it.
                if TicketStubFace.offered(for: tracking) {
                    stubButton
                } else if !tracking.hasTicket {
                    let (standing, tint) = standing(tracking)
                    standing
                        .scalingFont(size: 13, weight: .semibold)
                        .monospacedDigit()
                        .foregroundStyle(tint)
                }
            }
            if tracking.hasTicket { held(tracking) }
            if rounds.isEmpty {
                Text("Add a lottery you enter or a ticket you buy, and follow it here to its result.")
                    .scalingFont(size: 13)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                VStack(spacing: 0) {
                    ForEach(Array(rounds.enumerated()), id: \.element.id) { index, round in
                        block(round, held: tracking)
                            .padding(.vertical, 12)
                            .overlay(alignment: .top) { if index > 0 { Divider() } }
                    }
                }
                .padding(.vertical, -6)
                Divider()
            }
            Button {
                if tracking.hasTicket { isConfirmingAnother = true } else { open(.adding) }
            } label: {
                HStack(spacing: 7) {
                    Image(systemName: "plus")
                        .font(.system(size: 13, weight: .bold))
                        .accessibilityHidden(true)
                    Text("Add Lottery or Ticket")
                }
                .scalingFont(size: 15, weight: .semibold)
                .foregroundStyle(Color.brandTint)
                .frame(maxWidth: .infinity, minHeight: 26, alignment: .leading)
                .contentShape(.interaction, Rectangle().inset(by: -10))
            }
            .buttonStyle(.plain)
            // Asked first once there is a ticket: another round after a win or
            // a seat got is usually a slip of the thumb, but not always — a
            // second seat for a friend is one.
            .confirmationDialog("Add another round?", isPresented: $isConfirmingAnother, titleVisibility: .visible) {
                Button("Add Round") { open(.adding) }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("You already have a ticket for this event.")
            }
        }
        .padding(18)
        .panel(cornerRadius: 28)
        .padding(.horizontal, 18)
    }

    /// Where it all stands, in a word: been, held, won and still to be paid
    /// for, given up, results out to be recorded, waiting on results, or no
    /// ticket — in the colours of ``TicketRoundText/tint(of:)-(TicketRound)``.
    private func standing(_ tracking: Tracking) -> (Text, Color) {
        if tracking.hasTicket {
            return isAhead ? (Text("Ticketed"), .trackTicket) : (Text("Attended"), .trackAttended)
        }
        if tracking.winAwaitsPayment {
            return isAhead ? (Text("Awaiting Payment"), .trackTicket) : (Text("Not Paid"), .secondary)
        }
        // Won, and its payment given up.
        if tracking.draws.contains(where: \.isWon) { return (Text("Not Paid"), .secondary) }
        let pending = tracking.lotteryRounds.filter(\.isPending)
        if isAhead, pending.contains(where: { $0.resultsAreOut(in: event.timeZone) }) {
            return (Text("Results Out"), .brandTint)
        }
        if isAhead, !pending.isEmpty { return (Text("\(pending.count) pending"), .trackInterest) }
        return (isAhead ? Text("No ticket yet") : Text("No Ticket"), .secondary)
    }

    // MARK: - The ticket held

    /// The ticket as one: that it is held and the seat, large, and under the
    /// tear its class and what it cost, each in a column under its name — on
    /// amber, and green once the reader has been. What isn't written yet asks.
    /// What applying cost has a column of its own beside the price: one figure
    /// for both was neither what the ticket prints nor what it says it is.
    /// Whether the two are added up is the Passport's to ask
    /// (``LotteryCostChip``).
    private func held(_ tracking: Tracking) -> some View {
        let (standing, tint) = standing(tracking)
        let seatClass = tracking.ticketClass
        let applying = costOfApplying(for: tracking)
        return Button { open(.details) } label: {
            TicketSlip(standing: standing, tint: tint, isAhead: isAhead, opens: true) {
                if tracking.seat.isEmpty {
                    Text("Add Seat").foregroundStyle(Color.brandTint)
                } else {
                    Text(verbatim: tracking.seat)
                }
            } columns: {
                if !seatClass.isEmpty {
                    TicketSlipColumn(name: "Seat Type") { LotteryText.seatClass(seatClass) }
                }
                TicketSlipColumn(name: "Price") {
                    if let price = tracking.ticketPrice {
                        Text(verbatim: price.formatted)
                            .contentTransition(.numericText())
                    } else {
                        Text("Add Cost").foregroundStyle(Color.brandTint)
                    }
                }
                if !applying.isEmpty {
                    TicketSlipColumn(name: "Lottery") {
                        Text(verbatim: Money.totals(of: applying).map(\.formatted).joined(separator: " + "))
                    }
                }
            }
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityHint(Text("Opens the ticket details"))
    }

    /// The ticket's share of what its lotteries cost, in the amounts written.
    private func costOfApplying(for tracking: Tracking) -> [Money] {
        let shows = tracking.passHeld.map { PassShows.events(of: $0, from: event, in: store) } ?? [event]
        let spent = TicketSpending.held(for: event, among: shows) { store.tracking(for: $0) }
        return spent?.lotteries.filter { $0.amount != 0 } ?? []
    }

    // MARK: - A round

    /// One round: what it is and how it went — or, where it was applied for in
    /// groups, a line for each — then what can be done about it now.
    @ViewBuilder
    private func block(_ round: LotteryEntry, held tracking: Tracking) -> some View {
        let draws = round.everyDraw
        let only = draws.count == 1 ? draws.first : nil
        VStack(alignment: .leading, spacing: 9) {
            line(of: round, going: only, held: tracking) { heading(round, only: only, standing: $0) }
            filling(round)
            if let only {
                step(after: only, held: tracking)
            } else {
                ForEach(Array(zip(PassShows.groups(of: round, from: event, in: store), draws)), id: \.0.id) { group, draw in
                    line(of: round, going: draw, held: tracking, hasChevron: false) { standing in
                        HStack(spacing: 10) {
                            Text(verbatim: group.name)
                                .scalingFont(size: 13.5, weight: .medium)
                                .lineLimit(1)
                                .frame(maxWidth: .infinity, alignment: .leading)
                            standing
                        }
                    }
                    .padding(.leading, 12)
                    step(after: draw, held: tracking)
                        .padding(.leading, 12)
                }
            }
        }
    }

    /// One line of a round, opening its page. How `draw` went and the chevron
    /// are handed to `label`, to be set beside the round's name — or, once how
    /// it went can be said, Record is at the line's trailing edge.
    private func line<Label: View>(of round: LotteryEntry, going draw: LotteryEntry?, held tracking: Tracking,
                                   hasChevron: Bool = true,
                                   @ViewBuilder label: (RoundStanding) -> Label) -> some View {
        // Another show's group is said of on that show's sheet.
        let isOut = draw.map { draw in
            isAhead && draw.isPending && draw.resultsAreOut(in: event.timeZone)
                && tracking.draws.contains { $0.id == draw.id }
        } ?? false
        // A sale still to come waits on no result: its line says when it opens.
        let saysHow = draw.map { !isOut && !$0.isBareTicket && !(isAhead && $0.isPlannedSale) } ?? false
        let result = saysHow ? draw.map { LotteryResultWord(entry: $0, isEventAhead: isAhead) } : nil
        return HStack(spacing: 10) {
            Button { open(.round(round)) } label: {
                label(RoundStanding(result: result, hasChevron: hasChevron && !isOut))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityHint(Text("Opens the lottery entry"))
            if let draw, isOut {
                RoundResultControl(round: TicketRound(event: event, entry: draw, cost: nil), style: .menu, given: marked)
            }
        }
    }

    /// The round with how it went beside it, what it is for where that is more
    /// than this event, what was asked for, and its days.
    ///
    /// Beside the name alone, as a row of My Events sets its badge: beside all
    /// of it, the days had too little of the card left and broke mid-line.
    private func heading(_ round: LotteryEntry, only draw: LotteryEntry?, standing: RoundStanding) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 10) {
                (round.isBareTicket ? Text("Ticket Source") : LotteryText.round(of: round))
                    .scalingFont(size: 15, weight: .semibold)
                    .foregroundStyle(round.round.isEmpty && !round.isBareTicket ? .secondary : .primary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                standing
            }
            if round.isBareTicket {
                Text("Add how you got it")
                    .scalingFont(size: 12.5)
                    .foregroundStyle(Color.brandTint)
            }
            if round.spansShows {
                PassShows.caption(of: round, from: event, in: store)
                    .scalingFont(size: 12.5, weight: .semibold)
                    .foregroundStyle(Color.brandTint)
                    .lineLimit(1)
            }
            Group {
                if let draw, let asked = asked(of: draw) {
                    asked.lineLimit(1)
                }
                if isAhead, let opening = LotteryText.opening(of: round, at: event, on: clock) {
                    opening
                }
                if isAhead, let closing = LotteryText.closing(of: round, at: event, on: clock) {
                    closing
                }
                if !round.isFirstCome, !round.isBareTicket,
                   let when = LotteryText.when(round, isEventAhead: isAhead, at: event, on: clock) {
                    when
                }
            }
            .scalingFont(size: 12.5)
            .monospacedDigit()
            .foregroundStyle(.secondary)
        }
        .multilineTextAlignment(.leading)
    }

    /// What it was won with, else the classes asked for, most wanted first.
    private func asked(of draw: LotteryEntry) -> Text? {
        if let won = draw.wonChoice { return LotteryText.won(won) }
        let classes = draw.choices.map(\.seatClass).filter { !$0.isEmpty }
        guard !classes.isEmpty else { return nil }
        return Text(verbatim: classes.map { SeatClass(rawValue: $0)?.name ?? $0 }.joined(separator: " / "))
    }

    // MARK: - Applying

    /// Putting the round's serial codes in (``SerialCodesView``), while it
    /// takes them — and, once it no longer does, how many went in. A round
    /// with no codes has its application page here instead.
    @ViewBuilder
    private func filling(_ round: LotteryEntry) -> some View {
        let standing = TicketRound(event: event, entry: round, cost: nil)
        let entries = round.codeEntries
        if !entries.isEmpty {
            let made = entries.count(where: \.isEntered)
            Button { open(.codes(round)) } label: {
                strip {
                    Text("\(made) of \(entries.count) entered")
                    if standing.hasCodesToFillIn, let next = round.nextCodeEntry {
                        Text(verbatim: next.code)
                            .font(.system(size: 12, weight: .medium, design: .monospaced))
                            .foregroundStyle(.secondary)
                    }
                } trailing: {
                    if standing.hasCodesToFillIn { StripButton(label: Text("Enter Codes"), isFilled: true) } else { RowChevron() }
                }
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .combine)
        } else if let page = standing.page {
            Link(destination: page) {
                strip {
                    (round.isFirstCome ? Text("Open Sale Page") : Text("Open Application Page"))
                        .foregroundStyle(Color.brandTint)
                    if let host = page.host() {
                        Text(verbatim: host)
                            .scalingFont(size: 12)
                            .foregroundStyle(.secondary)
                    }
                } trailing: {
                    Image(systemName: "arrow.up.right")
                        .scalingFont(size: 12, weight: .bold)
                        .foregroundStyle(Color.brandTint)
                }
            }
            .buttonStyle(.plain)
            .accessibilityHint(Text("Opens in your browser"))
        }
    }

    // MARK: - What a win still asks

    /// The payment and the pickup of `draw`, where it is a win of this event's
    /// with either written.
    private func todo(of draw: LotteryEntry?, held tracking: Tracking) -> TicketTodo? {
        guard let draw, draw.isWon, draw.payment != nil || draw.pickup != nil,
              tracking.draws.contains(where: { $0.id == draw.id }) else { return nil }
        return TicketTodo(event: event, entry: draw, cost: draw.isPass ? draw.price : tracking.price)
    }

    /// What a win of this event's still has to have done, marked with the
    /// button beside it, and opening its to-do. Once it is paid for and picked
    /// up, a line that says so and when, which opens the same page to read it
    /// or take it back. For one with neither written, while the event is ahead,
    /// a way to say it.
    @ViewBuilder
    private func step(after draw: LotteryEntry, held tracking: Tracking) -> some View {
        if let todo = todo(of: draw, held: tracking) {
            if todo.isDone { doneLine(todo) } else { todoStrip(todo) }
        } else if isAhead, draw.isWon, !draw.isBareTicket, tracking.draws.contains(where: { $0.id == draw.id }) {
            Menu {
                Button("Add Payment Deadline", systemImage: "calendar.badge.clock") { open(.deadline(draw)) }
                Button("Paid by Card", systemImage: "creditcard") {
                    withAnimation(.snappy) {
                        marked(store.payByCard(TicketRound(event: event, entry: draw, cost: tracking.price)))
                    }
                }
            } label: {
                strip {
                    Text("Payment")
                } trailing: {
                    StripButton(label: Text("Add"))
                }
            }
            .menuOrder(.fixed)
            .buttonStyle(.plain)
        }
    }

    /// A line of words, unlike what is still to be done: "Paid · Nov 5", in the
    /// app's colour since it opens — or, where it never was paid, in gray.
    private func doneLine(_ todo: TicketTodo) -> some View {
        Button { open(.todo(TicketTodoLink(todo))) } label: {
            HStack(spacing: 5) {
                TicketTodoText.done(todo, on: clock)
                    .scalingFont(size: 12.5, weight: .semibold)
                    .monospacedDigit()
                Image(systemName: "chevron.right")
                    .scalingFont(size: 10, weight: .semibold)
                    .accessibilityHidden(true)
            }
            .foregroundStyle(todo.state == .notPaid ? Color.secondary : Color.brandTint)
            .widerTapArea()
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
    }

    private func todoStrip(_ todo: TicketTodo) -> some View {
        HStack(spacing: 0) {
            Button { open(.todo(TicketTodoLink(todo))) } label: {
                strip {
                    // Paid for with a pickup to come: named for what is left.
                    TicketTodoText.name(of: todo.state == .paid ? .awaitingPickup : todo.state)
                        .foregroundStyle(TicketTodoText.tint(of: todo.kind))
                    if let current = todo.current {
                        // Without its weekday before it is broken in two.
                        ViewThatFits(in: .horizontal) {
                            TicketTodoText.when(current, of: todo, on: clock)
                            TicketTodoText.when(current, of: todo, on: clock, weekday: false)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .scalingFont(size: 12)
                        .foregroundStyle(isAhead && todo.isUrgent() ? AnyShapeStyle(.red) : AnyShapeStyle(.secondary))
                    }
                } trailing: {
                    EmptyView()
                }
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .combine)
            if let action = TicketTodoText.action(of: todo) {
                Button {
                    withAnimation(.snappy) { marked(store.advance(todo)) }
                } label: {
                    StripButton(label: action)
                }
                .buttonStyle(.plain)
            }
        }
    }

    /// One thing to be done about a round, on a line under it: what it is, a
    /// line under that, and its button at the other end.
    private func strip<Words: View, Trailing: View>(@ViewBuilder words: () -> Words,
                                                    @ViewBuilder trailing: () -> Trailing) -> some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) { words() }
                .scalingFont(size: 13.5, weight: .semibold)
                .monospacedDigit()
                .foregroundStyle(Color.primary)
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
            trailing()
        }
        .frame(minHeight: 40)
        .contentShape(.rect)
    }

    // MARK: - The ticket stub

    /// Opens ``TicketStubView``: the ticket as a keepsake image to share, in
    /// the card's corner rather than on a row of its own (Shawn) — by its name,
    /// since a share symbol there said the event would be sent, not that there
    /// was a stub to look at. Offered only with a ticket — see
    /// ``TicketStubFace/offered(for:)``.
    private var stubButton: some View {
        Button(action: makeStub) {
            HStack(spacing: 4) {
                Text("Ticket Stub")
                Image(systemName: "chevron.right")
                    .font(.system(size: 10, weight: .semibold))
                    .accessibilityHidden(true)
            }
            .scalingFont(size: 14, weight: .semibold)
            .foregroundStyle(Color.brandTint)
            .lineLimit(1)
            .fixedSize()
            .widerTapArea()
        }
        .buttonStyle(.plain)
    }
}

/// The button a round's line ends in: filled for what the reader is there to
/// do next, tinted for the rest.
struct StripButton: View {
    let label: Text
    var isFilled = false

    var body: some View {
        label.tintedPill(isFilled: isFilled)
    }
}

extension View {
    /// A card's small button: words on a pale blue pill, or filled.
    func tintedPill(isFilled: Bool = false) -> some View {
        font(.system(size: 13, weight: .bold))
            .foregroundStyle(isFilled ? Color.white : Color.brandTint)
            .padding(.horizontal, 13)
            .frame(height: 32)
            .background(isFilled ? Color.solidTint : Color.brandTint.opacity(0.12), in: .capsule)
            .contentShape(.capsule)
            .fixedSize()
    }
}

/// A ticket held, drawn as one: how it stands and the seat, large, and under
/// the tear what it is and cost, each in a column under its name. On the event
/// sheet's card and on On This Day's.
struct TicketSlip<Seat: View, Columns: View>: View {
    let standing: Text
    let tint: Color
    /// Whether the event is still to come: warm paper until it has been, then
    /// in `tint`.
    let isAhead: Bool
    /// Whether the whole of it opens something, which its chevron says.
    var opens = false
    @ViewBuilder let seat: Seat
    @ViewBuilder let columns: Columns

    var body: some View {
        let paper = isAhead ? Color.orange.opacity(0.1) : tint.opacity(0.1)
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 4) {
                    standing
                        .scalingFont(size: 12.5, weight: .semibold)
                        .foregroundStyle(tint)
                    seat
                        .scalingFont(size: 19, weight: .bold)
                        .lineLimit(3)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                if opens { RowChevron() }
            }
            .padding(.horizontal, 16)
            .padding(.top, 13)
            .padding(.bottom, 14)
            .background(paper, in: TicketHalf(edge: .bottom))

            HStack(alignment: .top, spacing: 12) { columns }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 16)
                .padding(.vertical, 13)
                .background(paper, in: TicketHalf(edge: .top))
                .overlay(alignment: .top) {
                    TicketTear()
                        .stroke(tint.opacity(0.45), style: StrokeStyle(lineWidth: 1, dash: [4, 4]))
                        .frame(height: 1)
                        .padding(.horizontal, TicketHalf.notch + 5)
                }
        }
        .multilineTextAlignment(.leading)
        .contentShape(.rect(cornerRadius: TicketHalf.radius, style: .continuous))
    }
}

/// One thing a ticket says under its tear, under what it is.
struct TicketSlipColumn<Value: View>: View {
    let name: LocalizedStringKey
    @ViewBuilder let value: Value

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(name)
                .scalingFont(size: 12)
                .foregroundStyle(.secondary)
                .lineLimit(1)
            value
                .scalingFont(size: 14.5, weight: .semibold)
                .monospacedDigit()
                .lineLimit(2)
        }
        .minimumScaleFactor(0.75)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// One half of a ticket, above or below its tear: rounded at the corners
/// outside, and bitten into at the two on the tear.
nonisolated struct TicketHalf: Shape {
    static let radius: CGFloat = 16
    static let notch: CGFloat = 7

    /// The side the tear is on.
    let edge: VerticalEdge

    func path(in rect: CGRect) -> Path {
        // Drawn with the tear at the foot, and turned over for the other half.
        let radius = min(Self.radius, rect.height / 2), notch = min(Self.notch, rect.height / 2)
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.minY + radius))
        path.addArc(tangent1End: CGPoint(x: rect.minX, y: rect.minY),
                    tangent2End: CGPoint(x: rect.minX + radius, y: rect.minY), radius: radius)
        path.addArc(tangent1End: CGPoint(x: rect.maxX, y: rect.minY),
                    tangent2End: CGPoint(x: rect.maxX, y: rect.minY + radius), radius: radius)
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY - notch))
        path.addArc(center: CGPoint(x: rect.maxX, y: rect.maxY), radius: notch,
                    startAngle: .degrees(-90), endAngle: .degrees(180), clockwise: true)
        path.addLine(to: CGPoint(x: rect.minX + notch, y: rect.maxY))
        path.addArc(center: CGPoint(x: rect.minX, y: rect.maxY), radius: notch,
                    startAngle: .degrees(0), endAngle: .degrees(-90), clockwise: true)
        path.closeSubpath()
        guard edge == .top else { return path }
        return path.applying(CGAffineTransform(a: 1, b: 0, c: 0, d: -1, tx: 0, ty: rect.minY + rect.maxY))
    }
}

/// The line a ticket is torn along, to be dashed.
nonisolated struct TicketTear: Shape {
    func path(in rect: CGRect) -> Path {
        Path { path in
            path.move(to: CGPoint(x: rect.minX, y: rect.midY))
            path.addLine(to: CGPoint(x: rect.maxX, y: rect.midY))
        }
    }
}

/// How a round went and the chevron of the page it opens, on the line of its
/// name (``EventTicketCard``).
private struct RoundStanding: View {
    let result: LotteryResultWord?
    let hasChevron: Bool

    var body: some View {
        HStack(spacing: 10) {
            result
            if hasChevron { RowChevron() }
        }
    }
}

#Preview {
    ScrollView {
        ForEach(PreviewData.events) { event in
            EventTicketCard(event: event, clock: .venue) { _ in } makeStub: {} marked: { _ in }
        }
    }
    .library(EventStore.preview)
}
