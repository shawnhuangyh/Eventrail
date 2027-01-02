import SwiftUI

/// Every round tried for, from its entry to its ticket, in one list — the
/// screen behind the Tickets card on the Me tab, from the design canvas's
/// Tickets page (`Tickets.dc.html`, `TicketsDone.dc.html`). What the
/// Lotteries and Ticket To-Dos screens were apart: a round is one card from
/// Applied through Won and Paid to Issued (``TicketRound``).
///
/// Two halves at the head, as My Events keeps its two: what is in progress —
/// by what it asks next, Needs You, This Week and Later, under chips for the
/// step waited on — and what is done, by month. A card with a page to apply or
/// buy on opens it while that can still be done. A card's button takes the
/// next step there and then: Won or Lost once the results are out, Mark as
/// Paid, Mark as Issued, or Add Payment Deadline for a win with none written.
/// A pill at the foot takes a result or a mark back. A done row swipes back
/// a step. The order is the capsule's.
///
/// Rounds of events that are over are only looked back on (Shawn), shown by
/// the button at the end of Done — not as the screen opens: no buttons, no
/// swipe, and a tap opens the event.
///
/// A `List`, for the swipes. Nothing is kept for it: see ``TicketRound``.
struct TicketsView: View {
    /// The screen's name, and the Me card's: a key of its own, since
    /// "Tickets" alone is how many tickets a choice is for.
    static let title: LocalizedStringKey = "tickets.title"

    @Environment(EventStore.self) private var store
    /// Declared to be drawn again as the day turns — see ``EnvironmentValues/today``.
    @Environment(\.today) private var today
    /// And as a round turns between midnights — see ``EnvironmentValues/ticketsTurn``.
    @Environment(\.ticketsTurn) private var ticketsTurn
    /// Which clock the dates are printed on — see ``TimeDisplay``.
    @AppStorage(TimeDisplay.storageKey) private var timeDisplay = TimeDisplay.venue

    @State private var half = TicketsHalf.inProgress
    /// The chip In Progress is held to, or nil for all of it. Not remembered.
    @State private var waiting: TicketRound.Waiting?
    @State private var order = TicketOrder.step
    /// Whether Done shows the rounds of events that are over too — not
    /// remembered between visits, as the Passport's year is not.
    @State private var showsPast = false
    @State private var openEvent: Event?
    @State private var openTodo: TicketTodoLink?
    /// The round whose own page is open.
    @State private var editing: TicketRound?
    /// The round whose serial codes are being put in.
    @State private var filling: TicketRound?
    /// And the one whose are next, once its own page has closed.
    @State private var fillingNext: TicketRound?
    /// The won round a payment deadline is being written for.
    @State private var adding: TicketRound?
    @State private var undo: TicketTodoUndo?

