import AVFoundation
import PhotosUI
import SwiftUI
import VisionKit

/// The ticket the reader holds for one event: where it seats them and what it
/// cost, asked on a sheet of its own over the event's (``EventTicketCard``).
///
/// **Only what the ticket prints** (Shawn). How it was got is its round's
/// (``LotteryEntryView``), what is still to be paid or picked up its to-do's
/// (``TicketTodoSheet``), and the note the event's (``EventNoteView``): each
/// opens from the event's sheet by itself. So this is offered only with a
/// ticket held (``Tracking/hasTicket``).
///
/// Answered onto the sheet's own copy of the record: the checkmark writes
/// down what was changed on it, and the X leaves the record as it was —
/// asking first, where anything was changed. A sheet holding a change will not
/// be pulled away, so nothing is thrown out without that question.
struct TicketDetailsView: View {
    @Environment(EventStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL

    /// The record as it stood when the sheet opened, which the copy is held
    /// against — see ``save()``. State rather than a `let`, so a sheet redrawn
    /// with a record synced in since keeps the one it opened on.
    @State private var original: Tracking
    /// The record as the sheet has it, every answer given here included.
    @State private var draft: Tracking
    @State private var isConfirmingDiscard = false
    /// Scanning the ticket: the picker or the camera up — or the camera not
    /// allowed — the picture picked, the reading under way, and what it found,
    /// asked about before anything is filled in (``TicketScan``), or that it
    /// found nothing.
    @State private var isPickingTicket = false
    @State private var isShootingTicket = false
    @State private var isCameraRefused = false
    @State private var ticketPicture: PhotosPickerItem?
    @State private var isReadingTicket = false
    @State private var scan: TicketScan?
    @State private var isScanEmpty = false

    let event: Event

    init(event: Event, tracking: Tracking) {
        self.event = event
        _original = State(initialValue: tracking)
        _draft = State(initialValue: tracking)
    }

    /// Whether the X would throw anything away.
    private var hasChanges: Bool { draft != original }

    /// The copy as it would be written down: the ticket's class read off the
    /// rounds won (``Tracking/settleSeatClass(since:)``), which the sheet
    /// shows rather than asks.
    private var settled: Tracking {
        var record = draft
        record.settleSeatClass(since: original)
        return record
    }

    /// Writes down what was changed here over the record as it stands now
    /// (``Tracking/applying(changesFrom:to:)``), and puts the sheet away.
    private func save() {
        store.setTracking(store.tracking(for: event).applying(changesFrom: original, to: settled), for: event)
        dismiss()
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    Apart { seatSection }
                    ForEach(costTargets, id: \.self) { target in
                        Apart { costSection(target) }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 4)
                .padding(.bottom, 40)
            }
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle("Ticket Details")
            .navigationBarTitleDisplayMode(.inline)
            .padNavigationBarOnMac()
            .toolbar {
                // Plain beside the checkmark's blue: the X writes nothing.
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", systemImage: "xmark") {
                        if hasChanges { isConfirmingDiscard = true } else { dismiss() }
                    }
                    .tint(.primary)
                    .keyboardShortcut(isPickingTicket ? nil : .cancelAction)
                    // Asked from the button, so the dialog points at what
                    // opened it.
                    .confirmationDialog("Discard your changes?", isPresented: $isConfirmingDiscard,
                                        titleVisibility: .visible) {
                        Button("Discard Changes", role: .destructive) { dismiss() }
                        Button("Keep Editing", role: .cancel) {}
                    } message: {
                        Text("Your changes to this ticket will not be saved.")
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(role: .confirm, action: save)
                        .tint(.solidTint)
                }
            }
            // Photos' own picker, which runs outside the app: it asks for no
            // permission and hands over the one picture picked.
            .photosPicker(isPresented: $isPickingTicket, selection: $ticketPicture,
                          matching: .images, preferredItemEncoding: .current)
            .onChange(of: ticketPicture) { _, picture in
                guard let picture else { return }
                ticketPicture = nil
                read(picture)
            }
            .fullScreenCover(isPresented: $isShootingTicket) {
                DocumentCamera { pages in
                    isShootingTicket = false
                    guard !pages.isEmpty else { return }
                    isReadingTicket = true
                    Task { await read(pages) }
                }
                .ignoresSafeArea()
            }
            .alert("No Seat or Price Found", isPresented: $isScanEmpty) {
                Button("OK") {}
            } message: {
                Text("Try again with a picture that shows the ticket's seat and price clearly.")
            }
            .alert("Couldn't Open the Camera", isPresented: $isCameraRefused) {
                Button("Open Settings") { openURL(URL(string: UIApplication.openSettingsURLString)!) }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("Eventrail isn't allowed to use the camera. You can allow it in Settings.")
            }
        }
        .interactiveDismissDisabled(hasChanges)
        .opensFromOutside()
    }

    // MARK: - Sections

    /// Where the reader sat, as the ticket printed it, and under it the class
    /// of seat it is — read from the rounds won rather than asked here
    /// (``Tracking/ticketClass``), the highest where several were won, which a
    /// line of its own says only then. Under the field rather than in it: a
    /// long class left the seat too little room for its number.
    private var seatSection: some View {
        let record = settled
        return TicketForm.section("Seat") {
            scanButton
        } content: {
            TicketForm.field(symbol: "sofa") {
                // A block, a row and a number in three languages worth of
                // conventions: nothing the keyboard would correct here is a
                // correction.
                TextField("Seat", text: $draft.seat, prompt: Text("Seat"))
                    .autocorrectionDisabled()
            }

            if !record.seatClass.isEmpty {
                HStack(spacing: 7) {
                    TicketForm.seatClassBadge(record.seatClass)
                    LotteryText.seatClass(record.seatClass)
                        .scalingFont(size: 14.5, weight: .medium)
                        .foregroundStyle(.secondary)
                }
                .padding(.horizontal, 4)
                .accessibilityElement(children: .combine)
            }

            if record.roundsWon > 1, let best = record.classOfWins {
                Text("Tickets from \(record.roundsWon) rounds — the highest class, \(LotteryText.seatClass(best)), is used.")
                    .scalingFont(size: 13)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 4)
            }
        }
    }

    // MARK: - Scanning the ticket

    /// Reads the seat, its class and the price off a picture of the ticket
    /// on the device (``TicketScanner``): a screenshot of e+'s スマチケ from
    /// Photos, or a paper ticket through the document camera, which finds the
    /// ticket's edges and squares it up. Photos
    /// alone where there is no camera to scan with — the Simulator, an iPad
    /// without one.
    private var scanButton: some View {
        Group {
            if VNDocumentCameraViewController.isSupported {
                Menu {
                    Button("Choose from Photos", systemImage: "photo.on.rectangle") { isPickingTicket = true }
                    Button("Scan Paper Ticket", systemImage: "doc.viewfinder", action: openCamera)
                } label: {
                    scanLabel
                }
                .menuOrder(.fixed)
            } else {
                Button { isPickingTicket = true } label: { scanLabel }
            }
        }
        .buttonStyle(.plain)
        .disabled(isReadingTicket)
        // Asked from the button, so the dialog points at what opened it.
        .confirmationDialog(scanTitle,
                            isPresented: Binding { scan != nil } set: { if !$0 { scan = nil } },
                            titleVisibility: .visible, presenting: scan) { scan in
            Button {
                fill(from: scan)
            } label: {
                isForThisEvent(scan) ? Text("Fill In") : Text("Fill In Anyway")
            }
            Button("Cancel", role: .cancel) {}
        } message: { scan in
            Text(verbatim: scanSummary(scan))
        }
    }

    private var scanLabel: some View {
        HStack(spacing: 5) {
            if isReadingTicket {
                ProgressView()
                    .controlSize(.mini)
            } else {
                Image(systemName: "text.viewfinder")
            }
            Text("Scan Ticket")
        }
        .scalingFont(size: 14, weight: .semibold)
        .foregroundStyle(Color.brandTint)
        .contentShape(.rect)
    }

    /// The document camera, once the camera is allowed: asked for the first
    /// time here, and pointed at Settings where it was refused.
    private func openCamera() {
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized:
            isShootingTicket = true
        case .notDetermined:
            Task {
                if await AVCaptureDevice.requestAccess(for: .video) { isShootingTicket = true }
            }
        default:
            isCameraRefused = true
        }
    }

    /// Reads the picture picked in Photos, as the camera's pages are read.
    private func read(_ picture: PhotosPickerItem) {
        isReadingTicket = true
        Task {
            let data = try? await picture.loadTransferable(type: Data.self)
            await read(data.map { [$0] } ?? [])
        }
    }

    /// Reads the pictures, and asks about what they say — or says they said
    /// nothing the sheet asks. The pictures go as soon as they are read.
    private func read(_ pictures: [Data]) async {
        isReadingTicket = true
        defer { isReadingTicket = false }
        guard let read = try? await TicketScanner.scan(pictures, hall: event.venue), !read.isEmpty else {
            isScanEmpty = true
            return
        }
        scan = read
    }

    /// The day the event falls on at its hall, which its ticket prints.
    private var eventDay: CalendarDay {
        CalendarDay(event.date, in: .gregorian(in: event.timeZone))
    }

    /// Whether the ticket is for this event's day, where it prints one. An
    /// e+ ticket for the first night and one for the second print the same
    /// title, hall and times, and nothing else tells them apart.
    private func isForThisEvent(_ scan: TicketScan) -> Bool {
        scan.day?.isSame(as: eventDay) ?? true
    }

    private var scanTitle: Text {
        if let scan, !isForThisEvent(scan) { return Text("This ticket is for another day") }
        return Text("Fill in from this ticket?")
    }

    /// The class the scan would write: only where no round that went well
    /// names one. The rounds say what the ticket is (``Tracking/ticketClass``),
    /// and the ticket's own class is kept only where they say nothing.
    private func classToFill(from scan: TicketScan) -> String? {
        draft.classOfWins == nil ? scan.seatClass : nil
    }

    /// What would be filled in, a line each, under the day the ticket is for
    /// where that is not the event's.
    private func scanSummary(_ scan: TicketScan) -> String {
        var lines: [String] = []
        if let day = scan.day, !day.isSame(as: eventDay) {
            let printed = LotteryText.long(day.calendarDay(orIn: eventDay.year))
            lines.append(String(localized: "The ticket is dated \(printed), and this event is on \(LotteryText.long(eventDay))."))
            lines.append("")
        }
        if let seat = scan.seat { lines.append(String(localized: "Seat: \(seat)")) }
        if let seatClass = classToFill(from: scan) {
            let name = SeatClass(rawValue: seatClass)?.name ?? seatClass
            lines.append(String(localized: "Seat Type: \(name)"))
        }
        if let price = scan.price { lines.append(String(localized: "Cost: \(price.formatted)")) }
        return lines.joined(separator: "\n")
    }

    /// Fills in what the scan found, over whatever was written — onto the
    /// sheet's copy, so the reader sees it in the fields and the checkmark
    /// still writes it down, or the X throws it away.
    private func fill(from scan: TicketScan) {
        var record = draft
        if let seat = scan.seat { record.seat = seat }
        if let seatClass = classToFill(from: scan) { record.seatClass = seatClass }
        if let price = scan.price {
            // A pass's ticket prints the pass's price.
            if let pass = record.passHeld {
                record = record.updatingLottery(pass.id) { $0.price = price }
            } else {
                record.price = price
            }
        }
        withAnimation(.snappy) { draft = record }
    }

    /// Whose cost a field is: the event's own ticket's, or a pass's — one
    /// price for every show it is for, kept on the round
    /// (``LotteryEntry/price``) and the same field on each of their sheets.
    private enum CostTarget: Hashable {
        case own
        case pass(LotteryEntry.ID)
    }

    /// The costs the ticket asks for: the event's own, unless its ticket is
    /// a pass alone (``Tracking/passHeld``), then each pass it holds.
    private var costTargets: [CostTarget] {
        let record = draft
        var targets: [CostTarget] = record.passHeld == nil ? [.own] : []
        for pass in record.drawsInOrder where pass.isPass && pass.holdsTicket {
            targets.append(.pass(pass.id))
        }
        return targets
    }

    /// What the ticket cost: the price it prints, and that alone (Shawn) —
    /// what a round cost beside it is asked on the round's page
    /// (``LotteryEntryView``). A pass's is titled so, and names its shows.
    @ViewBuilder
    private func costSection(_ target: CostTarget) -> some View {
        let venueCurrency = Currencies.atVenue(of: event)
        switch target {
        case .own:
            MoneySection(title: "Cost", amount: $draft.price, venueCurrency: venueCurrency)
        case .pass(let id):
            let pass = draft.draws.first { $0.id == id }
            MoneySection(
                title: "Pass Cost",
                showNames: pass.map { PassShows.summary(of: PassShows.events(of: $0, from: event, in: store)) },
                amount: Binding {
                    draft.draws.first { $0.id == id }?.price
                } set: { price in
                    draft = draft.updatingLottery(id) { $0.price = price }
                },
                venueCurrency: venueCurrency)
        }
    }
}

