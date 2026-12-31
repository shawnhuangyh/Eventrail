import AppIntents
import SwiftUI
import UserNotifications
import WidgetKit

/// The lottery rounds waiting on their results, as the design's Lotteries
/// board draws them, and the payments due on rounds won: the first on the
/// small widget — a round's results out, or how many days until they are, or
/// a payment's deadline — two on the medium, and on the Lock Screen how many
/// are out, or payments close, or the next.
///
/// Read off the lottery rounds the Tickets screen lists as waiting on their
/// results (of events still ahead, by results day), so a round leaves once
/// it is given a result or its event is over; and off its payments, which
/// lead with the results out as Needs You does once under 72 hours away
/// (``WidgetPayment/isUrgent(asOf:)``), and leave once marked paid. On the medium widget a round
/// whose results are out is given Won or Lost where it stands
/// (``GiveLotteryResult``), as the card's buttons give it — Won opens the app
/// instead where the round applied with several choices, since which one
/// was won is the reader's to say.
struct LotteriesWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: WidgetKind.lotteries, provider: LotteriesProvider()) { entry in
            LotteriesWidgetView(entry: entry)
        }
        .configurationDisplayName("Lotteries")
        .description("The lottery rounds waiting on their results and the payments due — with Won or Lost once results are out.")
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryCircular, .accessoryRectangular])
    }
}

nonisolated struct LotteriesEntry: TimelineEntry, Sendable {
    let date: Date
    /// Waiting on a result as of ``date``: by results day, the soonest first
    /// — a day already come leading — and no day last.
    let rounds: [WidgetRound]
    /// Payments still to make as of ``date``, the soonest deadline first.
    var payments: [WidgetPayment] = []
}

nonisolated struct LotteriesProvider: TimelineProvider {
    func placeholder(in context: Context) -> LotteriesEntry {
        LotteriesEntry(date: .now, rounds: WidgetSamples.rounds(), payments: WidgetSamples.payments())
    }

    func getSnapshot(in context: Context, completion: @escaping @Sendable (LotteriesEntry) -> Void) {
        let entry = Self.timeline(at: .now).entries.first ?? placeholder(in: context)
        completion(context.isPreview && entry.rounds.isEmpty && entry.payments.isEmpty
                   ? placeholder(in: context) : entry)
    }

    func getTimeline(in context: Context, completion: @escaping @Sendable (Timeline<LotteriesEntry>) -> Void) {
        completion(Self.timeline(at: .now))
    }

    /// An entry now and at each of the week's midnights, when a results day
    /// comes and the days left move on — and as each event is over, on its
    /// hall's clock, when its rounds go: Tokyo's midnight is the morning in
    /// Los Angeles, and a round kept to the reader's next midnight offered
    /// Won and Lost for a show over most of a day before. And as each
    /// round's results come out where a time is written beside its day
    /// (`WidgetRound.announced`), which is when it turns out. A round given a
    /// result here, and not yet taken in by the app, is left out from the
    /// moment it was given. And as each payment comes under 72 hours away,
    /// and as its deadline passes.
    static func timeline(at now: Date) -> Timeline<LotteriesEntry> {
        let answered = Set(WidgetAnswer.waiting().map(\.answer.roundID))
        let library = WidgetLibrary.read() ?? .empty
        let rounds = library.rounds.filter { !answered.contains($0.id) }
        let payments = library.payments
        let midnights = Calendar.gregorian().midnights(after: now, count: 7)
        let within = { (moment: Date) in moment > now && moment < (midnights.last ?? now) }
        let ends = (rounds.map(\.eventEnds) + payments.map(\.eventEnds)).filter(within)
        let announced = rounds.compactMap(\.announced).filter(within)
        let pressing = payments.flatMap { [$0.due.addingTimeInterval(-WidgetPayment.urgency), $0.due] }
            .filter(within)
        let times = Set([now] + midnights + ends + announced + pressing).sorted()
        let entries = times.map { time in
            LotteriesEntry(date: time, rounds: rounds.filter { $0.eventEnds > time },
                           payments: payments.filter { $0.eventEnds > time })
        }
        return Timeline(entries: entries, policy: .atEnd)
    }
}

// MARK: - Giving a result

