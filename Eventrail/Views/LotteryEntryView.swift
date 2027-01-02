import SwiftUI

/// One round of a sale the reader tried for, on a sheet of its own: which
/// round it was, how many times they applied in it, when it stops taking
/// applications and on which page it takes them, the day — and time — its
/// results come out, what they asked for in order of preference, and how it
/// went.
///
/// **It says what the round is, and ends at its result** (Shawn). Applying is
/// done from outside it: its serial codes are taken in here and put in on a
/// sheet of their own (``SerialCodesView``). And what a win brings — when it is
/// paid by, when its ticket is issued, the seat, the price — is the ticket's.
/// Each opens from the round's lines on the event's sheet
/// (``EventTicketCard``).
///
/// **One page adds any round of a sale** (Shawn), lottery or first come: which
/// it was is asked first, and the rest goes by the answer.
///
/// Those times are wall clocks at the hall, as the
/// play guide prints them, asked on the hall's clock as every time written
/// for an event is (``EventReminderView``).
///
/// **A round is asked once for what its groups share** — the shows, its codes,
/// its days, its page — and then group by group, added and taken out as its
/// choices are (Shawn): DAY1 S席, DAY1 一般席, DAY2 S席, a pass, each with its
/// own count, choices and result (``LotteryGroup``). A round of one
/// group for one event is asked as that alone, with nothing said of groups.
///
/// A first-come round (一般発売, 見切れ席) is asked less: nothing was applied
/// for and nothing is announced — so it asks for the seat, and when it goes
/// on sale. Without that moment it is a seat got, as it always was; with it,
/// a plan, asked how it went once it is on sale (``LotteryEntry/outcome``).
///
/// **What the round cost beside its ticket's price is asked here** and not on
/// Ticket Details (Shawn): what applying in a lottery cost, won or lost, and
/// what a ticket bought second-hand was over its price, shared evenly among
/// the round's shows (``LotteryEntry/extraCost``).
///
/// Answered onto the page's own copy of the round, which its checkmark writes
/// down — over the record as it stands then, and only what was changed here
/// (``Tracking/applying(changesFrom:to:)``). The X leaves the round as it was,
/// and a new one unadded, asking first wherever that throws something away.
/// Deleted from the foot of the page, asked about
/// first: that is written at once.
struct LotteryEntryView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(EventStore.self) private var store
    /// Which day the calendar is open over, if any.
    @State private var pickingDay: PickingDay?
    /// The day the picker shows, held while it is open — see ``dayPicker``.
    @State private var pickedDay = Date.now
    /// The entry as the page has it, every answer given here included.
    @State private var draft: LotteryEntry
    @State private var isConfirmingDiscard = false
    /// The groups a result has been picked for on this page
    /// (``resultKey(_:)``). A new entry opens with none of the result
    /// chips on: it is pending until one is, but nobody said so.
    @State private var givenResults: Set<String> = []
    /// Whether the entry was written down before this page: its results were
    /// given then.
    private let wasWritten: Bool
    /// The groups folded down to their headings: all of them on a round
    /// opened with several, and those a show added brings with it.
    @State private var folded: Set<LotteryGroup.ID>
    /// The classes the reader has typed before, offered as chips after the
    /// three — read once, as the page opens (``EventStore/typedSeatClasses()``).
    @State private var typedClasses: [String] = []
    /// Whether the field for a class the chips do not offer is up, which
    /// choice it is for, and what has been typed in it.
    @State private var isTypingClass = false
    @State private var typingClassOf: ChoicePlace?
    @State private var typedClass = ""
    /// Whether the alert naming a round of the reader's own is up, and whether
    /// it is named among the first-come ones.
    @State private var isAddingRound = false
    @State private var isAddingSale = false
    /// Whether the list of shows the round could also be for is up.
    @State private var isAddingShow = false
    /// Whether this event's own list of rounds is up.
    @State private var isEditingRounds = false
    /// The page the round is applied for or bought on, as typed or pasted, or
    /// read off a QR code — kept on ``draft`` where it is a web page
    /// (``LotteryEntry/link``).
    @State private var page: String
    @State private var isPickingCode = false
    @State private var isScanningCode = false
    @State private var isReadingCode = false
    /// The pages a picture's codes held, where there is more than one to pick
    /// from.
    @State private var foundPages: [URL] = []
    /// The clock a show's day is printed on.
    @AppStorage(TimeDisplay.storageKey) private var timeDisplay = TimeDisplay.venue
    /// The entry as the page opened on it.
    @State private var opened: LotteryEntry
    /// The codes being read in.
    @State private var intake = CodeIntake()

    /// How many of the classes typed before are offered: the ones a reader
    /// goes back to, not every one they ever wrote.
    private static let offeredTypedClasses = 4
    /// The record as it stood when the page opened, which what is changed here
    /// is held against. State rather than a `let`, so a page redrawn with a
    /// record synced in since keeps the one it opened on.
    @State private var original: Tracking
    /// The rounds this event's sale runs (``Tracking/saleOrder``), as Edit
    /// leaves them on this page.
    @State private var saleOrder: [String]
    /// The record waiting on whether the seat and the cost go with the ticket
    /// it no longer holds (``Tracking/leavesSeatOrCostBehind(since:)``).
    @State private var ticketless: Tracking?
    @State private var isConfirmingDelete = false
    /// Whether what a lottery is seldom asked is unfolded
    /// (``moreSection(_:)``): from the start where any of it is written.
    @State private var showsMore: Bool
    /// The event the round is for, whose hall's clock the times are asked on.
    private let event: Event
    /// Opens putting the round's serial codes in as this page closes: whoever
    /// opened it does, since nothing is done about a round from inside its own
    /// page. Nil over the codes themselves, which have nowhere to go on to.
    private let enterCodes: ((LotteryEntry) -> Void)?
    /// The round just saved with codes put down on it that are still to go in,
    /// while it is asked whether to put them in now.
    @State private var leftToEnter: LotteryEntry?

    /// The page for `entry` on `event`: one already in `tracking` — or a draw
    /// of one, as Tickets lists them: the page is the whole round's.
    init(event: Event, tracking: Tracking, entry: LotteryEntry, enterCodes: ((LotteryEntry) -> Void)? = nil) {
        self.init(tracking.round(holding: entry.id) ?? entry, of: event, in: tracking, enterCodes: enterCodes)
    }

    /// The page for a new round on `event`, which the checkmark adds: opened
    /// with nothing chosen, and asking which round it was before anything else.
    init(adding event: Event, tracking: Tracking, enterCodes: ((LotteryEntry) -> Void)? = nil) {
        self.init(LotteryEntry(applications: 0, choices: [LotteryChoice()]), of: event, in: tracking,
                  enterCodes: enterCodes)
    }

    private init(_ entry: LotteryEntry, of event: Event, in tracking: Tracking,
                 enterCodes: ((LotteryEntry) -> Void)?) {
        _draft = State(initialValue: entry)
        wasWritten = tracking.lotteries.contains { $0.id == entry.id }
        _page = State(initialValue: entry.link?.absoluteString ?? "")
        _opened = State(initialValue: entry)
        _folded = State(initialValue: entry.groups.count > 1 ? Set(entry.groups.map(\.id)) : [])
        _original = State(initialValue: tracking)
        _saleOrder = State(initialValue: tracking.saleOrder)
        _showsMore = State(initialValue: entry.opens != nil || entry.link != nil || entry.lotteryCost != nil)
        self.event = event
        self.enterCodes = enterCodes
    }

    /// 18:00, the hour many notices give (18:00頃), as a time added to a
    /// results day opens (Shawn): the reader moves it to what the notice
    /// says.
    private static let usualResultsMinute = 18 * 60

    /// Whether the round is not written down yet.
    private var isNew: Bool {
        !original.lotteries.contains { $0.id == draft.id }
    }

    /// Whether the X would throw away anything given here. A result
    /// picked on a new entry counts, Pending included, though that is what
    /// the entry held already. A new entry left as it opened is let go
    /// without asking: nothing on it would be lost.
    private var hasChanges: Bool {
        draft != opened || saleOrder != original.saleOrder || isPageUnreadable || (isNew && !givenResults.isEmpty)
    }

    /// Whether something is written for the round's page that is no web page.
    private var isPageUnreadable: Bool { hasPageText && draft.link == nil }

    private var hasPageText: Bool { !page.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    /// Makes one change to the page's copy — to the group `part` names, where
    /// what is changed is one group's (``LotteryEntry/change(_:_:)``).
    private func change(_ part: LotteryEntry.DrawnFrom? = nil, _ edit: (inout LotteryEntry) -> Void) {
        draft.change(part, edit)
    }

    /// The record with the round as the page has it, and the ticket's class
    /// read off the rounds won (``Tracking/settleSeatClass(since:)``).
    private func settled(_ change: (inout Tracking) -> Void) -> Tracking {
        var record = original
        record.saleOrder = saleOrder
        change(&record)
        record.settleSeatClass(since: original)
        return record
    }

    /// Writes the round down and puts the page away — asking first where the
    /// ticket went with its result and a seat or a cost is still written for
    /// it.
    private func save() {
        order()
        let record = settled { $0.put(draft, on: event.id) }
        if record.leavesSeatOrCostBehind(since: original) {
            ticketless = record
        } else {
            write(record)
        }
    }

    /// `record` laid over the record as it stands now, and the page put away —
    /// once it is asked, where codes were just put down, whether to put them in.
    private func write(_ record: Tracking) {
        store.setTracking(store.tracking(for: event).applying(changesFrom: original, to: record), for: event)
        askToNotify(about: record)
        if let round = newCodesToEnter {
            leftToEnter = round
        } else {
            dismiss()
        }
    }

    /// The round as it is now written, where this page put codes down on it
    /// that are still to go in while it can be applied for. Not for codes that
    /// were there as it opened: a date put right asks nothing.
    private var newCodesToEnter: LotteryEntry? {
        guard enterCodes != nil, let round = store.tracking(for: event).round(holding: draft.id),
              TicketRound(event: event, entry: round, cost: nil).hasCodesToFillIn else { return nil }
        let before = Set(original.round(holding: draft.id)?.codes.map(\.id) ?? [])
        return round.codeEntries.contains { !$0.isEntered && !before.contains($0.codeID) } ? round : nil
    }

    /// A results day, an opening or a deadline written down is the moment to
    /// ask whether the reader wants to hear about it — see
    /// ``LotteryReminders`` — where `record` says one it didn't before. On the
    /// checkmark rather than as it is picked: a page put
    /// away with its X undoes it.
    private func askToNotify(about record: Tracking) {
        let before = Dictionary(original.draws.map { ($0.id, $0) }) { first, _ in first }
        LotteryReminders.shared.askIfNeeded(for: record.draws.filter { entry in
            before[entry.id].map {
                $0.day != entry.day || $0.minute != entry.minute || $0.deadline != entry.deadline
                    || $0.opens != entry.opens || $0.isWon != entry.isWon
            } ?? true
        }, of: event)
        // And a ticket now held for an event ahead, the moment to ask whether
        // the reader wants to hear when its Live Activity can start.
        if record.hasTicket, !original.hasTicket {
            ActivityReminders.shared.askIfNeeded(for: event, tracking: record)
        }
    }

    /// Puts the groups in order as the page is left, for the round's cards and
    /// its codes: not while it is open, where one given another show would
    /// move from under the finger.
    private func order() {
        change { PassShows.order(&$0, from: event, in: store) }
    }

    var body: some View {
        NavigationStack { page(of: draft) }
            .interactiveDismissDisabled(hasChanges)
            .alert(Text("Enter the codes now?",
                        comment: "Asked as a lottery round is saved with serial codes on it: whether to go on to the page where they are copied out and put in."),
                   isPresented: Binding { leftToEnter != nil } set: { if !$0 { leftToEnter = nil } },
                   presenting: leftToEnter) { round in
                Button("Enter Codes") {
                    enterCodes?(round)
                    dismiss()
                }
                Button("Not Now", role: .cancel) { dismiss() }
            } message: { _ in
                Text("The round is saved. You can also do this later, from its card.",
                     comment: "Under Enter the codes now?")
            }
            .opensFromOutside()
    }

    private func page(of entry: LotteryEntry) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                Apart { roundSection(entry) }
                // Which it was is said first: what else is asked goes by it.
                if !isUnsaid(entry) { answers(entry) }
                if !isNew { Apart { deleteButton(entry) } }
            }
            .padding(.horizontal, 16)
            .padding(.top, 4)
            .padding(.bottom, 40)
        }
        .scrollDismissesKeyboard(.interactively)
        .onAppear {
            if typedClasses.isEmpty {
                typedClasses = Array(store.typedSeatClasses().prefix(Self.offeredTypedClasses))
            }
        }
        // Read as an order's page is, so one pasted with the words around it
        // is found among them.
        .onChange(of: page) { _, page in
            change { $0.link = QRCodeLink.link(typed: page) }
        }
        .readsQRCodes(isPicking: $isPickingCode, isScanning: $isScanningCode, isReading: $isReadingCode,
                      prompt: "Point the camera at the page's QR code.",
                      nothingFound: "Try again with a picture that shows the page's QR code clearly.") { links in
            if links.count > 1 { foundPages = links } else { page = links.first?.absoluteString ?? page }
        }
        .addingSaleRound(isPresented: $isAddingRound, isFirstCome: isAddingSale) { round in
            change { $0.choose(round) }
            // A round named here is one this event's sale runs.
            if !saleOrder.isEmpty, !saleOrder.contains(round.name) { saleOrder.append(round.name) }
        }
        .sheet(isPresented: $isEditingRounds) {
            EventRoundsView(saleOrder: $saleOrder)
                .macSheetSize(.form)
        }
        .sheet(isPresented: $isAddingShow) {
            PassShowPicker(event: event, excluding: Set(entry.shows)) { show in
                // A Following date, held so the checkmark can add it
                // to the library (``EventStore/setTracking(_:for:)``).
                store.remember([show])
                addShow(show)
            }
            .macSheetSize(.form)
        }
        .addsCodes($intake, to: entry, of: event) { change(nil, $0) }
        .alert("Seat Type", isPresented: $isTypingClass) {
            TextField("Seat Type", text: $typedClass, prompt: Text(verbatim: "SS席"))
            Button("Cancel", role: .cancel) {}
            Button("Done") {
                let seatClass = SeatClass.typed(typedClass)
                if let choice = typingClassOf, !seatClass.isEmpty { setClass(seatClass, of: choice) }
            }
        } message: {
            Text("As the ticket prints it, such as SS席 or 注釈付き指定席.")
        }
        .navigationTitle(title(of: entry))
        .navigationBarTitleDisplayMode(.inline)
        .padNavigationBarOnMac()
        .toolbar {
            // Plain beside the checkmark's blue: the X writes nothing.
            ToolbarItem(placement: .cancellationAction) {
                Button("Cancel", systemImage: "xmark") {
                    if hasChanges { isConfirmingDiscard = true } else { dismiss() }
                }
                .tint(.primary)
                // Not while something stands over the page, which takes the
                // key.
                .keyboardShortcut(isCovered ? nil : .cancelAction)
                // Asked from the button, so the dialog points at what opened it.
                .confirmationDialog(!isNew ? Text("Discard your changes?") : entry.isFirstCome
                                        ? Text("Discard this ticket?") : Text("Discard this entry?"),
                                    isPresented: $isConfirmingDiscard,
                                    titleVisibility: .visible) {
                    Button(role: .destructive) {
                        dismiss()
                    } label: {
                        !isNew ? Text("Discard Changes") : entry.isFirstCome
                            ? Text("Discard Ticket") : Text("Discard Entry")
                    }
                    Button("Keep Editing", role: .cancel) {}
                } message: {
                    switch (isNew, entry.isFirstCome) {
                    case (true, false): Text("This new entry will not be added.")
                    case (true, true): Text("This new ticket will not be added.")
                    case (false, false): Text("Your changes to this entry will not be saved.")
                    case (false, true): Text("Your changes to this ticket will not be saved.")
                    }
                }
            }
            ToolbarItem(placement: .confirmationAction) {
                Button(role: .confirm, action: save)
                    .tint(.solidTint)
                    .disabled(isPageUnreadable || isNew && isUnsaid(entry))
                    .confirmationDialog("Clear the seat and cost too?",
                                        isPresented: Binding { ticketless != nil } set: { if !$0 { ticketless = nil } },
                                        titleVisibility: .visible, presenting: ticketless) { record in
                        Button("Clear Seat and Cost", role: .destructive) { write(record.clearingSeatAndCost) }
                        Button("Keep Them") { write(record) }
                        Button("Keep Editing", role: .cancel) {}
                    } message: { _ in
                        Text("You no longer have a ticket for this event, so its seat and cost will not be shown.")
                    }
            }
        }
    }

    /// What is asked of the round once it is known which it was — of a
    /// lottery, what was applied for before its days, and its result last.
    @ViewBuilder
    private func answers(_ entry: LotteryEntry) -> some View {
        Apart { showsSection(entry) }
        if entry.isFirstCome {
            Apart { momentSection(.onSale, of: entry) }
            if asksPage(entry) { Apart { pageSection(entry) } }
        } else {
            Apart { applicationsSection(entry) }
            if entry.groups.isEmpty { Apart { choicesSection(entry) } }
            Apart { codesSection(entry) }
            Apart { momentSection(.deadline, of: entry) }
            Apart { momentSection(.results, of: entry) }
            Apart { moreSection(entry) }
        }
        if entry.isResale { Apart { costSection(entry) } }
        if entry.groups.isEmpty {
            if entry.isFirstCome {
                drawSections(entry)
            } else {
                Apart { resultSection(entry) }
                // Seats got first come are one round's however many kinds
                // there are.
                Apart { addGroupButton }
            }
        } else {
            Apart { groupsSection(entry) }
        }
    }

    /// What a lottery is seldom asked — when it opens, the page it is applied
    /// for on and what applying cost — folded behind one line that names
    /// them. Not to be folded away over a page that is no link, which keeps
    /// the checkmark off.
    private func moreSection(_ entry: LotteryEntry) -> some View {
        let isOpen = showsMore || isPageUnreadable
        return VStack(alignment: .leading, spacing: 24) {
            Button {
                guard !isPageUnreadable else { return }
                withAnimation(.snappy) { showsMore = !isOpen }
            } label: {
                HStack(spacing: 8) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("More")
                            .scalingFont(size: 16, weight: .bold)
                        if !isOpen {
                            moreNames(entry)
                                .scalingFont(size: 13)
                                .foregroundStyle(.secondary)
                                .multilineTextAlignment(.leading)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    Image(systemName: "chevron.right")
                        .scalingFont(size: 12, weight: .bold)
                        .foregroundStyle(.tertiary)
                        .rotationEffect(.degrees(isOpen ? 90 : 0))
                }
                .frame(minHeight: 44)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityValue(isOpen ? Text("Expanded") : Text("Collapsed"))
            if isOpen {
                Apart { momentSection(.opens, of: entry) }
                if asksPage(entry) { Apart { pageSection(entry) } }
                Apart { costSection(entry) }
            }
        }
    }

    private func moreNames(_ entry: LotteryEntry) -> Text {
        let ends = Text("\(Text("Applications Open")) · \(Text("Lottery Cost"))")
        guard asksPage(entry) else { return ends }
        return Text("\(Text("\(Text("Applications Open")) · \(Text("Application Page"))")) · \(Text("Lottery Cost"))")
    }

    /// Whether which round it was is still to be said: of a new one, or of a
    /// ticket held with nothing said of how.
    private func isUnsaid(_ entry: LotteryEntry) -> Bool {
        isNew ? entry.round.isEmpty : entry.isBareTicket
    }

    private func title(of entry: LotteryEntry) -> Text {
        if isUnsaid(entry) { return isNew ? Text("Add Lottery or Ticket") : Text("Ticket Source") }
        return entry.isFirstCome ? Text("Ticket Purchase") : Text("Lottery Entry")
    }

    /// Whether a page or a picker of this page's own stands over it.
    private var isCovered: Bool {
        isAddingShow || isEditingRounds || isPickingCode || isScanningCode
            || intake.isPicking || intake.source != nil || pickingDay != nil
    }

    // MARK: - Deleting

    /// Takes the round out, asked about first since it is written at once —
    /// and, for one of several shows, since it goes from each of them. Where
    /// the ticket goes with it and a seat or a cost is still written, the same
    /// question asks after those.
    private func deleteButton(_ entry: LotteryEntry) -> some View {
        let record = settled { record in record.lotteries.removeAll { $0.id == entry.id } }
        return Button(role: .destructive) {
            isConfirmingDelete = true
        } label: {
            Label { deleteLabel(entry) } icon: { Image(systemName: "trash") }
                .scalingFont(size: 15, weight: .semibold)
                .frame(maxWidth: .infinity)
                .frame(minHeight: 34)
        }
        .buttonStyle(.bordered)
        .tint(.red)
        .confirmationDialog(entry.isPass ? Text("Delete this pass?") : isLottery(entry)
                                ? Text("Delete this round?") : Text("Delete this ticket?"),
                            isPresented: $isConfirmingDelete, titleVisibility: .visible) {
            if record.leavesSeatOrCostBehind(since: original) {
                Button("Delete with Seat and Cost", role: .destructive) { write(record.clearingSeatAndCost) }
                Button("Delete, Keep Seat and Cost", role: .destructive) { write(record) }
            } else {
                Button(role: .destructive) { write(record) } label: { deleteLabel(entry) }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            if entry.spansShows {
                Text("It will also be deleted from \(otherShows(of: entry)).")
            } else {
                Text("Everything you wrote on this page goes with it.")
            }
        }
    }

    private func deleteLabel(_ entry: LotteryEntry) -> Text {
        entry.isPass ? Text("Delete Pass") : isLottery(entry) ? Text("Delete Round") : Text("Delete Ticket")
    }

    /// Whether the page is a lottery's rather than a ticket's — bought, or
    /// held with nothing said of how.
    private func isLottery(_ entry: LotteryEntry) -> Bool { !entry.isFirstCome && !isUnsaid(entry) }

    /// The shows the round is for besides this one, as its page names them.
    private func otherShows(of round: LotteryEntry) -> String {
        let shows = PassShows.events(of: round, from: event, in: store)
        return zip(shows, PassShows.names(of: shows)).filter { $0.0.id != event.id }.map(\.1)
            .joined(separator: " + ")
    }

    // MARK: - Groups

    /// What was applied for, group by group: a block each, folding down to its
    /// heading, and a way to add the next (``LotteryGroup``).
    private func groupsSection(_ entry: LotteryEntry) -> some View {
        let shows = entry.groups.map(\.show)
        return TicketForm.section("Lottery Groups") {
            ForEach(Array(zip(PassShows.groups(of: entry, from: event, in: store), entry.everyDraw)), id: \.0.id) { group, draw in
                Apart { groupBlock(group, draw, of: entry) }
            }
            if !entry.isFirstCome, Set(shows).count < shows.count {
                Text("Of the groups for one show, only one can win.")
                    .scalingFont(size: 13)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 4)
            }
            addGroupButton
        }
    }

    private var addGroupButton: some View {
        TicketForm.addButton("Add Lottery Group") {
            withAnimation(.snappy) {
                change { $0.addGroup(on: event.id) }
            }
        }
    }

    private func groupBlock(_ group: PassShows.Group, _ draw: LotteryEntry, of entry: LotteryEntry) -> some View {
        let isFolded = folded.contains(group.id)
        return VStack(alignment: .leading, spacing: 20) {
            groupHeader(group, draw, isFolded: isFolded, isOnly: entry.groups.count == 1)
            if !isFolded {
                if entry.spansShows { Apart { showChips(group, draw, of: entry) } }
                drawSections(draw)
            }
        }
        .padding(14)
        .overlay {
            RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(.quaternary, lineWidth: 1)
        }
    }

    /// "DAY1 S席/一般席", how it went, and the button that takes it out where
    /// there is another to keep. A tap folds the group, or opens it.
    private func groupHeader(_ group: PassShows.Group, _ draw: LotteryEntry, isFolded: Bool, isOnly: Bool) -> some View {
        HStack(spacing: 8) {
            Button {
                withAnimation(.snappy) {
                    if isFolded { folded.remove(group.id) } else { folded.insert(group.id) }
                }
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "chevron.right")
                        .scalingFont(size: 11, weight: .bold)
                        .foregroundStyle(.tertiary)
                        .rotationEffect(.degrees(isFolded ? 0 : 90))
                    Text(verbatim: group.name)
                        .scalingFont(size: 16.5, weight: .bold)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    if isResultGiven(for: draw) {
                        LotteryResultPill(entry: draw, isEventAhead: event.isUpcoming)
                    }
                }
                .frame(minHeight: 30)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityValue(isFolded ? Text("Collapsed") : Text("Expanded"))
            .accessibilityAddTraits(.isHeader)
            if !isOnly {
                removeButton(Text("Remove \(group.name)")) {
                    withAnimation(.snappy) { removeGroup(group.id) }
                }
            }
        }
    }

    /// What the group is for: one of the round's shows, or a pass for all of
    /// them.
    private func showChips(_ group: PassShows.Group, _ draw: LotteryEntry, of entry: LotteryEntry) -> some View {
        FlowLayout(spacing: 8) {
            ForEach(PassShows.targets(of: entry, from: event, in: store)) { target in
                TicketForm.chip(isOn: draw.part?.show == target.id) {
                    withAnimation(.snappy) {
                        change { $0.setShow(target.id, of: group.id) }
                    }
                } label: {
                    Text(verbatim: target.name)
                }
            }
        }
        .sensoryFeedback(.selection, trigger: draw.part?.show)
    }

    /// Takes a group out. One left of a round of one event is the round
    /// itself, and so is a result picked for it.
    private func removeGroup(_ id: LotteryGroup.ID) {
        let left = draft.groups.map(\.id).filter { $0 != id }
        change { $0.removeGroup(id) }
        guard draft.groups.isEmpty, let only = left.first else { return }
        givenResults = givenResults.contains(only) ? [event.id] : []
    }

    /// Adds a show, its groups folded: they are the first one's again.
    private func addShow(_ show: Event) {
        let held = Set(draft.groups.map(\.id)).union([event.id])
        change {
            $0.addShow(show.id, besides: event.id)
            PassShows.order(&$0, from: event, in: store)
        }
        folded.formUnion(draft.groups.map(\.id).filter { !held.contains($0) })
    }

    /// What is asked of each group of the round — or of the round, where it is
    /// one: the choices, and how it went.
    @ViewBuilder
    private func drawSections(_ draw: LotteryEntry) -> some View {
        Apart { choicesSection(draw) }
        // A first-come round is got by being written down, so it has no
        // result to ask — unless it is a plan, with the moment it goes on
        // sale written.
        if !draw.isFirstCome {
            Apart { resultSection(draw) }
        } else if draw.opens != nil {
            Apart { saleResultSection(draw) }
        }
    }

    // MARK: - Round

    /// Which round it was: the rounds this event's sale runs, in its order —
    /// as Manage Rounds sets them for this event alone (``EventRoundsView``,
    /// ``Tracking/saleOrder``), else as Settings › Ticket Rounds keeps them
    /// (``EventStore/saleRounds``) — the ones drawn and the ones sold first
    /// come each under their own name, since the rest of the page goes by which
    /// it is. After each, Other… for one of the reader's own not named yet, kept
    /// in that list as it is named (``SaleRound``). A round the list no longer
    /// holds stays offered on the entry written in it. One is always the answer
    /// once given, so a chip tapped again stays on.
    private func roundSection(_ entry: LotteryEntry) -> some View {
        var rounds = Tracking(saleOrder: saleOrder).saleRounds(from: store.saleRounds)
        if !entry.round.isEmpty, !rounds.contains(where: { $0.name == entry.round }) {
            rounds.append(SaleRound(name: entry.round, isFirstCome: entry.isFirstCome))
        }
        return TicketForm.section(entry.isBareTicket && !isNew ? "How You Got It" : "Round") {
            Button { isEditingRounds = true } label: {
                Text("Manage Rounds", comment: "Beside Round on a round's page: opens the list of rounds this event's sale runs, to add to, put in order or take from.")
                    .scalingFont(size: 14, weight: .semibold)
                    .foregroundStyle(Color.brandTint)
                    .widerTapArea()
            }
            .buttonStyle(.plain)
        } content: {
            VStack(alignment: .leading, spacing: 14) {
                roundChips(rounds.filter { !$0.isFirstCome }, "Lottery", isSale: false, in: entry)
                roundChips(rounds.filter(\.isFirstCome), "First Come", isSale: true, in: entry)
            }
            .sensoryFeedback(.selection, trigger: entry.round)
            if isUnsaid(entry) {
                Group {
                    if isNew {
                        Text("Pick the lottery you apply for, or the sale you buy in.")
                    } else {
                        Text("Pick the lottery you won, or the sale you bought it in.")
                    }
                }
                .scalingFont(size: 13)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 4)
            }
        }
    }

    private func roundChips(_ rounds: [SaleRound], _ kind: LocalizedStringKey, isSale: Bool,
                            in entry: LotteryEntry) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(kind)
                .scalingFont(size: 13, weight: .medium)
                .foregroundStyle(.secondary)
                .padding(.horizontal, 4)
            FlowLayout(spacing: 8) {
                ForEach(rounds) { round in
                    TicketForm.chip(isOn: entry.round == round.name) {
                        // One the list no longer holds keeps the rule it
                        // was written with.
                        guard entry.round != round.name else { return }
                        change { $0.choose(round) }
                    } label: {
                        Text(verbatim: round.label)
                    }
                }
                TicketForm.chip(isOn: false) {
                    isAddingSale = isSale
                    isAddingRound = true
                } label: {
                    Text("Other…")
                }
            }
        }
    }

    // MARK: - Shows

    /// The events the round is for: this one, and the others it was applied
    /// for with (``LotteryEntry/shows``), each added from the shows near this
    /// one in My Events or Following, and taken out again here. This one
    /// stays: the page is its. A second show makes no pass: which of them each
    /// group is for, or a pass, is the group's to say
    /// (``showChips(_:_:of:)``).
    private func showsSection(_ entry: LotteryEntry) -> some View {
        let shows = PassShows.events(of: entry, from: event, in: store)
        let names = shows.count > 1 ? PassShows.names(of: shows) : shows.map(\.title)
        return TicketForm.section("Shows") {
            VStack(spacing: 0) {
                ForEach(Array(zip(shows, names).enumerated()), id: \.element.0.id) { index, item in
                    showRow(item.0, name: item.1, in: entry)
                        .overlay(alignment: .top) {
                            if index > 0 {
                                Rectangle().fill(.quaternary).frame(height: 0.5).padding(.leading, 44)
                            }
                        }
                }
            }
            .background(TicketForm.fieldFill, in: TicketForm.fieldShape)
            TicketForm.addButton("Add Show") { isAddingShow = true }
        }
    }

    private func showRow(_ show: Event, name: String, in entry: LotteryEntry) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "ticket")
                .scalingFont(size: 15)
                .foregroundStyle(.tertiary)
                .frame(width: 20)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                // Whole enough to tell one night from the next by.
                Text(verbatim: name)
                    .scalingFont(size: 16, weight: .medium)
                    .lineLimit(2)
                Text(verbatim: "\(show.shown(on: timeDisplay).dayLine) · \(show.venue)")
                    .scalingFont(size: 12.5)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .combine)
            if show.id != event.id {
                Button {
                    withAnimation(.snappy) {
                        change { $0.setShows($0.shows.filter { $0 != show.id }) }
                    }
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .scalingFont(size: 18)
                        .foregroundStyle(.tertiary)
                        .widerTapArea()
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text("Remove \(name)"))
            }
        }
        .padding(.leading, 14)
        .padding(.trailing, 12)
        .padding(.vertical, 10)
        .frame(minHeight: 46)
    }

    // MARK: - Applications

    /// How many times the reader applied in this round, the same for every
    /// group of it, so asked once of the round (Shawn) — one for each 申込券
    /// or serial code put in, which the codes written under it say as they are
    /// added (``codesSection(_:)``). Stepped, since it is usually one or two, but a
    /// field too, for the reader who bought a box of singles. Empty — as a new
    /// entry opens, or emptied, or stepped down off one — it is saved as one
    /// (``Tracking/put(_:on:)``).
    private func applicationsSection(_ entry: LotteryEntry) -> some View {
        let count = Binding(
            get: { entry.applications },
            set: { count in change { $0.applications = count } }
        )
        return TicketForm.section("Entries") {
            // The stepper sits nearer the field's edge than the text does, so
            // it reads as a control inside the field rather than a second one.
            TicketForm.field(symbol: "square.stack", trailingInset: 6) {
                TextField("Entries", value: Binding<Int?>(
                    get: { count.wrappedValue == 0 ? nil : count.wrappedValue },
                    set: { count.wrappedValue = $0 ?? 0 }
                ), format: .entries, prompt: Text(verbatim: "—"))
                .keyboardType(.numberPad)
                .monospacedDigit()
                TicketForm.stepper(count, in: 0...LotteryEntry.mostApplications,
                                   fewer: Text("Fewer entries"), more: Text("More entries"))
            }
        }
    }

    // MARK: - Serial codes

    /// The codes the round is applied for with, taken in here: off photos of
    /// the slips, or pasted, both through Add Codes (``AddCodesView``). They
    /// say how many entries there are, over them. Asked of a round over and
    /// done with too, whose slips may turn up later (Shawn).
    ///
    /// **Not put in from here** (Shawn): that is done from the event's sheet,
    /// once the round is written (``SerialCodesView``).
    private func codesSection(_ entry: LotteryEntry) -> some View {
        TicketForm.section("Serial Codes") {
            if !entry.codes.isEmpty {
                CodesText.count(of: entry)
                    .scalingFont(size: 13, weight: .medium)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
        } content: {
            if !entry.codes.isEmpty { codesPanel(entry) }
            HStack(spacing: 8) {
                CodePhotosMenu(intake: $intake) {
                    HStack(spacing: 7) {
                        Image(systemName: "camera")
                            .accessibilityHidden(true)
                        Text("Scan or Choose Photos")
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                    }
                    .frame(maxWidth: .infinity)
                    .modifier(CodesButtonLook())
                }
                Button { intake.paste() } label: {
                    Text("Paste")
                        .padding(.horizontal, 16)
                        .modifier(CodesButtonLook())
                }
                .buttonStyle(.plain)
                .fixedSize()
            }
        }
    }

    /// Every code taken in, as printed, and where they are put in from.
    private func codesPanel(_ entry: LotteryEntry) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            FlowLayout(spacing: 7) {
                ForEach(entry.codes) { code in
                    HStack(spacing: 5) {
                        if code.isFinished {
                            Image(systemName: "checkmark")
                                .font(.system(size: 9, weight: .heavy))
                                .accessibilityLabel(Text("Entered"))
                        }
                        Text(verbatim: code.code)
                            .font(.system(size: 12.5, weight: .semibold, design: .monospaced))
                            .lineLimit(1)
                    }
                    .foregroundStyle(code.isFinished ? Color.trackAttended : .primary)
                    .padding(.horizontal, 10)
                    .frame(height: 28)
                    .background(TicketForm.controlFill, in: .capsule)
                }
            }
            if entry.isPending {
                Text("Once this is saved, put them in with Enter Codes on the event’s page.")
                    .scalingFont(size: 12.5)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(TicketForm.fieldFill, in: .rect(cornerRadius: 18, style: .continuous))
    }

    // MARK: - Days and times

    /// The day the calendar is open over: a moment, of the round or of one of
    /// its groups.
    private struct PickingDay: Equatable {
        let moment: Moment
        let part: LotteryEntry.DrawnFrom?
    }

    /// Which of the round's moments a field, or the calendar, is about.
    private enum Moment {
        /// When a lottery starts taking applications, and a first-come round
        /// goes on sale (``LotteryEntry/opens``).
        case opens, onSale
        /// When it stops taking applications (``LotteryEntry/deadline``).
        case deadline
        /// When its results come out (``LotteryEntry/day``,
        /// ``LotteryEntry/minute``).
        case results

        var title: LocalizedStringKey {
            switch self {
            case .opens: "Applications Open"
            case .onSale: "On Sale"
            case .deadline: "Application Deadline"
            case .results: "Results Announced"
            }
        }

        /// What a time added to the day opens on: 23:59 for a deadline, where
        /// nearly every notice closes; 18:00 for results. The reader moves it
        /// to what the notice says.
        var openingMinute: Int {
            switch self {
            case .opens, .onSale: SaleOpening.dayAloneMinute
            case .deadline: LotteryDeadline.closingMinute
            case .results: LotteryEntryView.usualResultsMinute
            }
        }
    }

    /// When the round opens, when it stops taking applications (申込締切) and
    /// when its results come out, asked alike: a day, and beside it a time
    /// where the notice gives one, with how far off the day is set on the
    /// title.
    ///
    /// The deadline is for one more 申込券 before it closes
    /// (``LotteryDeadlineAlert``). How long before it the notification comes is
    /// one answer in Settings for every round
    /// (``LotteryReminders/deadlineLead``), not asked here. The deadline falls
    /// on an earlier day than the results — see ``selectableDays(_:of:)``.
    private func momentSection(_ moment: Moment, of entry: LotteryEntry) -> some View {
        TicketForm.section(moment.title) {
            if let day = writtenDay(moment, in: entry) {
                Text(verbatim: LotteryText.relative(day))
                    .scalingFont(size: 13, weight: .medium)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
        } content: {
            momentField(moment, of: entry)
            if writtenMinute(moment, in: entry) != nil {
                VenueTimeNote(event: event)
                    .frame(maxWidth: .infinity, alignment: .trailing)
            }
        }
    }

    /// One row: the day written out in full, the calendar opening over it,
    /// and once there is a day, its time beside it — on the hall's clock —
    /// or a button to add one. For the results, the time is what the
    /// notification comes at, where it would otherwise come at eight in the
    /// evening (``LotteryReminder``); for the deadline, when it closes, where
    /// a day alone closes at 23:59. Taken off again with the ✕ beside it,
    /// since many notices print a day alone.
    private func momentField(_ moment: Moment, of entry: LotteryEntry) -> some View {
        let day = writtenDay(moment, in: entry)
        let minute = writtenMinute(moment, in: entry)
        return TicketForm.field(symbol: "calendar", trailingInset: day != nil && minute != nil ? 6 : 14) {
            Button {
                let range = selectableDays(moment, of: entry)
                let shown = day?.date() ?? Calendar.gregorian().startOfDay(for: .now)
                // Within what the calendar offers, so its checkmark gives a
                // day that keeps the deadline before the results.
                pickedDay = min(max(shown, range.lowerBound), range.upperBound)
                pickingDay = PickingDay(moment: moment, part: entry.part)
            } label: {
                Group {
                    if let day {
                        Text(verbatim: LotteryText.long(day))
                            .monospacedDigit()
                    } else {
                        Text("Not Set")
                            .foregroundStyle(.tertiary)
                    }
                }
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .frame(maxWidth: .infinity, minHeight: 46, alignment: .leading)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .popover(isPresented: Binding(get: { pickingDay == PickingDay(moment: moment, part: entry.part) },
                                          set: { if !$0 { pickingDay = nil } })) {
                dayPicker(moment, of: entry)
            }
            .accessibilityLabel(Text(moment.title))
            .accessibilityValue(day.map { Text(verbatim: LotteryText.long($0)) } ?? Text("Not Set"))

            // A time means nothing without its day.
            if let day {
                WallClockTimeField(day: day, minute: Binding(get: { minute }, set: { setMinute($0, of: moment, in: entry.part) }),
                                   zone: event.timeZone, adding: moment.openingMinute)
            }
        }
    }

    private func writtenDay(_ moment: Moment, in entry: LotteryEntry) -> CalendarDay? {
        switch moment {
        case .opens, .onSale: entry.opens?.day
        case .deadline: entry.deadline?.day
        case .results: entry.day
        }
    }

    private func writtenMinute(_ moment: Moment, in entry: LotteryEntry) -> Int? {
        switch moment {
        case .opens, .onSale: entry.opens?.minute
        case .deadline: entry.deadline?.minute
        case .results: entry.minute
        }
    }

    /// Moves `moment` to `day`, keeping its time — or, given nil, takes it
    /// out, its time with it.
    private func setDay(_ day: CalendarDay?, of moment: Moment, in part: LotteryEntry.DrawnFrom?) {
        change(part) { entry in
            switch moment {
            case .opens, .onSale:
                entry.opens = day.map { SaleOpening(day: $0, minute: entry.opens?.minute) }
            case .deadline:
                entry.deadline = day.map { LotteryDeadline(day: $0, minute: entry.deadline?.minute) }
            case .results:
                entry.day = day
                if day == nil { entry.minute = nil }
            }
        }
    }

    private func setMinute(_ minute: Int?, of moment: Moment, in part: LotteryEntry.DrawnFrom?) {
        change(part) { entry in
            switch moment {
            case .opens, .onSale: entry.opens?.minute = minute
            case .deadline: entry.deadline?.minute = minute
            case .results: entry.minute = minute
            }
        }
    }

    /// A calendar, with Clear and a checkmark under it. A day tapped is taken
    /// at once; the checkmark takes the one shown where none is written yet,
    /// so a day already selected — today — can be given too, which a tap on it
    /// would not. One written already it leaves alone: the calendar shows the
    /// nearest it offers, which nobody picked.
    private func dayPicker(_ moment: Moment, of entry: LotteryEntry) -> some View {
        DayPickerPopover {
            if writtenDay(moment, in: entry) == nil {
                setDay(CalendarDay(pickedDay), of: moment, in: entry.part)
            }
            pickingDay = nil
        } calendar: {
            DatePicker(moment.title, selection: Binding(
                get: { pickedDay },
                set: { date in
                    pickedDay = date
                    setDay(CalendarDay(date), of: moment, in: entry.part)
                }
            ), in: selectableDays(moment, of: entry), displayedComponents: .date)
        } leading: {
            if writtenDay(moment, in: entry) != nil {
                Button("Clear", role: .destructive) {
                    setDay(nil, of: moment, in: entry.part)
                    pickingDay = nil
                }
            }
        }
    }

    /// The days the calendar offers. A deadline falls before the results
    /// day — applications close before anything is drawn — and no later than
    /// the last of the round's shows, since nothing is scheduled past it
    /// (``LotteryEntry/lastDay(on:named:)``), whichever show the page was
    /// opened from; the results fall after the deadline's day
    /// (``LotteryEntry/lastDeadlineDay``, ``LotteryEntry/firstResultsDay``). A
    /// lottery already won or lost — any
    /// of its groups, which come out together — was drawn by today, so its
    /// results day falls no later than that: the other half of a day ahead
    /// leaving only Pending to pick.
    private func selectableDays(_ moment: Moment, of entry: LotteryEntry) -> ClosedRange<Date> {
        let calendar = Calendar.gregorian()
        let isWaiting = entry.everyDraw.allSatisfy(\.isPending)
        let showDay = entry.lastDay(on: event, named: store.event(id:)) ?? .distantFuture
        /// The last moment of `day`, on this device's clock, as the
        /// calendar counts it.
        func end(of day: Date) -> Date {
            calendar.date(byAdding: .day, value: 1, to: day)?.addingTimeInterval(-1) ?? .distantFuture
        }
        switch moment {
        case .opens:
            // Applications open before they close, and before anything is
            // drawn.
            var last = showDay
            if let closes = entry.deadline?.day.date(in: calendar) { last = min(last, closes) }
            if let beforeResults = entry.lastDeadlineDay?.date(in: calendar) { last = min(last, beforeResults) }
            return Date.distantPast...end(of: last)
        case .onSale:
            // A sale already said of opened by today.
            let last = entry.isUnanswered ? showDay : min(showDay, calendar.startOfDay(for: .now))
            return Date.distantPast...end(of: last)
        case .deadline:
            var last = showDay
            if let beforeResults = entry.lastDeadlineDay?.date(in: calendar) { last = min(last, beforeResults) }
            return Date.distantPast...end(of: last)
        case .results:
            let first = entry.firstResultsDay?.date(in: calendar) ?? .distantPast
            let last = isWaiting ? Date.distantFuture : end(of: calendar.startOfDay(for: .now))
            // A round written as drawn with its deadline still to come has
            // no day that keeps both; the calendar still opens, on today.
            return min(first, last)...last
        }
    }

    // MARK: - The page it is applied for on

    /// Whether the page is asked for: while the round waits, so there is
    /// something to apply for or buy — a seat got first come has nothing left
    /// to open — or one is written already.
    private func asksPage(_ entry: LotteryEntry) -> Bool { entry.isPending || hasPageText }

    /// Where the round is applied for, or its seats bought: pasted or typed,
    /// or read off a QR code — a flyer's, or the slip in a CD — with the
    /// camera or from a picture. It goes into the field either way, so the
    /// reader sees where it leads before the checkmark keeps it. The same
    /// page opens from the title, from the round's card on Tickets while it
    /// can still be tried for, and from a button under the notifications
    /// ahead of its opening and its deadline (``AlertPage``).
    private func pageSection(_ entry: LotteryEntry) -> some View {
        TicketForm.section(entry.isFirstCome ? "Sale Page" : "Application Page") {
            if let link = entry.link {
                Link(destination: link) {
                    HStack(spacing: 4) {
                        Text("Open Page")
                        Image(systemName: "arrow.up.right")
                            .scalingFont(size: 11, weight: .bold)
                    }
                    .scalingFont(size: 14, weight: .semibold)
                    .foregroundStyle(Color.brandTint)
                }
                .buttonStyle(.plain)
                .accessibilityHint(Text("Opens in your browser"))
            } else if hasPageText {
                // Here rather than under the field, where the keyboard
                // covers it while the checkmark is off for it.
                Text("That isn’t a web address.")
                    .scalingFont(size: 13, weight: .medium)
                    .foregroundStyle(.secondary)
            }
        } content: {
            TicketForm.field(symbol: "link", trailingInset: 6) {
                TextField("Page", text: $page, prompt: Text(verbatim: "https://"))
                    .keyboardType(.URL)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .submitLabel(.done)
                    .accessibilityLabel(Text("Page"))
                QRCodeMenu(isPicking: $isPickingCode, isScanning: $isScanningCode, isReading: isReadingCode) {
                    Group {
                        if isReadingCode {
                            ProgressView()
                                .controlSize(.small)
                        } else {
                            Image(systemName: "qrcode.viewfinder")
                                .scalingFont(size: 17, weight: .medium)
                                .foregroundStyle(Color.brandTint)
                        }
                    }
                    .frame(width: 40, height: 40)
                    .contentShape(.rect)
                }
                .accessibilityLabel(Text("Read a QR Code"))
                .confirmationDialog("Which page is it?",
                                    isPresented: Binding { !foundPages.isEmpty } set: { if !$0 { foundPages = [] } },
                                    titleVisibility: .visible) {
                    ForEach(Array(zip(foundPages, QRCodeLink.labels(tellingApart: foundPages))), id: \.0) { link, label in
                        Button(label) { page = link.absoluteString }
                    }
                    Button("Cancel", role: .cancel) {}
                } message: {
                    Text(verbatim: foundPages.map(\.absoluteString).joined(separator: "\n"))
                }
            }
        }
    }

    // MARK: - What it cost

    /// What applying in the round cost, all told, or what a ticket bought
    /// second-hand was over its price: the whole round's, with one show's
    /// share under it where it is for several. The price itself is the
    /// ticket's, on Ticket Details.
    @ViewBuilder
    private func costSection(_ entry: LotteryEntry) -> some View {
        let venueCurrency = Currencies.atVenue(of: event)
        if entry.isResale {
            MoneySection(title: "Resale Markup", amount: Binding { draft.markup } set: { cost in
                change { $0.markup = cost }
            }, isSigned: true, shareCount: entry.shows.count, venueCurrency: venueCurrency)
        } else {
            MoneySection(title: "Lottery Cost", amount: Binding { draft.lotteryCost } set: { cost in
                change { $0.lotteryCost = cost }
            }, shareCount: entry.shows.count, venueCurrency: venueCurrency)
        }
    }

    // MARK: - Choices

    /// What was applied for, most wanted first: a card each, with the class
    /// as chips and how many as a stepper, and a way to add the next. A
    /// first-come round asks for one seat, with nothing to rank.
    ///
    /// The class chips are the three nearly every ticket prints, the ones the
    /// reader typed before, and Other… for one they have not: SS席, 注釈付き
    /// 指定席, 立見 — kept as typed (``SeatClass/typed(_:)``), and ranked after
    /// the three wherever classes are.
    private func choicesSection(_ entry: LotteryEntry) -> some View {
        TicketForm.section(entry.isFirstCome ? "Seat" : "Choices") {
            if !entry.isFirstCome {
                Text("In order of preference")
                    .scalingFont(size: 13, weight: .medium)
                    .foregroundStyle(.secondary)
            }
        } content: {
            ForEach(Array(entry.choices.enumerated()), id: \.element.id) { index, choice in
                choiceCard(choice, at: index, in: entry)
            }
            if entry.choices.count < (entry.isFirstCome ? 1 : LotteryEntry.mostChoices) {
                TicketForm.addButton(entry.isFirstCome
                                     ? Text("Add Seat")
                                     : Text("Add \(LotteryChoice.ordinal(entry.choices.count)) Choice")) {
                    change(entry.part) { entry in
                        // The count goes on as it was, since most lotteries
                        // are applied for in pairs all the way down.
                        entry.choices.append(LotteryChoice(quantity: entry.choices.last?.quantity ?? 1))
                    }
                }
            }
        }
    }

    private func choiceCard(_ choice: LotteryChoice, at index: Int, in entry: LotteryEntry) -> some View {
        let isWon = entry.outcome == .won(choice.id)
        let place = ChoicePlace(part: entry.part, choice: choice.id)
        return VStack(alignment: .leading, spacing: 12) {
            // A first-come round's one seat has no rank to head it, and its
            // win is said under the result. One that came over from a lottery
            // with several choices keeps them ranked, so they can be taken
            // down to one.
            if !entry.isFirstCome || entry.choices.count > 1 {
                choiceHeader(choice, at: index, in: entry, isWon: isWon)
            }

            FlowLayout(spacing: 8) {
                ForEach(SeatClass.allCases) { seatClass in
                    let isOn = choice.seatClass == seatClass.rawValue
                    // A second tap takes the class back, for a lottery that
                    // sold one kind of seat.
                    TicketForm.chip(isOn: isOn) {
                        setClass(isOn ? "" : seatClass.rawValue, of: place)
                    } label: {
                        TicketForm.seatClassLabel(seatClass, isOn: isOn)
                    }
                }
                ForEach(offeredClasses, id: \.self) { seatClass in
                    let isOn = choice.seatClass == seatClass
                    TicketForm.chip(isOn: isOn) {
                        setClass(isOn ? "" : seatClass, of: place)
                    } label: {
                        TicketForm.seatClassLabel(typed: seatClass, isOn: isOn)
                    }
                }
                TicketForm.chip(isOn: false) {
                    typingClassOf = place
                    typedClass = ""
                    isTypingClass = true
                } label: {
                    Text("Other…")
                }
            }
            .sensoryFeedback(.selection, trigger: choice.seatClass)

            HStack(spacing: 10) {
                Text("^[\(choice.quantity) ticket](inflect: true)")
                    .scalingFont(size: 15.5)
                    .monospacedDigit()
                    .frame(maxWidth: .infinity, alignment: .leading)
                TicketForm.stepper(Binding(
                    get: { choice.quantity },
                    set: { count in
                        change(entry.part) { entry in
                            guard let at = entry.choices.firstIndex(where: { $0.id == choice.id }) else { return }
                            entry.choices[at].quantity = count
                        }
                    }
                ), in: 1...LotteryChoice.most, fewer: Text("Fewer tickets"), more: Text("More tickets"))
            }
            .padding(.top, 12)
            .overlay(alignment: .top) {
                Rectangle().fill(.quaternary).frame(height: 0.5)
            }
        }
        .padding(.vertical, 12)
        .padding(.leading, 14)
        .padding(.trailing, 12)
        .background(TicketForm.fieldFill, in: .rect(cornerRadius: 16, style: .continuous))
    }

    /// The classes offered after the three the chips always offer: the ones
    /// the reader typed before, then any typed on this entry since, so a
    /// class typed for the first choice is a chip for the second, and one
    /// typed for one group for the next.
    private var offeredClasses: [String] {
        var seen: Set<String> = []
        return (typedClasses + draft.everyDraw.flatMap(\.choices).map(\.seatClass)).filter {
            !$0.isEmpty && SeatClass(rawValue: $0) == nil && seen.insert($0).inserted
        }
    }

    /// A choice, and the group it is one of.
    private struct ChoicePlace {
        let part: LotteryEntry.DrawnFrom?
        let choice: LotteryChoice.ID
    }

    private func setClass(_ seatClass: String, of place: ChoicePlace) {
        change(place.part) { entry in
            guard let at = entry.choices.firstIndex(where: { $0.id == place.choice }) else { return }
            entry.choices[at].seatClass = seatClass
        }
    }

    /// A choice's rank, Won where it was won with, and the button that takes
    /// it out where there is another to keep.
    private func choiceHeader(_ choice: LotteryChoice, at index: Int, in entry: LotteryEntry,
                              isWon: Bool) -> some View {
        HStack(spacing: 8) {
            Text("\(LotteryChoice.ordinal(index)) Choice")
                .scalingFont(size: 15, weight: .semibold)
                .foregroundStyle(isWon ? Color.trackAttended : .primary)
                .frame(maxWidth: .infinity, alignment: .leading)
            if isWon { wonBadge }
            if entry.choices.count > 1 {
                removeButton(Text("Remove \(LotteryChoice.ordinal(index)) Choice")) {
                    change(entry.part) { $0.removeChoice(choice.id) }
                }
            }
        }
        .frame(minHeight: 30)
    }

    /// The ✕ in a choice's heading, and in a group's.
    private func removeButton(_ label: Text, remove: @escaping () -> Void) -> some View {
        Button(action: remove) {
            Image(systemName: "xmark")
                .font(.system(size: 11, weight: .bold))
                .foregroundStyle(.secondary)
                .frame(width: 30, height: 30)
                .background(TicketForm.controlFill, in: .circle)
                .shadow(color: .black.opacity(0.1), radius: 1.5, y: 1)
                .frame(width: 44, height: 44)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .padding(.vertical, -7)
        .padding(.trailing, -7)
        .accessibilityLabel(label)
    }

    private var wonBadge: some View {
        Label("Won", systemImage: "checkmark")
            .labelStyle(BadgeLabelStyle())
            .font(.system(size: 12, weight: .semibold))
            .foregroundStyle(Color.trackAttended)
            .padding(.leading, 7)
            .padding(.trailing, 9)
            .frame(height: 24)
            .background(Color.trackAttended.opacity(0.12), in: .capsule)
    }

    // MARK: - Result

    /// How a lottery went: still to come, won — with which choice, where
    /// there was more than one — or lost — and none of them on a new entry
    /// until one is picked (``givenResults``). A win is spelled out under the
    /// chips; it is what makes the ticket (``Tracking/hasTicket``).
    ///
    /// While the results day written down is still ahead, only Pending can be
    /// picked: nothing has been drawn to win or lose.
    private func resultSection(_ entry: LotteryEntry) -> some View {
        TicketForm.section("Result") {
            FlowLayout(spacing: 8) {
                resultChip(Text("Pending"), .pending, in: entry)
                if entry.choices.count > 1 {
                    ForEach(Array(entry.choices.enumerated()), id: \.element.id) { index, choice in
                        resultChip(Text("Won \(LotteryChoice.ordinal(index)) Choice"), .won(choice.id), in: entry)
                    }
                } else {
                    resultChip(Text("Won"), .won(entry.choices.first?.id), in: entry)
                }
                resultChip(Text("Lost"), .lost, in: entry)
            }
            .sensoryFeedback(.selection, trigger: isResultGiven(for: entry) ? entry.result : nil)

            if entry.part?.isShutOut == true {
                Text("Another group for this show won.")
                    .scalingFont(size: 13)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 4)
            } else if isAhead(entry) {
                Text("Won and Lost can be picked once the results are out.")
                    .scalingFont(size: 13)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 4)
            }

            if entry.isWon {
                wonPanel(entry)
                Text("Its payment, pickup, seat and price are on the event’s page.")
                    .scalingFont(size: 13)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 4)
            }
        }
    }

    /// How a first-come round planned went, once it is on sale: Pending, Got
    /// Tickets — with the seat written — or No Tickets.
    private func saleResultSection(_ entry: LotteryEntry) -> some View {
        TicketForm.section("Result") {
            FlowLayout(spacing: 8) {
                resultChip(Text("Pending"), .pending, in: entry)
                resultChip(LotteryText.result(.won(nil), firstCome: true), .won(entry.choices.first?.id), in: entry)
                resultChip(LotteryText.result(.lost, firstCome: true), .lost, in: entry)
            }
            .sensoryFeedback(.selection, trigger: isResultGiven(for: entry) ? entry.result : nil)

            if isAhead(entry) {
                Text("Got Tickets and No Tickets can be picked once the sale opens.")
                    .scalingFont(size: 13)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 4)
            }
        }
    }

    private func resultChip(_ label: Text, _ result: LotteryResult, in entry: LotteryEntry) -> some View {
        let isLocked = result != .pending && isAhead(entry)
        return TicketForm.chip(isOn: isResultGiven(for: entry) && entry.outcome == result) {
            givenResults.insert(resultKey(entry))
            change(entry.part) { $0.result = result }
        } label: {
            label
        }
        .disabled(isLocked)
        .opacity(isLocked ? 0.4 : 1)
    }

    /// The group a result is given for: this event's id on a round of one,
    /// which is what that is called as another is added.
    private func resultKey(_ draw: LotteryEntry) -> LotteryGroup.ID { draw.part?.group ?? event.id }

    private func isResultGiven(for draw: LotteryEntry) -> Bool {
        wasWritten || draw.part?.isShutOut == true || givenResults.contains(resultKey(draw))
    }

    /// Whether the results are still to come — the day after today, since
    /// results out today can be in already, unless the time written beside
    /// it has passed at the hall (``LotteryEntry/canBeDrawn(asOf:in:)``).
    private func isAhead(_ entry: LotteryEntry) -> Bool {
        !entry.canBeDrawn(in: event.timeZone)
    }

    /// What was won and with which choice.
    private func wonPanel(_ entry: LotteryEntry) -> some View {
        let won = entry.wonChoice
        let index = won.flatMap { choice in entry.choices.firstIndex { $0.id == choice.id } }
        return VStack(alignment: .leading, spacing: 5) {
            Group {
                if let won { Text("Won \(LotteryText.won(won))") } else { Text("Won") }
            }
            .scalingFont(size: 15.5, weight: .semibold)
            .foregroundStyle(Color.trackAttended)
            if let subtitle = wonSubtitle(entry, choiceAt: index) {
                subtitle
                    .scalingFont(size: 12.5)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 14)
        .frame(minHeight: 58)
        .background(Color.trackAttended.opacity(0.09), in: .rect(cornerRadius: 16, style: .continuous))
    }

    /// Which choice it was won with, and the day the result came out.
    private func wonSubtitle(_ entry: LotteryEntry, choiceAt index: Int?) -> Text? {
        let choice = index.map { Text("\(LotteryChoice.ordinal($0)) Choice") }
        let day = entry.day.map { Text(verbatim: LotteryText.short($0)) }
        switch (choice, day) {
        case let (choice?, day?): return Text("\(choice) · \(day)")
        case let (choice?, nil): return choice
        case let (nil, day?): return day
        case (nil, nil): return nil
        }
    }

}