// MARK: - How a round went

/// How a round went, as a small capsule in its colour: waiting in the app's
/// blue, won in green, lost in grey. A round for an event already over that
/// was never answered is not waiting on anything, so it says so.
struct LotteryResultPill: View {
    let entry: LotteryEntry
    let isEventAhead: Bool

    var body: some View {
        let (label, symbol, tint) = look
        HStack(spacing: 4) {
            Image(systemName: symbol)
                .font(.system(size: 9, weight: .heavy))
            label
        }
        .font(.system(size: 12.5, weight: .semibold))
        .foregroundStyle(tint)
        .padding(.leading, 8)
        .padding(.trailing, 10)
        .frame(height: 26)
        .background(tint.opacity(0.12), in: .capsule)
        .fixedSize()
    }

    private var look: (Text, String, Color) {
        let label = LotteryText.result(entry.outcome, firstCome: entry.isFirstCome)
        switch entry.outcome {
        case .won: return (label, "checkmark", .trackAttended)
        case .lost: return (label, "xmark", .secondary)
        case .pending where isEventAhead: return (label, "hourglass", .trackInterest)
        case .pending: return (Text("No Result"), "minus", .secondary)
        }
    }
}

// MARK: - Words

/// How a lottery's answers are written wherever they are shown.
enum LotteryText {
    /// The round in the reader's language, or "Lottery" where none was named.
    static func round(of entry: LotteryEntry) -> Text {
        entry.round.isEmpty ? Text("Lottery") : Text(verbatim: LotteryRound.label(of: entry.round))
    }