    var body: some View {
        let list = TicketRoundList(events: store.library) { store.tracking(for: $0) }
        List {
            // A section of its own with no gap after it, as My Events keeps
            // its halves: the gap a group opens with is for the group before.
            Section {
                Picker(Self.title, selection: $half.animation(.snappy)) {
                    ForEach(TicketsHalf.allCases) { option in
                        label(of: option, in: list).tag(option)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .padding(.horizontal, 20)
                .bareRow(EdgeInsets(top: 8, leading: 0, bottom: 14, trailing: 0))
                if half == .inProgress, !list.inProgress.isEmpty {
                    chips(list)
                        .bareRow(EdgeInsets(top: 0, leading: 0, bottom: 10, trailing: 0))
                }
            }
            .listSectionSpacing(0)

            switch half {
            case .inProgress: inProgress(list)
            case .done: done(list)
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        // Inside the room the capsule leaves, so a notice — the Me card's
        // refresh can still be running — stands above it.
        .refreshNotices(aboveBar: undo != nil || !list.rounds.isEmpty)
        .safeAreaInset(edge: .bottom) {
            VStack(spacing: 8) {
                if let undo {
                    TicketTodoUndoPill(undo: undo) { self.undo = nil }
                }
                if !list.rounds.isEmpty {
                    TicketListMenu(half: half, order: $order)
                }
            }
        }
        .monthSections()
        .washBackground()
        .navigationTitle(Text(Self.title))
        .navigationSubtitle(subtitle(list))
        .largeTitleOnMac(Text(Self.title), subtitle: subtitle(list))
        .eventPane($openEvent)
        .sheet(item: $openTodo) { link in
            TicketTodoSheet(todo: link)
                .macSheetSize(.form)
        }
        .sheet(item: $editing, onDismiss: goOnToCodes) { round in
            LotteryEntryView(event: round.event, tracking: store.tracking(for: round.event), entry: round.entry) {
                fillingNext = TicketRound(event: round.event, entry: $0, cost: nil)
            }
                .macSheetSize(.form)
        }
        .sheet(item: $filling) { round in
            SerialCodesView(event: round.event, id: round.entry.id)
                .macSheetSize(.form)
        }
        .sheet(item: $adding) { round in
            TicketDeadlineView(event: round.event, entry: round.entry, adding: .payment)
                .macSheetSize(.form)
        }
    }

    /// Goes on from a round's page to its codes, where that was asked for.
    private func goOnToCodes() {
        filling = fillingNext
        fillingNext = nil
    }

    /// What a round opens: the event, once it is over; its to-do's sheet
    /// once it is won with a step written; else its own page, where its
    /// result is written.
    private func open(_ round: TicketRound) {
        if round.isOver {
            openEvent = round.event
        } else if let todo = round.todo {
            openTodo = TicketTodoLink(todo)
        } else {
            editing = round
        }
    }

    private func label(of half: TicketsHalf, in list: TicketRoundList) -> Text {
        switch half {
        case .inProgress: Text("In Progress · \(list.inProgress.count)")
        case .done: Text("Done · \(list.done(showingPast: showsPast).count)")
        }
    }

    // MARK: - In progress

    @ViewBuilder
    private func inProgress(_ list: TicketRoundList) -> some View {
        let groups = list.inProgressGroups(waitingOn: waiting, by: order)
        if groups.isEmpty {
            emptyState.bareRow()
        }
        ForEach(groups) { group in
            Section {
                ForEach(group.rounds) { round in
                    TicketRoundCard(round: round, clock: timeDisplay, isLeading: round.urgency == .needsYou) {
                        open(round)
                    } fill: {
                        filling = round
                    } mark: {
                        if let todo = round.todo {
                            withAnimation(.snappy) { undo = store.advance(todo) ?? undo }
                        }
                    } add: {
                        adding = round
                    } payByCard: {
                        withAnimation(.snappy) { undo = store.payByCard(round) ?? undo }
                    } given: { given in
                        undo = given ?? undo
                    }
                    .cardRow()
                }
            } header: {
                GroupHeader(label: label(of: group.kind),
                            count: Text(verbatim: group.rounds.count.formatted()),
                            tint: group.kind == .needsYou ? .red : nil)
                    .listRowInsets(GroupHeader.insets)
            }
        }
    }

    /// The chips In Progress is held to: all of it, or the step waited on.
    /// Each says how many it holds; one that holds none is left out.
    private func chips(_ list: TicketRoundList) -> some View {
        ScrollView(.horizontal) {
            HStack(spacing: 8) {
                chip(nil, count: list.inProgress.count)
                ForEach(TicketRound.Waiting.allCases) { option in
                    let count = list.inProgress(waitingOn: option).count
                    if count > 0 || waiting == option { chip(option, count: count) }
                }
            }
            .padding(.horizontal, 16)
        }
        .scrollIndicators(.hidden)
    }

    private func chip(_ option: TicketRound.Waiting?, count: Int) -> some View {
        let isOn = waiting == option
        return Button {
            withAnimation(.snappy) { waiting = option }
        } label: {
            HStack(spacing: 6) {
                option.map { TicketRoundText.chip($0) } ?? Text("All")
                Text(count, format: .number)
                    .font(.system(size: 11, weight: .bold))
                    .monospacedDigit()
                    // The colour and not the style, which would be half the
                    // tint of the word beside it.
                    .foregroundStyle(isOn ? Color.white.opacity(0.85) : Color.secondary)
            }
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(isOn ? AnyShapeStyle(Color.white)
                             : AnyShapeStyle(option.map { TicketRoundText.tint(of: $0) } ?? .primary))
            .padding(.horizontal, 14)
            .frame(height: 34)
            .background {
                if isOn { Capsule().fill(Color.solidTint) }
            }
            .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .capsulePanel()
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }

    private func label(of kind: TicketRoundGroup.Kind) -> Text {
        switch kind {
        case .needsYou: Text("Needs You")
        case .thisWeek: Text("This Week")
        case .later: Text("Later")
        case .month(let month): Text(verbatim: month)
        }
    }

    // MARK: - Done

    @ViewBuilder
    private func done(_ list: TicketRoundList) -> some View {
        let groups = list.doneGroups(by: order, showingPast: showsPast)
        if groups.isEmpty {
            emptyState.bareRow()
        }
        ForEach(groups) { group in
            Section {
                ForEach(group.rounds) { round in
                    TicketDoneRow(round: round, clock: timeDisplay) { open(round) }
                        .cardRow()
                        .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                            if canStepBack(round) {
                                Button("Back a Step", systemImage: "arrow.uturn.backward") { stepBack(round) }
                                    .tint(Color.brandTint)
                            }
                        }
                        .contextMenuOnMac {
                            if canStepBack(round) {
                                Button("Back a Step", systemImage: "arrow.uturn.backward") { stepBack(round) }
                            }
                        }
                }
            } header: {
                GroupHeader(label: label(of: group.kind),
                            count: Text(verbatim: group.rounds.count.formatted()))
                    .listRowInsets(GroupHeader.insets)
            }
        }
        let past = list.done(showingPast: true).count - list.done(showingPast: false).count
        if past > 0 {
            Section {
                pastButton(past)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 14)
                    .bareRow()
            }
        }
    }

    /// The end of Done: the rounds of events that are over, and how many there
    /// are — shown, and put away again.
    private func pastButton(_ count: Int) -> some View {
        Button {
            withAnimation(.snappy) { showsPast.toggle() }
        } label: {
            Group {
                if showsPast {
                    Text("Hide Past Events", comment: "At the end of Done on Tickets: puts the rounds of events that are over away again.")
                } else {
                    Text("Show Past Events · \(count)", comment: "At the end of Done on Tickets: shows the rounds of events that are over too, and how many there are.")
                }
            }
            .scalingFont(size: 14, weight: .semibold)
            .monospacedDigit()
            .foregroundStyle(Color.brandTint)
            .padding(.horizontal, 18)
            .padding(.vertical, 10)
            .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .capsulePanel()
    }

    /// Not a round that lost to another group's win for the same show: that is
    /// taken back on the other (``LotteryEntry/isShutOut(_:)``).
    private func canStepBack(_ round: TicketRound) -> Bool {
        !round.isOver && round.entry.part?.isShutOut != true
    }

    private func stepBack(_ round: TicketRound) {
        withAnimation(.snappy) {
            undo = nil
            store.stepBack(round)
        }
    }

    // MARK: - Around the list

    /// Centred under the halves, as the design draws an empty half: a title
    /// and a line under it.
    private var emptyState: some View {
        VStack(spacing: 8) {
            if half == .inProgress {
                Text("Nothing in Progress")
                    .scalingFont(size: 17, weight: .bold)
                if waiting == nil {
                    Text("Add a lottery on an event’s page and it follows here from its results to the ticket in hand.")
                } else {
                    Text("Nothing of this kind is waiting.")
                }
            } else {
                Text("Nothing Done Yet")
                    .scalingFont(size: 17, weight: .bold)
                if showsPast {
                    Text("Rounds lost, and tickets paid for or issued, gather here.")
                } else {
                    Text("Rounds lost, and tickets paid for or issued, gather here until their event is over.")
                }
            }
        }
        .scalingFont(size: 13)
        .foregroundStyle(.secondary)
        .multilineTextAlignment(.center)
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 40)
        .padding(.top, 56)
    }

    /// How many the half on screen holds: in progress, and how many of those
    /// need the reader; done, and how many tickets of those were issued.
    private func subtitle(_ list: TicketRoundList) -> Text {
        switch half {
        case .inProgress:
            let open = Text("\(list.inProgress.count) in progress")
            let needed = list.inProgress.count { $0.urgency == .needsYou }
            return needed > 0 ? Text("\(open) · \(Text("\(needed) need you"))") : open
        case .done:
            let done = list.done(showingPast: showsPast)
            let issued = done.count { $0.stage == .issued }
            let finished = Text("\(done.count) done")
            return issued > 0 ? Text("\(finished) · \(Text("^[\(issued) ticket](inflect: true) issued"))") : finished
        }
    }
}

/// A to-do named for a sheet to open on: by id, so the sheet reads it as it
/// stands rather than as it stood when it was tapped.
struct TicketTodoLink: Identifiable, Hashable {
    let event: Event
    let id: TicketTodo.ID

    init(_ todo: TicketTodo) {
        event = todo.event
        id = todo.id
    }
}

private extension View {
    /// A row that is a card of its own.
    func cardRow() -> some View {
        bareRow(EdgeInsets(top: 4.5, leading: 16, bottom: 4.5, trailing: 16))
    }
}

/// The capsule at the foot of the Tickets screen: what it is in order of.
private struct TicketListMenu: View {
    let half: TicketsHalf
    @Binding var order: TicketOrder

    var body: some View {
        ListMenu(describes: "Sort tickets", value: label(of: order)) {
            Section("Sort") {
                ForEach(TicketOrder.allCases) { option in
                    Toggle(isOn: menuChoice($order.animation(.snappy), option)) {
                        Label { label(of: option) } icon: { Image(systemName: symbol(of: option)) }
                    }
                }
            }
        } face: {
            SortMenuFace(label: label(of: order))
        }
    }

    /// By the step: the next one on In Progress, the last one reached on
    /// Done.
    private func label(of order: TicketOrder) -> Text {
        switch (order, half) {
        case (.step, .inProgress): Text("Next Step")
        case (.step, .done): Text("Finished")
        case (.event, _): Text("Event Date")
        }
    }

    private func symbol(of order: TicketOrder) -> String {
        switch (order, half) {
        case (.step, .inProgress): "arrow.forward.circle"
        case (.step, .done): "checkmark.circle"
        case (.event, _): "music.mic"
        }
    }
}

// MARK: - A round's card

/// One round in progress: where it stands and how soon, the event, the dates
/// still ahead with their alerts — the next one bold — the steps from the
/// entry to the ticket, and the one button for the next step. The card above
/// the dates opens the round (``TicketsView``), and says which page that is.
struct TicketRoundCard: View {
    @Environment(EventStore.self) private var store
    let round: TicketRound
    let clock: TimeDisplay
    /// Whether its button is filled: the ones that need the reader.
    let isLeading: Bool
    let open: () -> Void
    /// Opens putting its serial codes in.
    let fill: () -> Void
    /// Marks the step its to-do waits on.
    let mark: () -> Void
    /// Writes a payment deadline for a win with none.
    let add: () -> Void
    /// Writes a win with no payment as paid by card at the win.
    let payByCard: () -> Void
    /// Handed how to take a result given from the card back.
    let given: (TicketTodoUndo?) -> Void

    var body: some View {
        let tint = TicketRoundText.tint(of: round)
        let isOut = round.stage == .resultsOut
        let isUrgent = round.isUrgentPayment
        VStack(alignment: .leading, spacing: 12) {
            Button(action: open) {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 8) {
                        TicketStageBadge(round: round)
                        Spacer(minLength: 8)
                        TicketRoundText.cardDue(of: round)
                            .font(.system(size: 13, weight: .bold))
                            .monospacedDigit()
                            .foregroundStyle(isUrgent ? AnyShapeStyle(.red)
                                             : isOut ? AnyShapeStyle(Color.brandTint) : AnyShapeStyle(.secondary))
                            .lineLimit(1)
                    }
                    HStack(spacing: 11) {
                        FlyerThumbnail(url: round.event.imageURL, width: 34, cornerRadius: 8)
                        VStack(alignment: .leading, spacing: 3) {
                            // Two lines, as My Events gives it, here and on
                            // the rows below: a tour's nights are rounds of
                            // their own, and differ only in how their titles
                            // end.
                            Text(round.event.title)
                                .scalingFont(size: 14.5, weight: .semibold)
                                .foregroundStyle(Color.primary)
                                .titleLines()
                                .multilineTextAlignment(.leading)
                            // A pass names its shows rather than the one day.
                            if round.entry.isPass {
                                Text("\(PassShows.caption(of: round.entry, from: round.event, in: store)) · \(round.event.venue)")
                                    .lineLimit(1)
                            } else {
                                Text(verbatim: "\(round.event.shown(on: clock).dayLine) · \(round.event.venue)")
                                    .lineLimit(1)
                            }
                            if let detail = TicketRoundText.detail(of: round, adding: .place) {
                                detail.lineLimit(1)
                            }
                            HStack(spacing: 3) {
                                destination
                                Image(systemName: "chevron.right")
                                    .font(.system(size: 9, weight: .bold))
                            }
                            .fontWeight(.semibold)
                            .foregroundStyle(Color.brandTint)
                            .padding(.top, 2)
                        }
                        .scalingFont(size: 12)
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                .contentShape(.rect)
            }
            .buttonStyle(.plain)

            // With the result out, or the sale open, the badge and the day
            // beside it have said the only date there is.
            if !isOut, !round.plan.isEmpty {
                plan(tint: tint)
            }

            TicketStepBar(steps: round.steps, tint: tint)
                .padding(.top, 2)

            // The page is opened from the codes, copied one after another.
            if round.hasCodesToFillIn { fillButton } else if let page = round.page { pageLink(to: page) }
            actions
        }
        .padding(14)
        .background(isOut ? Color.brandTint.opacity(0.07) : .clear, in: .rect(cornerRadius: 26, style: .continuous))
        .panel(cornerRadius: 26)
        .overlay {
            if isUrgent {
                RoundedRectangle(cornerRadius: 26, style: .continuous)
                    .strokeBorder(Color.red.opacity(0.45), lineWidth: 1.5)
                    .allowsHitTesting(false)
            }
        }
    }

    /// The page a tap opens, by the name it has at its head or the step it is
    /// about: a win's payment or pickup, else the round's own.
    private var destination: Text {
        if let todo = round.todo {
            return todo.kind == .pay ? Text("Payment") : Text("Ticket Pickup")
        }
        return round.entry.isFirstCome ? Text("Ticket Purchase") : Text("Lottery Entry")
    }

    /// Every date still ahead, a line each: the next one in the round's
    /// colour and bold, each with how far ahead its notification comes.
    private func plan(tint: Color) -> some View {
        VStack(spacing: 0) {
            ForEach(Array(round.plan.enumerated()), id: \.offset) { index, line in
                let isNext = index == 0
                HStack(spacing: 7) {
                    Circle()
                        .fill(isNext ? AnyShapeStyle(tint) : AnyShapeStyle(Color.primary.opacity(0.25)))
                        .frame(width: 7, height: 7)
                    TicketRoundText.line(line, of: round, on: clock)
                        .fontWeight(isNext ? .semibold : .medium)
                        // The colour, not the style: `.secondary` under the
                        // line's own is dimmed twice, fainter than its alert.
                        .foregroundStyle(isNext ? Color.primary : Color.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    switch TicketRoundText.alert(of: line, in: round) {
                    case .at(let lead)?:
                        Image(systemName: "bell")
                        Text(verbatim: lead)
                    case .off?:
                        Image(systemName: "bell.slash")
                            .accessibilityLabel(Text("No Alert"))
                    case nil:
                        EmptyView()
                    }
                }
                .padding(.horizontal, 11)
                .padding(.vertical, 9)
                .overlay(alignment: .top) {
                    if index > 0 { Divider().padding(.leading, 11) }
                }
            }
        }
        .scalingFont(size: 12.5)
        .monospacedDigit()
        .foregroundStyle(.secondary)
        .lineLimit(1)
        .minimumScaleFactor(0.8)
        .background(TicketForm.controlFill.opacity(0.7), in: .rect(cornerRadius: 14, style: .continuous))
    }

    /// The page the round is applied for on, or bought on, in the reader's
    /// browser — filled while a first-come round is on sale, where being
    /// quick is the whole of it.
    private func pageLink(to page: URL) -> some View {
        Link(destination: page) {
            HStack(spacing: 7) {
                round.entry.isFirstCome ? Text("Open Sale Page") : Text("Open Application Page")
                Image(systemName: "arrow.up.right").fontWeight(.bold)
            }
            .cardButton(filled: round.stage == .resultsOut)
        }
        .buttonStyle(.plain)
        .accessibilityHint(Text("Opens in your browser"))
    }

    /// Putting the round's serial codes in, and how many have gone in.
    private var fillButton: some View {
        let entries = round.entry.codeEntries
        return Button(action: fill) {
            HStack(spacing: 7) {
                Image(systemName: "barcode").fontWeight(.bold)
                Text("Enter Codes · \(Text("\(entries.count(where: \.isEntered)) of \(entries.count) entered"))")
                    .monospacedDigit()
            }
            .cardButton(filled: true)
        }
        .buttonStyle(.plain)
    }

    /// The one button for the next step: the result once it can be given,
    /// the step its to-do waits on, or for a win with no payment written a
    /// payment deadline — beside Paid by Card, for a win charged to a card
    /// as it was won, which is the ticket with nothing left to do (Shawn).
    /// Nothing while the results day is still to come.
    @ViewBuilder
    private var actions: some View {
        if round.canBeDrawn() {
            RoundResultControl(round: round, style: .buttons, given: given)
        } else if round.isInProgress, let todo = round.todo, let action = TicketTodoText.action(of: todo) {
            Button(action: mark) {
                HStack(spacing: 7) {
                    Image(systemName: "checkmark").fontWeight(.bold)
                    action
                }
                .cardButton(filled: isLeading)
            }
            .buttonStyle(.plain)
        } else if round.isInProgress, round.stage == .won {
            HStack(spacing: 8) {
                // "Add Deadline" beside it, where the whole name was cut off
                // at half a card's width: the sheet opens on the payment.
                Button(action: add) {
                    HStack(spacing: 7) {
                        Image(systemName: "plus").fontWeight(.bold)
                        Text("Add Deadline")
                    }
                    .cardButton(filled: false)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text("Add Payment Deadline"))
                Button(action: payByCard) {
                    HStack(spacing: 7) {
                        Image(systemName: "creditcard").fontWeight(.semibold)
                        Text("Paid by Card")
                    }
                    .cardButton(filled: false)
                }
                .buttonStyle(.plain)
            }
        }
    }
}

private extension View {
    /// A card's full-width button: filled in the app's colour, or tinted.
    func cardButton(filled: Bool) -> some View {
        font(.system(size: 14.5, weight: .semibold))
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            .padding(.horizontal, 12)
            .frame(maxWidth: .infinity)
            .frame(height: 42)
            .foregroundStyle(filled ? Color.white : Color.brandTint)
            .background(filled ? Color.solidTint : Color.brandTint.opacity(0.12), in: .capsule)
            .contentShape(.capsule)
    }
}

/// Where a round stands, as a small capsule in its colour: Awaiting Results,
/// Pay ¥17,600, Pick Up · Paid — filled where its results are out.
struct TicketStageBadge: View {
    let round: TicketRound

    var body: some View {
        let tint = TicketRoundText.tint(of: round)
        let isFilled = round.stage == .resultsOut
        TicketRoundText.stage(of: round)
            .font(.system(size: 11.5, weight: .bold))
            .lineLimit(1)
            .foregroundStyle(isFilled ? Color.white : tint)
            .padding(.horizontal, 9)
            .frame(height: 22)
            .background(isFilled ? Color.solidTint : tint.opacity(0.12), in: .capsule)
    }
}

/// The steps from the entry to the ticket, as bars along a line with their
/// names under them: those behind it green, the one it stands on in its
/// colour, the rest grey.
struct TicketStepBar: View {
    let steps: [TicketRound.Step]
    /// The colour of the step it stands on.
    let tint: Color

    var body: some View {
        HStack(alignment: .top, spacing: 6) {
            ForEach(steps) { step in
                VStack(alignment: .leading, spacing: 5) {
                    Capsule()
                        .fill(fill(of: step))
                        .frame(height: 4)
                    TicketRoundText.name(of: step)
                        .font(.system(size: 10.5, weight: step.status == .now ? .bold : .semibold))
                        .foregroundStyle(ink(of: step))
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("Progress"))
        .accessibilityValue((steps.first(where: { $0.status == .now }) ?? steps.last)
            .map { TicketRoundText.name(of: $0) } ?? Text(verbatim: ""))
    }

    private func fill(of step: TicketRound.Step) -> AnyShapeStyle {
        switch step.status {
        case .done: AnyShapeStyle(Color.trackAttended)
        case .now: AnyShapeStyle(tint)
        case .ahead: AnyShapeStyle(Color(.systemGray4))
        }
    }

    private func ink(of step: TicketRound.Step) -> AnyShapeStyle {
        switch step.status {
        case .done: AnyShapeStyle(Color.trackAttended)
        case .now: AnyShapeStyle(tint)
        case .ahead: AnyShapeStyle(.secondary)
        }
    }
}

// MARK: - Giving a result

/// Gives a round waiting on its result one from a list, written at once
/// over the record as it stands (``Tracking/givingResult(_:toLottery:)``): as
/// two buttons on a card — Won, asking which choice where there were
/// several, and Lost — or as the Me card's Record menu, a line per choice.
///
/// A round waiting on its result holds no ticket, so neither answer can take
/// one away and leave a seat or a cost behind; nothing is asked about them.
struct RoundResultControl: View {
    enum Style { case buttons, menu }

    @Environment(EventStore.self) private var store

    let round: TicketRound
    let style: Style
    /// Handed how to take the result back.
    var given: (TicketTodoUndo?) -> Void = { _ in }

    @State private var isPickingWin = false

    private var entry: LotteryEntry { round.entry }

    var body: some View {
        Group {
            switch style {
            case .buttons: buttons
            case .menu: menu
            }
        }
        .sensoryFeedback(.selection, trigger: entry.outcome)
        .confirmationDialog("Which choice did you win?", isPresented: $isPickingWin, titleVisibility: .visible) {
            ForEach(Array(entry.choices.enumerated()), id: \.element.id) { index, choice in
                // The class and how many spelled out rather than through
                // ``LotteryText/won(_:)``, whose inflected count a dialog's
                // button would show unprocessed.
                Button {
                    give(.won(choice.id))
                } label: {
                    Text("\(Text("\(LotteryChoice.ordinal(index)) Choice")) · \(LotteryText.seatClass(choice.seatClass)) × \(choice.quantity)")
                }
            }
            Button("Cancel", role: .cancel) {}
        }
    }

    private var buttons: some View {
        HStack(spacing: 8) {
            Button {
                if entry.choices.count > 1, !entry.isFirstCome {
                    isPickingWin = true
                } else {
                    give(.won(entry.choices.first?.id))
                }
            } label: {
                HStack(spacing: 7) {
                    Image(systemName: "checkmark").fontWeight(.bold)
                    LotteryText.result(.won(nil), firstCome: entry.isFirstCome)
                }
                .resultButton(ink: .white, fill: Color.solidWon)
            }
            .buttonStyle(.plain)
            Button {
                give(.lost)
            } label: {
                HStack(spacing: 7) {
                    Image(systemName: "xmark").fontWeight(.bold)
                    LotteryText.result(.lost, firstCome: entry.isFirstCome)
                }
                .resultButton(ink: .secondary, fill: Color.primary.opacity(0.08))
            }
            .buttonStyle(.plain)
        }
    }

    /// Won — with which choice, where there was more than one — and Lost, as
    /// the round's own page offers them.
    private var menu: some View {
        Menu {
            Section("Result") {
                if entry.isFirstCome {
                    // A first-come round is got with the one seat written.
                    Button { give(.won(entry.choices.first?.id)) } label: {
                        LotteryText.result(.won(nil), firstCome: true)
                    }
                } else if entry.choices.isEmpty {
                    Button("Won") { give(.won(nil)) }
                } else {
                    ForEach(Array(entry.choices.enumerated()), id: \.element.id) { index, choice in
                        Button {
                            give(.won(choice.id))
                        } label: {
                            if entry.choices.count > 1 {
                                Text("Won \(LotteryChoice.ordinal(index)) Choice")
                            } else {
                                Text("Won")
                            }
                            Text("\(LotteryText.won(choice))")
                        }
                    }
                }
                Button { give(.lost) } label: { LotteryText.result(.lost, firstCome: entry.isFirstCome) }
            }
        } label: {
            Text("Record")
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(.white)
                .padding(.horizontal, 13)
                .frame(height: 34)
                .background(Color.solidTint, in: .capsule)
                .contentShape(.capsule)
        }
        .menuOrder(.fixed)
        .buttonStyle(.plain)
        .fixedSize()
        .accessibilityLabel(Text("Record Result"))
    }

    private func give(_ result: LotteryResult) {
        withAnimation(.snappy) { given(store.give(result, toRound: entry.id, of: round.event)) }
    }
}

private extension View {
    func resultButton(ink: some ShapeStyle, fill: some ShapeStyle) -> some View {
        font(.system(size: 14.5, weight: .semibold))
            .frame(maxWidth: .infinity)
            .frame(height: 42)
            .foregroundStyle(ink)
            .background(fill, in: .capsule)
            .contentShape(.capsule)
    }
}

// MARK: - A done row

/// One round done with: how it ended and when, the event, what it was for,
/// and the way it came — "Applied · Won Nov 2 · Paid Nov 5 · Issued Nov 24".
struct TicketDoneRow: View {
    let round: TicketRound
    let clock: TimeDisplay
    let open: () -> Void

    var body: some View {
        let tint = TicketRoundText.tint(of: round)
        Button(action: open) {
            HStack(spacing: 12) {
                Image(systemName: TicketRoundText.symbol(of: round))
                    .font(.system(size: 13, weight: .heavy))
                    .foregroundStyle(tint)
                    .frame(width: 34, height: 34)
                    .background(tint.opacity(0.13), in: .circle)
                VStack(alignment: .leading, spacing: 3) {
                    TicketRoundText.finished(round, on: clock)
                        .scalingFont(size: 12, weight: .bold)
                        .foregroundStyle(tint)
                    Text(round.event.title)
                        .scalingFont(size: 14, weight: .semibold)
                        .foregroundStyle(Color.primary)
                        .titleLines()
                        .multilineTextAlignment(.leading)
                    if let detail = TicketRoundText.detail(of: round, adding: .total) {
                        detail
                            .scalingFont(size: 12)
                            .lineLimit(1)
                    }
                    TicketRoundText.trail(of: round, on: clock)
                        .scalingFont(size: 11.5)
                        .lineLimit(1)
                }
                .monospacedDigit()
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: "chevron.right")
                    .scalingFont(size: 11, weight: .bold)
                    .foregroundStyle(.tertiary)
            }
            .padding(.horizontal, 15)
            .padding(.vertical, 13)
            .contentShape(.rect(cornerRadius: 24, style: .continuous))
        }
        .buttonStyle(.plain)
        .marksEventBeside(round.event.id, cornerRadius: 24)
        .panel(cornerRadius: 24)
    }
}

// MARK: - The Me card's row

/// One round in progress on the Tickets card on the Me tab: the day of its
/// next date as a tile — filled where its results are out, red where its
/// payment is close — what it waits on, the event, how long is left, and
/// the button for the next step, in words: Enter Codes while it has serial
/// codes to put in, Record for a result, Mark Paid or Mark Issued for a to-do's
/// step.
struct TicketCardRow: View {
    /// What stands where these rows would, when there are none.
    static let emptyNote: LocalizedStringKey = "Rounds you enter for an upcoming event follow here from their results to the ticket in hand."

    let round: TicketRound
    let clock: TimeDisplay
    var showsDivider = false
    let open: () -> Void
    let fill: () -> Void
    let mark: () -> Void
    /// Handed how to take a result just given back.
    let given: (TicketTodoUndo?) -> Void

    var body: some View {
        let isOut = round.stage == .resultsOut
        HStack(spacing: 12) {
            Button(action: open) {
                HStack(spacing: 12) {
                    TicketDayTile(round: round, clock: clock)
                    VStack(alignment: .leading, spacing: 3) {
                        TicketRoundText.headline(of: round)
                            .scalingFont(size: 11.5, weight: .bold)
                            .foregroundStyle(TicketRoundText.tint(of: round))
                            .lineLimit(1)
                        Text(round.event.title)
                            .scalingFont(size: 14, weight: .semibold)
                            .titleLines()
                            .multilineTextAlignment(.leading)
                        TicketRoundText.dueLine(of: round, on: clock)
                            .scalingFont(size: 11.5, weight: .semibold)
                            .monospacedDigit()
                            .foregroundStyle(round.isUrgentPayment ? AnyShapeStyle(.red)
                                             : isOut ? AnyShapeStyle(Color.brandTint) : AnyShapeStyle(.secondary))
                            .lineLimit(1)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .contentShape(.rect)
                .accessibilityElement(children: .combine)
            }
            .buttonStyle(.plain)

            if round.canBeDrawn() {
                RoundResultControl(round: round, style: .menu, given: given)
            } else if round.hasCodesToFillIn {
                Button(action: fill) { StripButton(label: Text("Enter Codes"), isFilled: true) }
                    .buttonStyle(.plain)
            } else if let todo = round.todo, let action = TicketTodoText.action(of: todo),
                      let short = TicketTodoText.shortAction(of: todo) {
                Button(action: mark) { StripButton(label: short) }
                    .buttonStyle(.plain)
                    .accessibilityLabel(action)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .overlay(alignment: .top) {
            if showsDivider { Divider().padding(.leading, 70) }
        }
    }
}

/// The day of a round's next date as a page off a calendar: the month over
/// the day, on the clock the rest is printed on — filled in the app's colour
/// once its results are out, in red where its payment is close — or a dashed
/// outline where no date is written.
struct TicketDayTile: View {
    let round: TicketRound
    let clock: TimeDisplay

    static let size = CGSize(width: 42, height: 46)

    var body: some View {
        let face = face
        let look = look(hasDay: face != nil)
        VStack(spacing: 3) {
            Group {
                if let face {
                    Text(verbatim: face.month)
                } else {
                    // A key of its own: "Day" alone is the Passport's, and reads
                    // differently there.
                    Text(String(localized: "lottery.tile.noDay", defaultValue: "Day",
                                comment: "Over a question mark, on a lottery round's tile where no results day was announced."))
                }
            }
            .font(.system(size: 9.5, weight: .bold))
            .textCase(.uppercase)
            .kerning(0.57)
            .foregroundStyle(look.sub)
            Text(verbatim: face?.day ?? "?")
                .font(.system(size: 18, weight: .bold))
                .monospacedDigit()
                .foregroundStyle(look.fill)
        }
        .lineLimit(1)
        .minimumScaleFactor(0.7)
        .frame(width: Self.size.width, height: Self.size.height)
        .background(look.background, in: .rect(cornerRadius: 12, style: .continuous))
        .overlay {
            if face == nil {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.28), style: StrokeStyle(lineWidth: 1.2, dash: [3, 2.5]))
            } else {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.5), lineWidth: 0.5)
            }
        }
        .accessibilityHidden(true)
    }

    /// The month and the day: a moment's on the chosen clock, a day alone's
    /// as the hall's calendar has it. The figure alone either way: a day
    /// formatted as a date is 21日 in Japanese and Chinese.
    private var face: (month: String, day: String)? {
        guard let next = round.next, let day = next.day else { return nil }
        if next.minute != nil, let date = next.date {
            let zone = clock == .local ? TimeZone.current : round.event.timeZone
            return (date.formatted(.gregorian(in: zone).month(.abbreviated)),
                    Calendar.gregorian(in: zone).component(.day, from: date).formatted())
        }
        return (day.date().formatted(.gregorian().month(.abbreviated)), day.day.formatted())
    }

    private func look(hasDay: Bool) -> (fill: AnyShapeStyle, sub: AnyShapeStyle, background: AnyShapeStyle) {
        guard hasDay else {
            return (AnyShapeStyle(.secondary), AnyShapeStyle(.secondary), AnyShapeStyle(.clear))
        }
        if round.stage == .resultsOut {
            return (AnyShapeStyle(.white), AnyShapeStyle(.white.opacity(0.85)), AnyShapeStyle(Color.solidTint))
        }
        if round.isUrgentPayment {
            return (AnyShapeStyle(.white), AnyShapeStyle(.white.opacity(0.85)), AnyShapeStyle(Color.red))
        }
        return (AnyShapeStyle(.primary), AnyShapeStyle(TicketRoundText.tint(of: round)),
                AnyShapeStyle(TicketForm.controlFill.opacity(0.85)))
    }
}

// MARK: - A round's words

/// How a round is named, tinted and timed, wherever one is drawn.
enum TicketRoundText {
    /// Blue while it waits on its result — the app's own once the results
    /// are out — amber to pay, green to pick up and once it is had, grey
    /// where it came to nothing.
    static func tint(of round: TicketRound) -> Color {
        switch round.stage {
        case .awaitingResults: .trackInterest
        case .resultsOut: .brandTint
        case .won where !round.isOver, .awaitingPayment: .trackTicket
        case .awaitingPickup, .won, .paid, .issued: .trackAttended
        case .notPaid, .lost, .noResult: Color(.systemGray)
        }
    }

    static func tint(of waiting: TicketRound.Waiting) -> Color {
        switch waiting {
        case .results: .trackInterest
        case .pay: .trackTicket
        case .pickUp: .trackAttended
        }
    }

    /// A chip's word: the step waited on.
    static func chip(_ waiting: TicketRound.Waiting) -> Text {
        switch waiting {
        case .results: Text("Results")
        case .pay: Text("Pay")
        case .pickUp: Text("Pick Up")
        }
    }

    /// A card's badge: "Awaiting Results", "Results Out", "Pay ¥17,600",
    /// "Pick Up · Paid", "Won · Pay".
    static func stage(of round: TicketRound) -> Text {
        switch round.stage {
        // A first-come round planned waits on its sale, not on a draw.
        case .awaitingResults where round.entry.isFirstCome: Text("On Sale Soon")
        case .resultsOut where round.entry.isFirstCome: Text("On Sale Now")
        case .awaitingResults: Text("Awaiting Results")
        case .resultsOut: Text("Results Out")
        case .won: Text("Won · Pay")
        case .awaitingPayment, .awaitingPickup: round.todo.map(TicketTodoText.headline) ?? Text("Pay")
        case .paid, .issued, .notPaid, .lost, .noResult: doneName(of: round)
        }
    }

    /// The Me card's line over the title: as the badge, save that a round
    /// waiting on a results day still to come is named by its next date,
    /// which is what the line under the title says — its applications
    /// closing tonight read as results out tonight, under "Results". And one
    /// with serial codes still to put in by that, whatever its next date:
    /// under "Results" its button, Enter Codes, answered nothing.
    static func headline(of round: TicketRound) -> Text {
        guard round.stage == .awaitingResults else { return stage(of: round) }
        if round.hasCodesToFillIn {
            let entries = round.entry.codeEntries
            return Text("Codes to Enter · \(entries.count(where: \.isEntered))/\(entries.count)")
        }
        if round.entry.isFirstCome { return Text("On Sale") }
        return applying(round) ?? Text("Results")
    }

    /// What a lottery's next date is, while that is its applications opening
    /// or closing rather than its results.
    private static func applying(_ round: TicketRound) -> Text? {
        guard round.stage == .awaitingResults, !round.entry.isFirstCome else { return nil }
        return switch round.next?.kind {
        case .opens: Text("Entries Open")
        case .closes: Text("Entries Close")
        default: nil
        }
    }

    /// How far off the next date is, at the head of a card: as ``due(of:at:)``,
    /// saying which date it is where the badge beside it, "Awaiting Results",
    /// names another — "Entries Close · Today".
    static func cardDue(of round: TicketRound) -> Text {
        let due = due(of: round)
        return applying(round).map { Text("\($0) · \(due)") } ?? due
    }

    /// How far off the next date is: "Out since Nov 27", "In 4 days",
    /// "2 days left", "Opens in 3 days", "No deadline yet".
    static func due(of round: TicketRound, at now: Date = .now) -> Text {
        switch round.stage {
        case .resultsOut where round.entry.isFirstCome:
            guard let day = round.entry.opens?.day else { return Text("On Sale Now") }
            return day.daysAway(from: now) >= 0 ? Text("On sale today")
                : Text("On sale since \(LotteryText.short(day))")
        case .resultsOut:
            guard let day = round.entry.day else { return Text("Results Out") }
            // Ahead on this clock where the hall's is ahead of it and the
            // time written has passed: out today here, all the same.
            return day.daysAway(from: now) >= 0 ? Text("Out today") : Text("Out since \(LotteryText.short(day))")
        case .awaitingResults:
            guard let day = round.next?.day else { return Text("Not announced") }
            return Text(verbatim: LotteryText.relativeStandalone(day))
        case .won:
            return Text("No deadline yet")
        case .awaitingPayment, .awaitingPickup:
            return round.todo.map { TicketTodoText.due(of: $0, at: now) } ?? Text(verbatim: "")
        case .paid, .issued, .notPaid, .lost, .noResult:
            return Text(verbatim: "")
        }
    }

    /// The Me card's line under the title: how far off, and when — "2 days
    /// left · Nov 29, 23:59" — or for results out, since when and the round
    /// they are for: the day first, since the line is cut short beside the
    /// Record button.
    static func dueLine(of round: TicketRound, on clock: TimeDisplay) -> Text {
        let due = due(of: round)
        if round.stage == .resultsOut {
            return Text("\(due) · \(LotteryText.round(of: round.entry))")
        }
        // The line over the title names the codes, so this one the date.
        if round.hasCodesToFillIn {
            return Text("\(applying(round) ?? Text("Results")) · \(due)")
        }
        guard let next = round.next, let day = next.day else { return due }
        let when = if next.minute != nil, let date = next.date {
            round.event.printedMoment(date, on: clock)
        } else {
            LotteryText.short(day)
        }
        return Text("\(due) · \(when)")
    }

    /// One date ahead: "Entries close Tue, Dec 1 · 23:59", "Results Thu,
    /// Dec 3 · 18:00", "Pay by Sun, Nov 29 · 23:59", "Pickup opens Thu,
    /// Dec 3 · 10:00" — or that it is not written yet.
    static func line(_ line: TicketRound.Line, of round: TicketRound, on clock: TimeDisplay) -> Text {
        let moment = moment(line, of: round.event, on: clock)
        switch line.kind {
        case .opens where round.entry.isFirstCome:
            return round.stage == .resultsOut ? Text("On sale \(moment) — record it") : Text("On sale \(moment)")
        case .opens:
            return Text("Entries open \(moment)")
        case .closes:
            return Text("Entries close \(moment)")
        case .results:
            guard line.day != nil else { return Text("Results day not announced") }
            return round.stage == .resultsOut ? Text("Results out \(moment) — record it") : Text("Results \(moment)")
        case .payment:
            return line.day == nil ? Text("Payment deadline not written") : Text("Pay by \(moment)")
        case .pickup:
            return Text("Pickup opens \(moment)")
        }
    }

    /// "Fri, Nov 13 · 23:59" on `clock`, or the hall's day alone where no
    /// time was written — as ``TicketTodoText/moment(_:of:on:)`` prints a
    /// step.
    static func moment(_ line: TicketRound.Line, of event: Event, on clock: TimeDisplay) -> String {
        guard let date = line.date else { return "" }
        guard line.minute != nil else {
            return date.formatted(.gregorian(in: event.timeZone).weekday(.abbreviated).month(.abbreviated).day())
        }
        let zone = clock == .local ? TimeZone.current : event.timeZone
        var time = Date.FormatStyle(date: .omitted, time: .shortened)
        time.timeZone = zone
        return "\(date.formatted(.gregorian(in: zone).weekday(.abbreviated).month(.abbreviated).day())) · \(date.formatted(time))"
    }

    /// What a date's line says of its notification.
    enum AlertMark {
        /// It comes this far ahead, as Settings says.
        case at(String)
        /// None will come.
        case off
    }

    /// How far ahead of `line` its notification comes, as Settings says — a
    /// results day alone at the evening hour its reminder keeps — and nil
    /// where there is nothing to say: no date, or the results already out.
    static func alert(of line: TicketRound.Line, in round: TicketRound) -> AlertMark? {
        guard line.date != nil, round.stage != .resultsOut else { return nil }
        let reminders = LotteryReminders.shared
        guard reminders.isEnabled else { return .off }
        let lead: Int? = switch line.kind {
        case .opens: reminders.openingLead
        case .closes: reminders.deadlineLead
        case .results: 0
        case .payment: TicketTodoText.lead(of: .payment)
        case .pickup: TicketTodoText.lead(of: .pickup)
        }
        guard let lead else { return .off }
        if line.kind == .results, line.minute == nil, let day = line.day,
           let evening = LotteryReminder.evening(of: day) {
            return .at(evening.formatted(date: .omitted, time: .shortened))
        }
        return .at(ReminderLead.label(of: lead))
    }

    /// What a card or a done row says the round was for: the round, then
    /// what was won and, as `extra` says, where it is paid or what it cost —
    /// or, while nothing is won, how many times it was entered and the seats
    /// applied for: "Earliest Presale Lottery · 3 entries · S ×2, A ×2".
    enum Extra { case place, total }

    static func detail(of round: TicketRound, adding extra: Extra) -> Text? {
        let entry = round.entry
        var parts: [Text] = []
        if !entry.round.isEmpty {
            parts.append(Text(verbatim: LotteryRound.label(of: entry.round)))
        }
        if entry.isWon {
            if let choice = entry.wonChoice {
                parts.append(entry.isFirstCome ? LotteryText.won(choice) : Text("Won \(LotteryText.won(choice))"))
            }
            let todo = TicketTodo(event: round.event, entry: entry, cost: round.cost)
            switch extra {
            case .place: if let place = todo.place { parts.append(Text(verbatim: place)) }
            case .total: if let total = todo.total { parts.append(Text(verbatim: total.formatted)) }
            }
        } else {
            if entry.isLottery, entry.applications > 0 {
                parts.append(Text("^[\(entry.applications) entry](inflect: true)"))
            }
            let seats = entry.choices.map { choice in
                let quantity = Text(verbatim: "×\(choice.quantity)")
                return SeatClass.badge(of: choice.seatClass).map { Text("\($0) \(quantity)") } ?? quantity
            }
            if let seats = joined(seats, by: .comma) { parts.append(seats) }
        }
        return joined(parts, by: .dot)
    }

    /// The way a round came, for a done row: "Applied · Won Nov 2 · Paid
    /// Nov 5 · Issued Nov 24", "Applied · Lost Nov 20", "Bought · Paid
    /// Oct 1".
    static func trail(of round: TicketRound, on clock: TimeDisplay) -> Text {
        let entry = round.entry
        let zone = clock == .local ? TimeZone.current : round.event.timeZone
        func short(_ date: Date) -> String { date.formatted(.gregorian(in: zone).month(.abbreviated).day()) }
        let day = entry.day.map(LotteryText.short)
        var parts = [entry.isFirstCome ? Text("Bought") : Text("Applied")]
        if entry.isFirstCome, !entry.isWon {
            // A sale planned that came to nothing, or was never said of.
            let opened = entry.opens.map { LotteryText.short($0.day) }
            parts = [entry.outcome == .lost ? opened.map { Text("No Tickets \($0)") } ?? Text("No Tickets")
                     : Text("No Result")]
        } else if !entry.isFirstCome {
            switch entry.outcome {
            case .won: parts.append(day.map { Text("Won \($0)") } ?? Text("Won"))
            case .lost: parts.append(day.map { Text("Lost \($0)") } ?? Text("Lost"))
            case .pending: parts.append(Text("No Result"))
            }
        }
        if entry.isWon, let payment = entry.payment {
            if payment.missed == true {
                parts.append(Text("Not paid by \(LotteryText.short(payment.day))"))
            } else if let paid = payment.done {
                parts.append(Text("Paid \(short(paid))"))
            }
        }
        if entry.isWon, let pickup = entry.pickup, pickup.missed != true, let issued = pickup.done {
            parts.append(Text("Issued \(short(issued))"))
        }
        return joined(parts, by: .dot) ?? Text(verbatim: "")
    }

    /// A done row's line over the title: how it ended and when — "Issued ·
    /// Nov 24", "Lost · Nov 20".
    static func finished(_ round: TicketRound, on clock: TimeDisplay) -> Text {
        let zone = clock == .local ? TimeZone.current : round.event.timeZone
        let date: String? = switch round.stage {
        case .paid, .issued, .notPaid:
            round.todo?.finished.map { $0.formatted(.gregorian(in: zone).month(.abbreviated).day()) }
        default:
            round.entry.answerDay.map(LotteryText.short)
        }
        let name = doneName(of: round)
        return date.map { Text("\(name) · \($0)") } ?? name
    }

    /// How a round done with ended.
    static func doneName(of round: TicketRound) -> Text {
        switch round.stage {
        case .issued: TicketTodoText.name(of: .issued)
        case .paid: TicketTodoText.name(of: .paid)
        case .notPaid: TicketTodoText.name(of: .notPaid)
        case .lost: LotteryText.result(.lost, firstCome: round.entry.isFirstCome)
        case .noResult: Text("No Result")
        default: LotteryText.result(.won(nil), firstCome: round.entry.isFirstCome)
        }
    }

    /// A done row's mark: a tick for a ticket had, a cross for one lost or
    /// not paid for, a dash for no result.
    static func symbol(of round: TicketRound) -> String {
        switch round.stage {
        case .notPaid, .lost: "xmark"
        case .noResult: "minus"
        default: "checkmark"
        }
    }

    /// A step's name under the bar: what was done, once it is — and for the
    /// one the round stands on, what it waits on, since "Paid" over a Mark as
    /// Paid button said the opposite.
    static func name(of step: TicketRound.Step) -> Text {
        switch (step.name, step.status) {
        case (.applied, _): Text("Applied")
        case (.bought, .now): Text("On Sale")
        case (.bought, _): Text("Bought")
        case (.results, _): Text("Results")
        case (.won, _): Text("Won")
        case (.paid, .now): Text("Awaiting Payment")
        case (.paid, _): Text("Paid")
        case (.issued, .now): Text("Awaiting Pickup")
        case (.issued, _): Text("Issued")
        }
    }

    private enum Separator { case dot, comma }

    private static func joined(_ parts: [Text], by separator: Separator) -> Text? {
        guard var line = parts.first else { return nil }
        for part in parts.dropFirst() {
            line = switch separator {
            case .dot: Text("\(line) · \(part)")
            case .comma: Text("\(line), \(part)")
            }
        }
        return line
    }
}

// MARK: - Taking a mark back

/// A result just given or a step just marked, for as long as the pill that
/// takes it back stands.
struct TicketTodoUndo: Identifiable, Equatable {
    let id = UUID()
    let event: Event
    /// The round before the mark and after it: taking it back puts back only
    /// the marks it changed, on the round as it then stands
    /// (``LotteryEntry/takeBack(marksFrom:to:)``), so nothing written
    /// meanwhile goes with it — not a deadline or an amount changed on
    /// another device, nor the round taken out.
    let before: LotteryEntry
    let after: LotteryEntry
    /// What was marked.
    let mark: Mark
    /// How many reminders it stopped.
    let stopped: Int

    nonisolated enum Mark: Hashable, Sendable {
        case won, lost, paid, issued, notPaid

        /// The mark that left a to-do at `state`.
        init(leaving state: TicketTodo.State) {
            self = switch state {
            case .issued: .issued
            case .notPaid: .notPaid
            case .awaitingPayment, .paid, .awaitingPickup: .paid
            }
        }
    }

    static func == (lhs: TicketTodoUndo, rhs: TicketTodoUndo) -> Bool { lhs.id == rhs.id }
}

extension EventStore {
    /// Marks the step `todo` is waiting on as reached, and answers how to
    /// take that back — nil where there was nothing to mark.
    @discardableResult
    func advance(_ todo: TicketTodo) -> TicketTodoUndo? {
        write(todo) { $0.advanced(in: $1) }
    }

    /// Marks `todo`'s payment as not made in time.
    @discardableResult
    func giveUp(_ todo: TicketTodo) -> TicketTodoUndo? {
        write(todo) { $0.givenUp(in: $1) }
    }

    /// Writes the payment of a round won with none as made by card at the
    /// win (``LotteryEntry/paidByCard(at:in:)``), over the record as it
    /// stands, and answers how to take that back — nil where the round has a
    /// payment written by now, or is no longer won.
    @discardableResult
    func payByCard(_ round: TicketRound) -> TicketTodoUndo? {
        let before = tracking(for: round.event)
        guard let was = before.draws.first(where: { $0.id == round.entry.id }),
              let paid = was.paidByCard(in: round.event.timeZone)
        else { return nil }
        setTracking(before.updatingLottery(was.id) { $0 = paid }, for: round.event)
        return TicketTodoUndo(event: round.event, before: was, after: paid, mark: .paid, stopped: 0)
    }

    /// Takes `todo`'s last step back.
    func stepBack(_ todo: TicketTodo) {
        write(todo) { $0.steppedBack(in: $1) }
    }

    /// Takes a done round's last step back, a step at a time: issued to paid,
    /// paid or not paid to awaiting payment, lost to waiting on its result.
    func stepBack(_ round: TicketRound) {
        if round.stage == .lost {
            let before = tracking(for: round.event)
            let after = before.givingResult(.pending, toLottery: round.entry.id)
            if after != before { setTracking(after, for: round.event) }
        } else if let todo = round.todo {
            stepBack(todo)
        }
    }

    /// Gives the round `id` of `event` a result from a list, over the record
    /// as it stands, and answers how to take that back — nil where nothing
    /// changed.
    @discardableResult
    func give(_ result: LotteryResult, toRound id: LotteryEntry.ID, of event: Event) -> TicketTodoUndo? {
        let before = tracking(for: event)
        let after = before.givingResult(result, toLottery: id)
        guard after != before,
              let was = before.draws.first(where: { $0.id == id }),
              let given = after.draws.first(where: { $0.id == id })
        else { return nil }
        setTracking(after, for: event)
        return TicketTodoUndo(event: event, before: was, after: given, mark: result == .lost ? .lost : .won, stopped: 0)
    }

    /// Takes a mark back, over the record as it now stands — and where it
    /// was a result, the ticket's class settled again, as giving it settled
    /// it (``Tracking/givingResult(_:toLottery:)``).
    func take(back undo: TicketTodoUndo) {
        let record = tracking(for: undo.event)
        var restored = record.updatingLottery(undo.before.id) { $0.takeBack(marksFrom: undo.after, to: undo.before) }
        if undo.before.result != undo.after.result { restored.settleSeatClass(since: record) }
        guard restored != record else { return }
        setTracking(restored, for: undo.event)
    }

    /// Over the record as it stands, and the to-do as it stands in it: the
    /// one handed over may have been drawn a moment ago.
    @discardableResult
    private func write(_ todo: TicketTodo, _ change: (TicketTodo, Tracking) -> Tracking) -> TicketTodoUndo? {
        let before = tracking(for: todo.event)
        guard let standing = TicketTodoList.todos(for: todo.event, tracking: before).first(where: { $0.id == todo.id })
        else { return nil }
        let after = change(standing, before)
        guard after != before,
              let markedRound = after.draws.first(where: { $0.id == standing.entry.id })
        else { return nil }
        setTracking(after, for: todo.event)
        let moved = TicketTodoList.todos(for: todo.event, tracking: after).first { $0.id == todo.id }
        return TicketTodoUndo(event: todo.event, before: standing.entry, after: markedRound,
                              mark: TicketTodoUndo.Mark(leaving: moved?.state ?? standing.state),
                              stopped: max(0, (moved?.stoppedReminders ?? 0) - standing.stoppedReminders))
    }
}

extension View {
    /// Stands the pill that takes `undo` back over the foot of this screen
    /// for as long as there is one, on a screen with nothing else there: Me,
    /// and an event's page. Outside the screen's ``refreshNotices(aboveBar:showing:)``,
    /// so a notice stands above it.
    func undoPill(_ undo: Binding<TicketTodoUndo?>) -> some View {
        safeAreaInset(edge: .bottom) {
            if let mark = undo.wrappedValue {
                TicketTodoUndoPill(undo: mark) { undo.wrappedValue = nil }
                    .padding(.bottom, 8)
            }
        }
    }
}

/// The pill for a result just given or a step just marked (``UndoPill``).
struct TicketTodoUndoPill: View {
    @Environment(EventStore.self) private var store

    let undo: TicketTodoUndo
    let dismiss: () -> Void

    var body: some View {
        UndoPill(id: undo.id, symbol: isLetGo ? "xmark" : "checkmark",
                 tint: isLetGo ? .secondary : .trackAttended, words: words,
                 takeBack: { store.take(back: undo) }, dismiss: dismiss)
    }

    /// Whether the mark let the ticket go rather than got it.
    private var isLetGo: Bool { undo.mark == .lost || undo.mark == .notPaid }

    private var words: Text {
        let marked: Text = switch undo.mark {
        case .won: Text("Marked as won")
        case .lost: Text("Marked as lost")
        case .paid: Text("Marked as paid")
        case .issued: Text("Marked as issued")
        case .notPaid: Text("Marked as not paid")
        }
        guard undo.stopped > 0 else { return marked }
        return Text("\(marked) · \(Text("^[\(undo.stopped) reminder](inflect: true) stopped"))")
    }
}

// MARK: - The words

/// How a to-do is named, tinted and timed, wherever one is drawn.
enum TicketTodoText {
    static func symbol(of kind: TicketTodo.Kind) -> String {
        switch kind {
        case .pay: "yensign"
        case .pickUp: "ticket"
        }
    }

    /// Amber to pay, green to pick up: the colours the app already gives a
    /// ticket and having been.
    static func tint(of kind: TicketTodo.Kind) -> Color {
        switch kind {
        case .pay: .trackTicket
        case .pickUp: .trackAttended
        }
    }

    /// A chip's word: what there is to do.
    static func chip(_ kind: TicketTodo.Kind) -> LocalizedStringKey {
        switch kind {
        case .pay: "Pay"
        case .pickUp: "Pick Up"
        }
    }

    /// A card's badge, and its sheet's title: what it is about.
    static func name(of kind: TicketTodo.Kind) -> LocalizedStringKey {
        switch kind {
        case .pay: "Payment"
        case .pickUp: "Ticket Pickup"
        }
    }

    static func name(of state: TicketTodo.State) -> Text {
        switch state {
        case .awaitingPayment: Text("Awaiting Payment")
        case .paid: Text("Paid")
        case .awaitingPickup: Text("Awaiting Pickup")
        case .issued: Text("Issued")
        case .notPaid: Text("Not Paid")
        }
    }

    /// One done with, and when: "Paid · Nov 5".
    static func done(_ todo: TicketTodo, on clock: TimeDisplay) -> Text {
        let name = name(of: todo.state)
        guard let finished = todo.finished else { return name }
        let zone = clock == .local ? TimeZone.current : todo.event.timeZone
        return Text("\(name) · \(finished.formatted(.gregorian(in: zone).month(.abbreviated).day()))")
    }

    /// What its button does, or nil once there is nothing left to mark.
    static func action(of todo: TicketTodo) -> Text? {
        switch todo.state {
        case .awaitingPayment: Text("Mark as Paid")
        case .paid where todo.pickup != nil: Text("Mark as Issued")
        case .awaitingPickup: Text("Mark as Issued")
        default: nil
        }
    }

    /// The same in as few words as a row of the Me card has room for.
    static func shortAction(of todo: TicketTodo) -> Text? {
        switch todo.state {
        case .awaitingPayment: Text("Mark Paid")
        case .paid where todo.pickup != nil: Text("Mark Issued")
        case .awaitingPickup: Text("Mark Issued")
        default: nil
        }
    }

    /// How far ahead of `stage` its notification comes, as Settings says —
    /// nil where none will (``TicketStageAlert/lead(of:paymentLead:)``).
    @MainActor
    static func lead(of stage: TicketStage) -> Int? {
        let reminders = LotteryReminders.shared
        guard reminders.isEnabled else { return nil }
        return TicketStageAlert.lead(of: stage, paymentLead: reminders.deadlineLead)
    }

    /// The Me card's line over the title: "Pay ¥17,600", "Pick Up · Paid".
    static func headline(of todo: TicketTodo) -> Text {
        let word = Text(chip(todo.kind))
        switch todo.kind {
        case .pay:
            if let total = todo.total { return Text("\(word) \(total.formatted)") }
        case .pickUp:
            if todo.state == .paid { return Text("\(word) · \(name(of: .paid))") }
        }
        return word
    }

    /// "Fri, Nov 13 · 23:59", or the day alone where no time was written,
    /// on `clock`; without its weekday where there is little room.
    static func moment(_ stage: TicketStage, of todo: TicketTodo, on clock: TimeDisplay,
                       weekday: Bool = true) -> String {
        guard let date = todo.date(of: stage) else { return "" }
        let event = todo.event
        func day(in zone: TimeZone) -> String {
            let style = Date.FormatStyle.gregorian(in: zone).month(.abbreviated).day()
            return date.formatted(weekday ? style.weekday(.abbreviated) : style)
        }
        guard let shown = Self.time(stage, of: todo, on: clock) else {
            // A day alone is the hall's day whatever the clock.
            return day(in: event.timeZone)
        }
        return "\(day(in: clock == .local ? TimeZone.current : event.timeZone)) · \(shown)"
    }

    /// The time `stage` falls at, on `clock` — nil where only its day was
    /// written.
    static func time(_ stage: TicketStage, of todo: TicketTodo, on clock: TimeDisplay) -> String? {
        guard todo.entry[stage]?.minute != nil, let date = todo.date(of: stage) else { return nil }
        var style = Date.FormatStyle(date: .omitted, time: .shortened)
        style.timeZone = clock == .local ? TimeZone.current : todo.event.timeZone
        return date.formatted(style)
    }

    /// "Pay by Fri, Nov 13 · 23:59", on `clock`.
    static func when(_ stage: TicketStage, of todo: TicketTodo, on clock: TimeDisplay,
                     weekday: Bool = true) -> Text {
        let moment = Self.moment(stage, of: todo, on: clock, weekday: weekday)
        return switch stage {
        case .payment: Text("Pay by \(moment)")
        case .pickup: Text("Pickup opens \(moment)")
        }
    }

    /// How far off the step waited on is, in whole days on the hall's
    /// calendar: "2 days left", "In 26 days", "Opens in 8 days".
    static func due(of todo: TicketTodo, at now: Date = .now) -> Text {
        guard let current = todo.current, let day = todo.entry[current]?.day, let due = todo.due
        else { return Text(verbatim: "") }
        let days = day.daysAway(from: now, in: .gregorian(in: todo.event.timeZone))
        if todo.kind == .pickUp {
            if due <= now { return Text("Open now") }
            return days <= 0 ? Text("Opens today") : Text("Opens in ^[\(days) day](inflect: true)")
        }
        if due <= now { return Text("Overdue") }
        if days <= 0 { return Text("Due today") }
        return days <= 7 ? Text("^[\(days) day](inflect: true) left") : Text("^[In \(days) day](inflect: true)")
    }

    /// The same to the hour, for the to-do's own sheet: "2 days, 6 hours
    /// left".
    static func countdown(of todo: TicketTodo, at now: Date = .now) -> Text {
        guard let due = todo.due else { return Text(verbatim: "") }
        guard due > now else { return todo.kind == .pickUp ? Text("Open now") : Text("Overdue") }
        let formatter = DateComponentsFormatter()
        formatter.unitsStyle = .full
        formatter.maximumUnitCount = 2
        formatter.allowedUnits = due.timeIntervalSince(now) < 24 * 3600 ? [.hour, .minute] : [.day, .hour]
        let span = formatter.string(from: now, to: due) ?? ""
        return todo.kind == .pickUp ? Text("Opens in \(span)") : Text("\(span) left")
    }
}

#Preview {
    NavigationStack {
        TicketsView()
    }
    .library(EventStore.preview)
}