/// The two buttons that add codes: the app's colour on a wash of it, as Add
/// Show's is, side by side.
private struct CodesButtonLook: ViewModifier {
    func body(content: Content) -> some View {
        content
            .font(.system(size: 14, weight: .semibold))
            .foregroundStyle(Color.brandTint)
            .frame(height: 40)
            .background(Color.brandTint.opacity(0.1), in: .capsule)
            .contentShape(.capsule)
    }
}

/// A small symbol and a few words, set tight beside each other, as a badge
/// sets them.
private struct BadgeLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 4) {
            configuration.icon
                .imageScale(.small)
                .fontWeight(.bold)
            configuration.title
        }
    }
}

#Preview {
    LotteryEntryView(adding: PreviewData.events[0], tracking: Tracking())
        .library(EventStore.preview)
}

// MARK: - Adding a show to a round

/// The shows a round written on `event` could also be for: those within
/// three months of it billing someone it bills or at its hall, from My
/// Events and from Following (``SharedRounds/candidates(for:among:excluding:)``), the
/// nearest first. One picked from Following joins My Events as the round is
/// saved (Shawn). Add Codes asks the same list for a day its codes
/// also go in for (``AddCodesView``).
struct PassShowPicker: View {
    @Environment(EventStore.self) private var store
    @Environment(FollowedDates.self) private var followed: FollowedDates?
    @Environment(\.dismiss) private var dismiss
    @AppStorage(TimeDisplay.storageKey) private var timeDisplay = TimeDisplay.venue