    /// A seat class in the reader's language where it is one of the chips, as
    /// written otherwise, and "Unspecified" where the lottery had none.
    static func seatClass(_ seatClass: String) -> Text {
        if seatClass.isEmpty { return Text("Unspecified") }
        return SeatClass(rawValue: seatClass).map(\.label) ?? Text(verbatim: seatClass)
    }

    /// How a round went: a lottery pending, won or lost — and a first-come
    /// round got, or for one planned (``LotteryEntry/isPlannedSale``) not
    /// (``LotteryEntry/outcome``).
    static func result(_ result: LotteryResult, firstCome: Bool) -> Text {
        switch result {
        case .pending: Text("Pending")
        case .won: firstCome ? Text("Got Tickets") : Text("Won")
        case .lost: firstCome ? Text("No Tickets") : Text("Lost")
        }
    }

    /// How many times a lottery was applied for where it was more than once,
    /// then its day — "Results Oct 12", and how far off that is while the
    /// result is still to come. Nothing for a first-come round, which is
    /// neither applied for nor announced.
    static func when(_ entry: LotteryEntry, isEventAhead: Bool, at event: Event? = nil,
                     on clock: TimeDisplay = .venue) -> Text? {
        guard !entry.isFirstCome else { return nil }
        let line = day(of: entry, isEventAhead: isEventAhead, at: event, on: clock)
        guard entry.applications > 1 else { return line }
        return Text("\(Text("^[\(entry.applications) entry](inflect: true)")) · \(line)")
    }