/// Won or Lost for one round, from the medium widget.
///
/// Run in the extension, which has no store and writes none: the answer is
/// left beside the library's copy (``WidgetAnswer``) for the app to write
/// down the next time it runs, and the widget leaves the round out until
/// then. The round's results-day reminder is taken back too, so it does not
/// ask at eight for a result already given.
struct GiveLotteryResult: AppIntent {
    static let title: LocalizedStringResource = "Give Lottery Result"
    static let isDiscoverable = false

    @Parameter(title: "Event") var eventID: String
    @Parameter(title: "Round") var entryID: String
    @Parameter(title: "Won") var won: Bool
    /// The choice won, where the round applied with one; empty otherwise.
    @Parameter(title: "Choice") var choiceID: String

    init() {}

    init(_ round: WidgetRound, won: Bool) {
        eventID = round.eventID
        entryID = round.entryID.uuidString
        self.won = won
        choiceID = won ? round.onlyChoice?.uuidString ?? "" : ""
    }

    func perform() async throws -> some IntentResult {
        guard let entry = UUID(uuidString: entryID) else { return .result() }
        let answer = WidgetAnswer(eventID: eventID, entryID: entry, won: won,
                                  choiceID: UUID(uuidString: choiceID), given: .now)
        try answer.save()
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: [answer.roundID])
        center.removeDeliveredNotifications(withIdentifiers: [answer.roundID])
        return .result()
    }
}

// MARK: - The faces

struct LotteriesWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: LotteriesEntry

    var body: some View {
        LotteriesFace(entry: entry, family: family)
    }
}

struct LotteriesFace: View {
    let entry: LotteriesEntry
    let family: WidgetFamily

    private var now: Date { entry.date }
    private var outCount: Int { entry.rounds.count { $0.isOut(asOf: now) } }
    private var urgentCount: Int { entry.payments.count { $0.isUrgent(asOf: now) } }

    /// A round or a payment, as one list draws them.
    private enum Item: Identifiable {
        case round(WidgetRound)
        case payment(WidgetPayment)

        var id: String {
            switch self {
            case .round(let round): "round/\(round.id)"
            case .payment(let payment): "payment/\(payment.id)"
            }
        }
    }

    /// What the widget leads with, as the Tickets screen's Needs You does:
    /// the rounds whose results are out, then the payments under 72 hours
    /// away; then the rest by date — results days and deadlines together —
    /// and the rounds with no results day last.
    private var items: [Item] {
        let out = entry.rounds.filter { $0.isOut(asOf: now) }
        let waiting = entry.rounds.filter { !$0.isOut(asOf: now) }
        let urgent = entry.payments.filter { $0.isUrgent(asOf: now) }
        let dated = waiting.compactMap { round in round.day.map { (round.announced ?? $0.date(), Item.round(round)) } }
            + entry.payments.filter { !$0.isUrgent(asOf: now) }.map { ($0.due, Item.payment($0)) }
        return out.map(Item.round) + urgent.map(Item.payment)
            + dated.sorted { $0.0 < $1.0 }.map(\.1)
            + waiting.filter { $0.day == nil }.map(Item.round)
    }

    var body: some View {
        content
            .containerBackground(for: .widget) { background }
            .widgetURL(link)
    }

    @ViewBuilder private var content: some View {
        switch family {
        case .accessoryCircular: circular
        case .accessoryRectangular: rectangular
        case .systemMedium: medium
        default: small
        }
    }

    @ViewBuilder private var background: some View {
        switch family {
        case .accessoryCircular: AccessoryWidgetBackground()
        case .accessoryRectangular: Color.clear
        default: WidgetWash()
        }
    }

    /// Where a tap anywhere opens the app: the round's own page where its
    /// results are out and it has a result to give, or a payment is due, and
    /// otherwise its event. The medium widget's rows carry links of their own.
    private var link: URL? {
        guard family != .systemMedium else { return nil }
        switch items.first {
        case .round(let round)?: return round.isOut(asOf: now) ? round.roundLink : round.link
        case .payment(let payment)?: return payment.roundLink
        case nil: return nil
        }
    }

    /// "Earliest Presale Lottery · 2 entries", or the round alone where both
    /// do not fit.
    private func roundLine(_ round: WidgetRound) -> some View {
        ViewThatFits(in: .horizontal) {
            if round.applications > 0 {
                Text("\(Text(verbatim: round.round)) · \(Text("^[\(round.applications) entry](inflect: true)"))")
            }
            Text(verbatim: round.round)
        }
    }

