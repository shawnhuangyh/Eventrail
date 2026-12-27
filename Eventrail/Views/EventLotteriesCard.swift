import SwiftUI

/// The lotteries applied for, on the sheet of an event the reader keeps: each
/// round of the sale that was drawn, in the order the sale ran them, with its
/// days and how it went — a round of several groups with that for each
/// (``LotteryGroup``) — and a way to add one.
///
/// **It ends at the result** (Shawn): what a win brings is on the Ticket card
/// (``EventTicketCard``), and so is a ticket bought first come, which nobody
/// drew. A row opens the round's own page (``LotteryEntryView``); once a
/// round's results are out, the result is given on the row.
struct EventLotteriesCard: View {
    @Environment(EventStore.self) private var store
    /// Declared to be drawn again as the day turns — see ``EnvironmentValues/today``.
    @Environment(\.today) private var today
    /// And as a round turns between midnights — see ``EnvironmentValues/ticketsTurn``.
    @Environment(\.ticketsTurn) private var ticketsTurn

    let event: Event
    /// The clock the sheet prints on.
    let clock: TimeDisplay
    let open: (EventRecordSheet) -> Void

    @State private var isConfirmingAnother = false

    var body: some View {
        let tracking = store.tracking(for: event)
        let rounds = tracking.lotteriesDrawn
        VStack(alignment: .leading, spacing: 12) {
            CardHeader(title: "Lotteries") {
                HStack(spacing: 10) {
                    if let summary = summary(tracking) {
                        summary
                            .scalingFont(size: 13, weight: .medium)
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                    }
                    if !rounds.isEmpty {
                        CardAddButton(label: "Add Lottery Entry") { add(to: tracking) }
                    }
                }
            }
            // Asked first once there is a ticket: another round tried for after
            // a win or a seat got is usually a slip of the thumb, but not
            // always — a second seat for a friend is one.
            .confirmationDialog("Add another lottery entry?", isPresented: $isConfirmingAnother,
                                titleVisibility: .visible) {
                Button("Add Entry") { open(.adding(.lotteries)) }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("You already have a ticket for this event.")
            }
            if rounds.isEmpty {
                CardNote("Follow each application from its deadline to its result.")
                TicketForm.addButton("Add Lottery Entry") { add(to: tracking) }
            } else {
                VStack(spacing: 0) {
                    ForEach(Array(rounds.enumerated()), id: \.element.id) { index, round in
                        row(round, held: tracking)
                            .padding(.vertical, 11)
                            .overlay(alignment: .top) { if index > 0 { Divider() } }
                    }
                }
                .padding(.vertical, -6)
            }
        }
        .padding(18)
        .panel(cornerRadius: 28)
        .padding(.horizontal, 18)
    }

    private func add(to tracking: Tracking) {
        if tracking.hasTicket { isConfirmingAnother = true } else { open(.adding(.lotteries)) }
    }

    /// How many times the reader applied, and how many rounds were won — or,
    /// where none was, how many are still to be settled.
    private func summary(_ tracking: Tracking) -> Text? {
        let draws = tracking.lotteryRounds
        var parts: [Text] = []
        if tracking.lotteryApplications > 0 {
            parts.append(Text("^[\(tracking.lotteryApplications) entry](inflect: true)"))
        }
        let won = draws.count(where: \.isWon), pending = draws.count(where: \.isPending)
        if won > 0 {
            parts.append(Text("\(won) won"))
        } else if pending > 0, event.isUpcoming {
            parts.append(Text("\(pending) pending"))
        }
        guard let first = parts.first else { return nil }
        return parts.dropFirst().reduce(first) { Text("\($0) · \($1)") }
    }

    // MARK: - A round

    /// The round's name and days with how it went beside them, or under them
    /// a line for each of its groups.
    @ViewBuilder
    private func row(_ round: LotteryEntry, held tracking: Tracking) -> some View {
        let draws = round.everyDraw
        VStack(alignment: .leading, spacing: 9) {
            line(of: round, going: draws.count == 1 ? draws.first : nil, held: tracking) {
                heading(round, only: draws.count == 1 ? draws.first : nil)
            }
            if draws.count > 1 {
                ForEach(Array(zip(PassShows.groups(of: round, from: event, in: store), draws)), id: \.0.id) { group, draw in
                    line(of: round, going: draw, held: tracking, hasChevron: false) {
                        HStack(spacing: 8) {
                            Text(verbatim: group.name)
                                .scalingFont(size: 13.5, weight: .medium)
                                .lineLimit(1)
                            if draw.applications > 1 {
                                Text("^[\(draw.applications) entry](inflect: true)")
                                    .scalingFont(size: 12)
                                    .monospacedDigit()
                                    .foregroundStyle(.secondary)
                                    .fixedSize()
                            }
                        }
                    }
                    .padding(.leading, 12)
                }
            }
        }
    }

    /// One line of a round, opening its page, with how `draw` went at its
    /// trailing edge — or, once its results are out, Record.
    private func line<Label: View>(of round: LotteryEntry, going draw: LotteryEntry?, held tracking: Tracking,
                                   hasChevron: Bool = true, @ViewBuilder label: () -> Label) -> some View {
        // Another show's group is said of on that show's sheet.
        let isOut = draw.map { draw in
            event.isUpcoming && draw.isPending && draw.resultsAreOut(in: event.timeZone)
                && tracking.draws.contains { $0.id == draw.id }
        } ?? false
        return HStack(spacing: 10) {
            Button { open(.round(round)) } label: {
                HStack(spacing: 10) {
                    label()
                        .frame(maxWidth: .infinity, alignment: .leading)
                    if let draw, !isOut { LotteryResultPill(entry: draw, isEventAhead: event.isUpcoming) }
                    if hasChevron, !isOut { RowChevron() }
                }
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityHint(Text("Opens the lottery entry"))
            if let draw, isOut {
                RoundResultControl(round: TicketRound(event: event, entry: draw, cost: nil), style: .menu)
            }
        }
    }

    /// The round, what it is for where that is more than this event, what was
    /// asked for, and its days.
    private func heading(_ round: LotteryEntry, only draw: LotteryEntry?) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            LotteryText.round(of: round)
                .scalingFont(size: 15, weight: .semibold)
                .foregroundStyle(round.round.isEmpty ? .secondary : .primary)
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
                if event.isUpcoming, let opening = LotteryText.opening(of: round, at: event, on: clock) {
                    opening
                }
                if event.isUpcoming, let closing = LotteryText.closing(of: round, at: event, on: clock) {
                    closing
                }
                if let when = LotteryText.when(round, isEventAhead: event.isUpcoming, at: event, on: clock) {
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
}

// MARK: - What the record's cards share

/// The plus at the head of a card that adds one more to it.
struct CardAddButton: View {
    let label: LocalizedStringKey
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: "plus")
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(Color.brandTint)
                .frame(width: 30, height: 30)
                .background(Color.brandTint.opacity(0.09), in: .circle)
                .contentShape(.circle)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(label))
    }
}

/// What a card with nothing on it yet is for.
struct CardNote: View {
    let text: LocalizedStringKey

    init(_ text: LocalizedStringKey) { self.text = text }

    var body: some View {
        Text(text)
            .scalingFont(size: 13)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

#Preview {
    ScrollView {
        ForEach(PreviewData.events) { event in
            EventLotteriesCard(event: event, clock: .venue) { _ in }
        }
    }
    .library(EventStore.preview)
}