    /// The results day — "Results Oct 12", and how far off that is while
    /// the result is still to come — or that none was written down. With a
    /// time written beside the day and the event to read its hall's clock
    /// from, the moment, printed on `clock`: "Results Oct 12, 18:00".
    static func day(of entry: LotteryEntry, isEventAhead: Bool, at event: Event? = nil,
                    on clock: TimeDisplay = .venue) -> Text {
        guard let day = entry.day else { return Text("No results day") }
        let moment = event.flatMap { event in
            entry.resultsDate(in: event.timeZone).map { event.printedMoment($0, on: clock) }
        }
        let date = Text(verbatim: moment ?? short(day))
        guard entry.isPending, isEventAhead else { return Text("Results \(date)") }
        return Text("Results \(date) · \(relative(day))")
    }

    /// When a lottery still waiting stops taking applications, while that is
    /// still to come — "Closes Nov 20, 23:59", on `clock`, or "Closes Nov 20"
    /// where no time was written, as the results day is printed — and nil
    /// otherwise.
    static func closing(of entry: LotteryEntry, at event: Event, on clock: TimeDisplay,
                        asOf now: Date = .now) -> Text? {
        guard entry.isLottery, entry.isPending, let deadline = entry.deadline else { return nil }
        let date = deadline.date(in: event.timeZone)
        guard date > now else { return nil }
        let printed = deadline.minute == nil ? short(deadline.day) : event.printedMoment(date, on: clock)
        return Text("Closes \(Text(verbatim: printed))")
    }