    /// "General Sale · Pay ¥17,600", or what is owed alone where both do not
    /// fit: cut at its end, the line read "Pay ¥…".
    private func paymentLine(_ payment: WidgetPayment) -> some View {
        ViewThatFits(in: .horizontal) {
            if let amount = payment.amount {
                Text("\(Text(verbatim: payment.round)) · \(Text("Pay \(amount)"))")
                Text("Pay \(amount)")
            } else {
                Text(verbatim: payment.round)
            }
        }
    }

    /// "4 rounds · 1 out · 1 to pay".
    private var summary: Text {
        var parts: [Text] = []
        if !entry.rounds.isEmpty {
            parts.append(Text("^[\(entry.rounds.count) round](inflect: true)"))
            if outCount > 0 { parts.append(Text("\(outCount) out")) }
        }
        if !entry.payments.isEmpty { parts.append(Text("\(entry.payments.count) to pay")) }
        guard let first = parts.first else { return Text(verbatim: "") }
        return parts.dropFirst().reduce(first) { Text("\($0) · \($1)") }
    }

    // MARK: Small

    @ViewBuilder private var small: some View {
        switch items.first {
        case .round(let round)?:
            if round.isOut(asOf: now) {
                smallOut(round)
            } else {
                smallWaiting(round)
            }
        case .payment(let payment)?:
            smallPayment(payment)
        case nil:
            emptyPanel
        }
    }

