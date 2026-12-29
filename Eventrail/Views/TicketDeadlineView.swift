import SwiftUI

/// A step of a won round's ticket — when it is paid by, or from when it can
/// be picked up — as `TodoAdd.dc.html` draws it: which of the two, when, and
/// what is owed, where and on which page. Written from a won round's card on
/// Tickets or from its line on the event's sheet (Add Payment Deadline), or changed
/// from a to-do's sheet, which also adds the step not written yet.
///
/// It writes the round's own ``LotteryEntry/payment`` or
/// ``LotteryEntry/pickup`` and nothing else. Holds a copy, as ``EventReminderView``
/// does: the checkmark writes it, the X asks first where that throws
/// something away. The time is asked on the hall's clock, which is the one a
/// play guide's notice prints it on; how long before it to hear is Settings'
/// to say (``LotteryReminders/deadlineLead``).
///
/// **Nothing here is read or worked out**: the reader copies it from the
/// notice — see ``TicketMoment``.
struct TicketDeadlineView: View {
    @Environment(EventStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    /// What an amount with no currency of its own starts in — see ``Currencies/storageKey``.
    @AppStorage(Currencies.storageKey) private var defaultCurrency = Currencies.yen

    private let event: Event
    private let entryID: LotteryEntry.ID
    /// Whether the step is written for the first time, with nothing to delete.
    private let isNew: Bool
    /// Whether which of the two it is can still be chosen: a new one, on a
    /// round with neither written.
    private let canChooseStage: Bool

    @State private var stage: TicketStage
    @State private var draft: TicketMoment
    @State private var amount: Decimal?
    @State private var place: String
    @State private var page: String
    @State private var isPickingDay = false
    @State private var pickedDay = Date.now
    @State private var isConfirmingDiscard = false
    /// The step as the form opened on it, to tell whether anything changed.
    private let opened: TicketMoment
    /// Handed the way to put the step back, once it is deleted here.
    private let removed: (RemovalUndo) -> Void

    /// Where a ticket is usually paid for and issued in Japan, offered ready
    /// written, as they are printed.
    private static let places = ["セブン-イレブン", "ファミリーマート", "ローソン", TicketMoment.card]

    /// A new step for `entry` on `event`, a round won with neither written —
    /// starting on `stage`.
    init(event: Event, entry: LotteryEntry, adding stage: TicketStage) {
        let moment = TicketMoment(day: CalendarDay(event.date, in: .gregorian(in: event.timeZone)))
        self.event = event
        entryID = entry.id
        isNew = true
        canChooseStage = TicketStage.allCases.allSatisfy { entry[$0] == nil }
        opened = moment
        removed = { _ in }
        _stage = State(initialValue: stage)
        _draft = State(initialValue: moment)
        _amount = State(initialValue: nil)
        _place = State(initialValue: "")
        _page = State(initialValue: "")
    }

    /// `entry`'s `stage` on `event`, to be changed.
    init(event: Event, entry: LotteryEntry, editing stage: TicketStage, removed: @escaping (RemovalUndo) -> Void) {
        let moment = entry[stage] ?? TicketMoment(day: CalendarDay(event.date, in: .gregorian(in: event.timeZone)))
        self.event = event
        entryID = entry.id
        isNew = false
        canChooseStage = false
        opened = moment
        self.removed = removed
        _stage = State(initialValue: stage)
        _draft = State(initialValue: moment)
        _amount = State(initialValue: moment.owed?.amount)
        _place = State(initialValue: moment.payAt ?? "")
        _page = State(initialValue: moment.link?.absoluteString ?? "")
    }

    /// A step's name, as a section and a row print it.
    static func title(of stage: TicketStage) -> Text {
        switch stage {
        case .payment: Text("Payment Deadline")
        case .pickup: Text("Ticket Pickup")
        }
    }

    private var tracking: Tracking { store.tracking(for: event) }

    /// The currency an amount is asked in: the one it was written in, then
    /// the ticket's own, then the reader's default.
    private var currency: String {
        draft.currency ?? (tracking.currency.isEmpty ? defaultCurrency : tracking.currency)
    }

    /// The page as it would be kept: a web page, or nothing — read as the
    /// goods sale's notice is (``QRCodeLink/link(typed:)``), so an order's
    /// page pasted from a play guide's mail with its words around it is
    /// found among them.
    private var link: URL? {
        let typed = page.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !typed.isEmpty else { return nil }
        return QRCodeLink.link(typed: typed)
    }

    private var isPageUnreadable: Bool {
        !page.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && link == nil
    }

    private var settled: TicketMoment {
        var moment = draft
        moment.owed = stage == .payment ? amount.map { Money(amount: $0, currency: currency) } : nil
        moment.payAt = TicketMoment.typedPlace(place)
        moment.link = link
        return moment
    }

    private func save() {
        let moment = settled
        let record = tracking.updatingLottery(entryID) { entry in
            // What was said of it before — reached, given up — stays.
            var written = moment
            written.done = entry[stage]?.done
            written.missed = entry[stage]?.missed
            // Paid by card, it was paid as it was won (Shawn): the win is the
            // ticket, and nothing is left to pay by the day.
            if stage == .payment, written.isByCard, written.done == nil { written.done = .now }
            entry[stage] = written
        }
        store.setTracking(record, for: event)
        // The moment to ask whether the reader wants to hear about it — on
        // the checkmark, since a sheet put away with its X undoes it.
        LotteryReminders.shared.askIfNeeded(for: record.draws.filter { $0.id == entryID }, of: event)
        dismiss()
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    if canChooseStage { kindSection }
                    whenSection
                    placeSection
                    pageSection
                    if !isNew { deleteButton }
                }
                .padding(.horizontal, 16)
                .padding(.top, 4)
                .padding(.bottom, 40)
            }
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle(isNew ? Text("New Deadline") : Self.title(of: stage))
            .navigationBarTitleDisplayMode(.inline)
            .padNavigationBarOnMac()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", systemImage: "xmark") {
                        if settled != opened { isConfirmingDiscard = true } else { dismiss() }
                    }
                    .tint(.primary)
                    .keyboardShortcut(isPickingDay ? nil : .cancelAction)
                    .confirmationDialog(isNew ? Text("Discard this deadline?") : Text("Discard your changes?"),
                                        isPresented: $isConfirmingDiscard, titleVisibility: .visible) {
                        Button(role: .destructive) {
                            dismiss()
                        } label: {
                            isNew ? Text("Discard Deadline") : Text("Discard Changes")
                        }
                        Button("Keep Editing", role: .cancel) {}
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(role: .confirm, action: save)
                        .tint(.solidTint)
                        .disabled(isPageUnreadable)
                }
            }
        }
        .interactiveDismissDisabled(settled != opened)
        .opensFromOutside()
    }

    // MARK: - Which step

    private var kindSection: some View {
        TicketForm.section("Deadline") {
            HStack(spacing: 8) {
                ForEach(TicketStage.allCases) { option in
                    kindTile(option)
                }
            }
        }
    }

    private func kindTile(_ option: TicketStage) -> some View {
        let isOn = stage == option
        let kind: TicketTodo.Kind = option == .payment ? .pay : .pickUp
        let fill: Color = option == .payment ? .solidTicket : .solidWon
        return Button {
            withAnimation(.snappy) { stage = option }
        } label: {
            VStack(spacing: 6) {
                Image(systemName: TicketTodoText.symbol(of: kind))
                    .font(.system(size: 18, weight: .medium))
                Self.title(of: option)
                    .font(.system(size: 12, weight: .semibold))
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
                    .minimumScaleFactor(0.8)
            }
            .foregroundStyle(isOn ? AnyShapeStyle(.white) : AnyShapeStyle(.secondary))
            .frame(maxWidth: .infinity)
            .frame(minHeight: 70)
            .padding(.horizontal, 4)
            .background(isOn ? AnyShapeStyle(fill) : AnyShapeStyle(TicketForm.fieldFill),
                        in: .rect(cornerRadius: 16, style: .continuous))
            .contentShape(.rect(cornerRadius: 16, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }

    // MARK: - When

    /// The day and, beside it, the time where the notice gives one — one row,
    /// as the round's own page asks it (``LotteryEntryView``).
    private var whenSection: some View {
        TicketForm.section(isNew ? "When" : "Date") {
            Text(verbatim: LotteryText.relative(draft.day))
                .scalingFont(size: 13, weight: .medium)
                .monospacedDigit()
                .foregroundStyle(.secondary)
        } content: {
            TicketForm.field(symbol: "calendar", trailingInset: draft.minute == nil ? 14 : 6) {
                Button {
                    pickedDay = min(draft.day.date(), lastDay)
                    isPickingDay = true
                } label: {
                    Text(verbatim: LotteryText.long(draft.day))
                        .monospacedDigit()
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                        .frame(maxWidth: .infinity, minHeight: 46, alignment: .leading)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .popover(isPresented: $isPickingDay) { dayPicker }
                WallClockTimeField(day: draft.day, minute: $draft.minute, zone: event.timeZone,
                                   adding: stage.dayAloneMinute)
            }
            if draft.minute != nil {
                VenueTimeNote(event: event)
                    .frame(maxWidth: .infinity, alignment: .trailing)
            }
        }
    }

    /// The last moment of the day the calendar goes up to: the show's own, or
    /// for a pass the last of its shows', since nothing is scheduled past it
    /// (``LotteryEntry/lastDay(on:named:)``).
    private var lastDay: Date {
        let entry = tracking.draws.first { $0.id == entryID }
        guard let day = entry.map({ $0.lastDay(on: event, named: store.event(id:)) }) ?? event.localDay
        else { return .distantFuture }
        return Calendar.gregorian().date(byAdding: .day, value: 1, to: day)?.addingTimeInterval(-1) ?? .distantFuture
    }

    /// A calendar up to ``lastDay``, with a checkmark under it that only
    /// closes it: there is always a day, and one tapped is taken at once.
    private var dayPicker: some View {
        DayPickerPopover {
            isPickingDay = false
        } calendar: {
            DatePicker("Date", selection: Binding(
                get: { pickedDay },
                set: { date in
                    pickedDay = date
                    draft.day = CalendarDay(date)
                }
            ), in: Date.distantPast...lastDay, displayedComponents: .date)
        }
    }

    // MARK: - What is owed, where, and the page for it

    private var placeSection: some View {
        TicketForm.section(stage == .payment ? "Payment" : "Ticket Pickup") {
            if stage == .payment {
                TicketForm.field {
                    Text(verbatim: Currencies.symbol(of: currency))
                        .scalingFont(size: 15)
                        .foregroundStyle(.secondary)
                        .frame(width: 20)
                } content: {
                    TextField("Amount", value: $amount, format: .money(in: currency), prompt: Text("Amount"))
                        .keyboardType(Currencies.fractionDigits(of: currency) > 0 ? .decimalPad : .numberPad)
                        .monospacedDigit()
                    Text(verbatim: currency)
                        .scalingFont(size: 13)
                        .foregroundStyle(.secondary)
                }
            }
            TicketForm.field(symbol: "storefront", trailingInset: 6) {
                TextField("Where", text: $place,
                          prompt: stage == .payment ? Text("Pay At") : Text("Pick Up At"))
                    .submitLabel(.done)
                Menu {
                    ForEach(Self.places, id: \.self) { option in
                        Button(option) { place = option }
                    }
                } label: {
                    Image(systemName: "chevron.up.chevron.down")
                        .scalingFont(size: 12, weight: .semibold)
                        .foregroundStyle(Color.brandTint)
                        .frame(width: 34, height: 34)
                        .contentShape(.rect)
                }
                .accessibilityLabel(Text("Suggestions"))
            }
        }
    }

    private var pageSection: some View {
        TicketForm.section("Page") {
            TicketForm.field(symbol: "link") {
                TextField("Page", text: $page, prompt: Text(verbatim: "https://"))
                    .keyboardType(.URL)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .submitLabel(.done)
            }
            if isPageUnreadable {
                Text("That isn’t a web address.")
                    .scalingFont(size: 12.5, weight: .medium)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    /// Not asked about first, as a reminder's own delete is not: the to-do's
    /// sheet offers it back.
    private var deleteButton: some View {
        Button(role: .destructive) {
            let store = store, event = event, entryID = entryID, stage = stage, gone = opened
            store.setTracking(tracking.updatingLottery(entryID) { $0[stage] = nil }, for: event)
            removed(RemovalUndo("Deadline deleted") { store.putBack(gone, as: stage, of: entryID, on: event) })
            dismiss()
        } label: {
            Label("Delete Deadline", systemImage: "trash")
                .scalingFont(size: 15, weight: .semibold)
                .frame(maxWidth: .infinity)
                .frame(minHeight: 34)
        }
        .buttonStyle(.bordered)
        .tint(.red)
    }
}