    /// When a round still waiting starts taking applications, or a
    /// first-come round goes on sale, while that is still to come — "Opens
    /// Nov 20, 10:00", "On sale Nov 20, 10:00" — printed as a deadline is,
    /// and nil otherwise.
    static func opening(of entry: LotteryEntry, at event: Event, on clock: TimeDisplay,
                        asOf now: Date = .now) -> Text? {
        guard entry.isPending, let opens = entry.opens else { return nil }
        let date = opens.date(in: event.timeZone)
        guard date > now else { return nil }
        let printed = Text(verbatim: opens.minute == nil ? short(opens.day) : event.printedMoment(date, on: clock))
        return entry.isFirstCome ? Text("On sale \(printed)") : Text("Opens \(printed)")
    }

    /// "Oct 12", with the year only where it is not this one.
    static func short(_ day: CalendarDay) -> String {
        let date = day.date()
        // Gregorian, as the day is kept — see ``CalendarDay``.
        let thisYear = Calendar.gregorian().component(.year, from: .now) == day.year
        return thisYear
            ? date.formatted(.dateTime.month(.abbreviated).day())
            : date.formatted(.dateTime.month(.abbreviated).day().year())
    }

    /// "Sat, Oct 12, 2026".
    static func long(_ day: CalendarDay) -> String {
        day.date().formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day().year())
    }

    /// "today", "tomorrow", "in 8 days", "3 days ago".
    static func relative(_ day: CalendarDay) -> String {
        relative(day, by: inSentence)
    }

    /// The same, standing on its own rather than in a sentence — "Today",
    /// "In 8 days".
    static func relativeStandalone(_ day: CalendarDay) -> String {
        relative(day, by: standalone)
    }

    // Kept rather than made for each row of a list as it is drawn.
    private static let inSentence = formatter(in: .unknown)
    private static let standalone = formatter(in: .beginningOfSentence)

    private static func formatter(in context: Formatter.Context) -> RelativeDateTimeFormatter {
        let formatter = RelativeDateTimeFormatter()
        formatter.dateTimeStyle = .named
        formatter.unitsStyle = .full
        formatter.formattingContext = context
        return formatter
    }

    private static func relative(_ day: CalendarDay, by formatter: RelativeDateTimeFormatter) -> String {
        // Kept on one line where the line it ends is wrapped: "in" over
        // "3 days" read as two things.
        return formatter.localizedString(from: DateComponents(day: day.daysAway()))
            .replacing(" ", with: "\u{00A0}")
    }

    /// What a choice won: the class and how many, or how many alone where
    /// the lottery had no classes.
    static func won(_ choice: LotteryChoice) -> Text {
        if choice.seatClass.isEmpty { return Text("^[\(choice.quantity) ticket](inflect: true)") }
        return Text("\(seatClass(choice.seatClass)) × \(choice.quantity)")
    }
}