    let event: Event
    let excluding: Set<Event.ID>
    let pick: (Event) -> Void

    var body: some View {
        let following = followed?.events(for: store.followedProfiles) ?? []
        let shows = SharedRounds.candidates(for: event, among: store.library + following, excluding: excluding)
        NavigationStack {
            List(shows) { show in
                Button {
                    pick(show)
                    dismiss()
                } label: {
                    row(show)
                }
                .buttonStyle(.plain)
            }
            .overlay {
                if shows.isEmpty {
                    ContentUnavailableView("No Shows Nearby", systemImage: "calendar",
                                           description: Text("Shows within three months that bill the same performers or are at the same hall, from My Events and Following."))
                }
            }
            .navigationTitle("Add Show")
            .navigationBarTitleDisplayMode(.inline)
            .padNavigationBarOnMac()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", systemImage: "xmark") { dismiss() }
                        .tint(.primary)
                        .keyboardShortcut(.cancelAction)
                }
            }
        }
        .opensFromOutside()
    }

    private func row(_ show: Event) -> some View {
        HStack(spacing: 11) {
            FlyerThumbnail(url: show.imageURL, width: 34, cornerRadius: 8)
            VStack(alignment: .leading, spacing: 3) {
                Text(verbatim: show.title)
                    .scalingFont(size: 15, weight: .semibold)
                    .titleLines()
                Text(verbatim: "\(show.shown(on: timeDisplay).dayLine) · \(show.venue)")
                    .scalingFont(size: 12.5)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if !store.isInLibrary(show) {
                Text("Following")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(.quaternary, in: .capsule)
            }
        }
        .contentShape(.rect)
    }
}