    /// A payment due: its deadline's tile, when it must be paid by, and its
    /// event — in red once it is under 72 hours away.
    private func smallPayment(_ payment: WidgetPayment) -> some View {
        let urgent = payment.isUrgent(asOf: now)
        return VStack(alignment: .leading, spacing: 0) {
            WidgetHeader(title: "Lotteries", symbol: "ticket")
            HStack(spacing: 9) {
                PaymentTile(payment: payment, now: now)
                VStack(alignment: .leading, spacing: 0) {
                    Text("Payment due")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(urgent ? Color.red : Color.ticketInk)
                        .widgetAccentable()
                    Text(verbatim: WidgetText.deadline(payment.due, in: payment.timeZone, asOf: now))
                        .font(.system(size: 11, weight: .semibold))
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            }
            .padding(.top, 10)
            Spacer(minLength: 4)
            Text(verbatim: payment.title)
                .font(.system(size: 12.5, weight: .semibold))
                .titleLines()
            paymentLine(payment)
                .font(.system(size: 10.5))
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .padding(.top, 2)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    /// The round whose results are out: its tile, and the reader asked to
    /// write down how it went.
    private func smallOut(_ round: WidgetRound) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            WidgetHeader(title: "Lotteries", symbol: "ticket")
            HStack(spacing: 9) {
                LotteryTile(round: round, now: now)
                VStack(alignment: .leading, spacing: 0) {
                    Text("Results out")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(Color.brandTint)
                        .widgetAccentable()
                    Text("Record it")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(Color.brandTint)
                }
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            }
            .padding(.top, 10)
            Spacer(minLength: 4)
            Text(verbatim: round.title)
                .font(.system(size: 12.5, weight: .semibold))
                .titleLines()
            roundLine(round)
                .font(.system(size: 10.5))
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .padding(.top, 2)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    /// Nothing out yet: how many days until the next results, the round's
    /// event, and how many are waiting.
    private func smallWaiting(_ round: WidgetRound) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            WidgetHeader(title: "Lotteries", symbol: "ticket")
            if let day = round.day {
                let days = day.daysToResults(from: now)
                (days == 0 ? Text("Next results") : Text("Next results in"))
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .padding(.top, 8)
                if days == 0 {
                    Text("Today")
                        .font(.system(size: 30, weight: .bold))
                        .foregroundStyle(Color.brandTint)
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                        .widgetAccentable()
                } else {
                    BigCount(count: days, unit: WidgetText.daysUnit(days), size: 38)
                }
            } else {
                Text("No results day")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .padding(.top, 8)
                Text("Not Set")
                    .font(.system(size: 26, weight: .bold))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
            Spacer(minLength: 4)
            Text(verbatim: round.title)
                .font(.system(size: 12.5, weight: .semibold))
                .titleLines()
            Text("^[\(entry.rounds.count) round](inflect: true) awaiting")
                .font(.system(size: 10.5))
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .padding(.top, 2)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    // MARK: Medium

    @ViewBuilder private var medium: some View {
        if items.isEmpty {
            emptyPanel
        } else {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    WidgetHeader(title: "Lotteries", symbol: "ticket")
                    Spacer(minLength: 6)
                    summary
                        .font(.system(size: 11, weight: .semibold))
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                ForEach(items.prefix(2)) { item in
                    switch item {
                    case .round(let round): row(round)
                    case .payment(let payment): paymentRow(payment)
                    }
                }
                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
    }

    /// One round: its tile, its event and the round — opening the event —
    /// and Won and Lost once its results are out, or how far off they are.
    private func row(_ round: WidgetRound) -> some View {
        HStack(spacing: 10) {
            Link(destination: round.link) {
                HStack(spacing: 10) {
                    LotteryTile(round: round, now: now)
                    VStack(alignment: .leading, spacing: 1) {
                        // Two lines, as in the app: a tour's nights differ
                        // only in how their titles end.
                        Text(verbatim: round.title)
                            .font(.system(size: 12.5, weight: .semibold))
                            .foregroundStyle(.primary)
                            .titleLines()
                        roundLine(round)
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            // A link draws its label in the tint, as a button would.
            .buttonStyle(.plain)
            if round.isOut(asOf: now) {
                wonButton(round)
                Button(intent: GiveLotteryResult(round, won: false)) {
                    pill(Text("Lost"), fill: Color(red: 118 / 255, green: 118 / 255, blue: 128 / 255).opacity(0.18),
                         ink: .primary)
                }
                .buttonStyle(.plain)
            } else {
                Group {
                    if let day = round.day {
                        Text(verbatim: WidgetText.relative(days: day.daysToResults(from: now)))
                    } else {
                        Text("Not Set")
                    }
                }
                .font(.system(size: 11.5, weight: .semibold))
                .monospacedDigit()
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .fixedSize()
            }
        }
    }

    /// One payment: its deadline's tile, its event and what is owed, and when
    /// it must be paid by — the whole row opening the round's page, where it
    /// is marked paid.
    private func paymentRow(_ payment: WidgetPayment) -> some View {
        Link(destination: payment.roundLink) {
            HStack(spacing: 10) {
                PaymentTile(payment: payment, now: now)
                VStack(alignment: .leading, spacing: 1) {
                    Text(verbatim: payment.title)
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(.primary)
                        .titleLines()
                    paymentLine(payment)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Text(verbatim: WidgetText.deadline(payment.due, in: payment.timeZone, asOf: now))
                    .font(.system(size: 11.5, weight: .semibold))
                    .monospacedDigit()
                    .foregroundStyle(payment.isUrgent(asOf: now) ? AnyShapeStyle(Color.red) : AnyShapeStyle(.secondary))
                    .lineLimit(1)
                    .fixedSize()
            }
        }
        .buttonStyle(.plain)
    }

    /// Won, given where it stands — or, where the round applied with several
    /// choices, the round opened in the app to say which.
    @ViewBuilder private func wonButton(_ round: WidgetRound) -> some View {
        let label = pill(Text("Won"), fill: .solidWon, ink: .white)
        if round.choices > 1 {
            Link(destination: round.roundLink) { label }
                .buttonStyle(.plain)
        } else {
            Button(intent: GiveLotteryResult(round, won: true)) { label }
                .buttonStyle(.plain)
        }
    }

    private func pill(_ text: Text, fill: Color, ink: Color) -> some View {
        text
            .font(.system(size: 11.5, weight: .bold))
            .foregroundStyle(ink)
            .lineLimit(1)
            .fixedSize()
            .padding(.horizontal, 10)
            .frame(height: 26)
            .background(fill, in: .capsule)
    }

    // MARK: Lock Screen

    /// How many days until the first of ``items``, which a tap opens: results
    /// or a payment's deadline, whichever comes sooner.
    private var daysToNext: Int? {
        switch items.first {
        case .round(let round)?: round.day?.daysToResults(from: now)
        case .payment(let payment)?: WidgetText.days(to: payment.due, in: payment.timeZone, asOf: now)
        case nil: nil
        }
    }

    /// How many rounds are out — or, with none, how many payments are close,
    /// or how many days until the next results or deadline.
    private var circular: some View {
        VStack(spacing: 1) {
            Image(systemName: "ticket")
                .font(.system(size: 13, weight: .semibold))
            if outCount > 0 {
                Text(outCount, format: .number)
                    .font(.system(size: 17, weight: .bold))
                Text("OUT")
                    .font(.system(size: 9, weight: .bold))
                    .kerning(0.4)
                    .opacity(0.8)
            } else if urgentCount > 0 {
                Text(urgentCount, format: .number)
                    .font(.system(size: 17, weight: .bold))
                Text("PAY")
                    .font(.system(size: 9, weight: .bold))
                    .kerning(0.4)
                    .opacity(0.8)
            } else if let days = daysToNext {
                (days == 0 ? Text("Today") : Text("\(days)d"))
                    .font(.system(size: 17, weight: .bold))
                Text("NEXT")
                    .font(.system(size: 9, weight: .bold))
                    .kerning(0.4)
                    .opacity(0.8)
            } else {
                Text(verbatim: "—")
                    .font(.system(size: 17, weight: .bold))
            }
        }
        .monospacedDigit()
        .lineLimit(1)
        .minimumScaleFactor(0.6)
        .padding(.horizontal, 8)
        .widgetAccentable()
    }

    /// The first thing waiting: a round's results out, a payment's deadline,
    /// or the day results come.
    private var rectangular: some View {
        VStack(alignment: .leading, spacing: 1) {
            if case .payment(let payment)? = items.first {
                Text("Pay by \(WidgetText.deadline(payment.due, in: payment.timeZone, asOf: now))")
                    .font(.system(size: 15, weight: .bold))
                    // "Pay by Tomorrow 23:59" lost its time otherwise.
                    .minimumScaleFactor(0.7)
                    .widgetAccentable()
                Text(verbatim: payment.title)
                    .font(.system(size: 13.5, weight: .medium))
                paymentLine(payment)
                    .font(.system(size: 13.5, weight: .medium))
                    .foregroundStyle(.secondary)
            } else if case .round(let round)? = items.first {
                Group {
                    if round.isOut(asOf: now) {
                        Text("Results out")
                    } else if let day = round.day {
                        Text("Results \(WidgetText.short(day, asOf: now))")
                    } else {
                        Text("No results day")
                    }
                }
                .font(.system(size: 15, weight: .bold))
                .widgetAccentable()
                Text(verbatim: round.title)
                    .font(.system(size: 13.5, weight: .medium))
                Group {
                    if !round.isOut(asOf: now), let day = round.day {
                        Text("\(Text(verbatim: round.round)) · \(Text(verbatim: WidgetText.relativeInline(days: day.daysToResults(from: now))))")
                    } else {
                        Text(verbatim: round.round)
                    }
                }
                .font(.system(size: 13.5, weight: .medium))
                .foregroundStyle(.secondary)
            } else {
                Text("Lotteries")
                    .font(.system(size: 15, weight: .bold))
                Text("No rounds awaiting results.")
                    .font(.system(size: 13.5, weight: .medium))
                    .foregroundStyle(.secondary)
            }
        }
        .lineLimit(1)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: Nothing waiting

    private var emptyPanel: some View {
        VStack(alignment: .leading, spacing: 4) {
            WidgetHeader(title: "Lotteries", symbol: "ticket")
            Spacer(minLength: 0)
            Text("No rounds awaiting results.")
                .font(.system(size: 13, weight: .semibold))
            Text("Rounds you enter for an upcoming event wait here for their results.")
                .font(.system(size: 11.5))
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

#Preview("Small", as: .systemSmall) {
    LotteriesWidget()
} timeline: {
    LotteriesEntry(date: .now, rounds: WidgetSamples.rounds())
    LotteriesEntry(date: .now, rounds: Array(WidgetSamples.rounds().dropFirst()))
}

#Preview("Medium", as: .systemMedium) {
    LotteriesWidget()
} timeline: {
    LotteriesEntry(date: .now, rounds: WidgetSamples.rounds(), payments: WidgetSamples.payments())
    LotteriesEntry(date: .now, rounds: Array(WidgetSamples.rounds().dropFirst()), payments: WidgetSamples.payments())
}

private extension CalendarDay {
    /// How many days until results that are not out yet: none on the day
    /// itself, and none where the hall's clock is still on the day before.
    func daysToResults(from now: Date) -> Int { max(0, daysAway(from: now)) }
}