// MARK: - Pieces

/// What Ticket Details, a round's page and the sheets like them are built
/// from, so they read as one form.
enum TicketForm {
    /// Flat rather than glass: the fields sit on the sheet itself, with
    /// nothing under them for glass to refract.
    static let fieldFill = Color(.tertiarySystemFill)
    static let fieldShape = RoundedRectangle(cornerRadius: 14, style: .continuous)
    /// A control inside a field — a stepper, a menu — or a list set into a
    /// card: white on the light sheet, a lifted grey on the dark one.
    static let controlFill = Color(.secondarySystemGroupedBackground)

    /// One question: what is being asked, and under it where it is answered.
    static func section<Content: View>(
        _ title: LocalizedStringKey,
        @ViewBuilder content: () -> Content
    ) -> some View {
        section(title, accessory: { EmptyView() }, content: content)
    }

    /// One question, with something small set on the title's baseline at the
    /// trailing edge — a count, a hint.
    static func section<Accessory: View, Content: View>(
        _ title: LocalizedStringKey,
        @ViewBuilder accessory: () -> Accessory,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            header(title, accessory: accessory)
            content()
        }
    }

    /// What a section asks, on its own.
    static func header<Accessory: View>(
        _ title: LocalizedStringKey,
        @ViewBuilder accessory: () -> Accessory
    ) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(title)
                .scalingFont(size: 16, weight: .bold)
                .frame(maxWidth: .infinity, alignment: .leading)
            accessory()
        }
    }

    /// A one-line field, with the symbol for what it holds at its leading edge.
    static func field<Content: View>(
        symbol: String,
        trailingInset: CGFloat = 14,
        @ViewBuilder content: () -> Content
    ) -> some View {
        field(trailingInset: trailingInset) {
            Image(systemName: symbol)
                .scalingFont(size: 15)
                .foregroundStyle(.tertiary)
                .frame(width: 20)
                .accessibilityHidden(true)
        } content: {
            content()
        }
    }

    /// A one-line field, with whatever says what it holds at its leading edge.
    static func field<Leading: View, Content: View>(
        trailingInset: CGFloat = 14,
        @ViewBuilder leading: () -> Leading,
        @ViewBuilder content: () -> Content
    ) -> some View {
        HStack(spacing: 10) {
            leading()
            content()
        }
        .textFieldStyle(.plain)
        .scalingFont(size: 16)
        .labelsHidden()
        .padding(.leading, 14)
        .padding(.trailing, trailingInset)
        .frame(minHeight: 46)
        .background(fieldFill, in: fieldShape)
    }

    /// One answer among a few, as a capsule: filled in the app's colour when
    /// it is the answer given, outlined when it is not.
    static func chip<Label: View>(
        isOn: Bool,
        action: @escaping () -> Void,
        @ViewBuilder label: () -> Label
    ) -> some View {
        Button(action: action) {
            label()
                .font(.system(size: 14.5, weight: .medium))
                .foregroundStyle(isOn ? Color.white : Color.primary)
                .padding(.horizontal, 14)
                .padding(.vertical, 9)
                .background(isOn ? Color.solidTint : Color(.systemBackground), in: .capsule)
                .overlay {
                    if !isOn { Capsule().strokeBorder(Color.primary.opacity(0.14), lineWidth: 1) }
                }
                .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isOn ? .isSelected : [])
        .animation(.snappy, value: isOn)
    }

    /// A seat class chip's label: its badge, then its name.
    static func seatClassLabel(_ seatClass: SeatClass, isOn: Bool) -> some View {
        seatClassLabel(badge: seatClass.badge, name: seatClass.label, isOn: isOn)
    }

    /// The same for a class the reader typed, named as typed.
    static func seatClassLabel(typed seatClass: String, isOn: Bool) -> some View {
        seatClassLabel(badge: SeatClass.badge(of: seatClass) ?? Text(verbatim: "?"),
                       name: Text(verbatim: seatClass), isOn: isOn)
    }

    private static func seatClassLabel(badge: Text, name: Text, isOn: Bool) -> some View {
        HStack(spacing: 7) {
            badge
                .font(.system(size: 10, weight: .bold))
                .foregroundStyle(isOn ? Color.solidTint : Color(.systemBackground))
                .padding(.horizontal, 4)
                .frame(minWidth: 18, minHeight: 18)
                .background(isOn ? Color.white : Color.primary, in: .capsule)
            name
        }
    }

    /// A seat class's badge on its own, as a chip draws it unchosen — see
    /// ``SeatClass/badge(of:)``; nothing for none.
    @ViewBuilder
    static func seatClassBadge(_ seatClass: String) -> some View {
        if let badge = SeatClass.badge(of: seatClass) {
            badge
                .font(.system(size: 10, weight: .bold))
                .foregroundStyle(Color(.systemBackground))
                .padding(.horizontal, 4)
                .frame(minWidth: 18, minHeight: 18)
                .background(Color.primary, in: .capsule)
                .accessibilityHidden(true)
        }
    }

    /// A full-width button that adds one more of something, in the app's
    /// colour on a wash of it.
    static func addButton(_ title: LocalizedStringKey, action: @escaping () -> Void) -> some View {
        addButton(Text(title), action: action)
    }

    static func addButton(_ title: Text, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            // Not a `Label`: in a `List` one stands its icon off by the list's
            // own column.
            HStack(spacing: 8) {
                Image(systemName: "plus")
                    .font(.system(size: 13, weight: .bold))
                    .accessibilityHidden(true)
                title
            }
            .font(.system(size: 15, weight: .semibold))
            .foregroundStyle(Color.brandTint)
            .frame(maxWidth: .infinity)
            .frame(height: 46)
            .background(Color.brandTint.opacity(0.09), in: fieldShape)
            .contentShape(fieldShape)
        }
        .buttonStyle(.plain)
    }

    /// A minus and a plus inside a field, stepping a count within its bounds.
    /// An end that would leave the count where it is is not offered.
    static func stepper(_ value: Binding<Int>, in range: ClosedRange<Int>,
                        fewer: Text, more: Text) -> some View {
        HStack(spacing: 0) {
            step(value, by: -1, in: range, symbol: "minus", label: fewer)
            Rectangle()
                .fill(.quaternary)
                .frame(width: 0.5)
                .padding(.vertical, 8)
            step(value, by: 1, in: range, symbol: "plus", label: more)
        }
        .frame(height: 34)
        .background(controlFill, in: .rect(cornerRadius: 10, style: .continuous))
        .shadow(color: .black.opacity(0.1), radius: 1.5, y: 1)
        .sensoryFeedback(.selection, trigger: value.wrappedValue)
    }

    private static func step(_ value: Binding<Int>, by delta: Int, in range: ClosedRange<Int>,
                             symbol: String, label: Text) -> some View {
        let next = min(max(value.wrappedValue + delta, range.lowerBound), range.upperBound)
        let enabled = next != value.wrappedValue
        return Button {
            value.wrappedValue = next
        } label: {
            Image(systemName: symbol)
                .font(.system(size: 12, weight: .bold))
                .foregroundStyle(enabled ? AnyShapeStyle(Color.brandTint) : AnyShapeStyle(.quaternary))
                .frame(width: 40)
                .frame(maxHeight: .infinity)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .accessibilityLabel(label)
    }
}

#Preview {
    Color.clear.sheet(isPresented: .constant(true)) {
        TicketDetailsView(event: PreviewData.events[0],
                          tracking: PreviewData.tracking[PreviewData.events[0].id] ?? Tracking())
            .library(EventStore.preview)
    }
}
