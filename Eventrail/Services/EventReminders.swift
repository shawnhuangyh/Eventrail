import Foundation
import Observation
import UserNotifications

/// A notification ahead of a time of the goods sale the reader wrote down for
/// an event (``EventReminder``) — as long ahead as Settings says for every one
/// (``goodsLead``). Tapped, it opens the event's sheet, where the queue tickets
/// are.
///
/// Scheduled as ``LotteryReminders`` schedules: from ``RootView``, from the
/// library as it stands, adding only what differs and taking back what no
/// longer applies. Local, so each device schedules its own, and a time written
/// on the phone comes to the iPad too unless its switch is off. The soonest
/// ``ReminderAlert/limit`` only: iOS keeps an app's 64 soonest, shared with the
/// results-day and Live Activity reminders.
///
/// **Asked for at the moment it is wanted**: on the checkmark that saves a
/// reminder with a notification to come (``askIfNeeded(for:at:)``), or as the
/// switch is turned back on — never at launch.
@MainActor
@Observable
final class EventReminders {
    static let shared = EventReminders()

    /// The per-device preference in `UserDefaults`, as the results-day
    /// reminders' is.
    static let storageKey = "eventRemindersEnabled"

    /// Whether this device reminds the reader. On until they turn it off: a
    /// time saved with an alert is the reader asking to hear about it.
    var isEnabled: Bool {
        didSet {
            guard isEnabled != oldValue else { return }
            UserDefaults.standard.set(isEnabled, forKey: Self.storageKey)
            Task {
                if isEnabled { await center.askIfUnanswered() }
                rescheduleSoon()
            }
        }
    }

    /// How many minutes before a time of the goods sale its notification
    /// comes — one answer for every time, an hour until the reader picks
    /// another; nil for none. Per device, as the switch is
    /// (``goodsLeadKey``), and governed by it.
    var goodsLead: Int? {
        didSet {
            guard goodsLead != oldValue else { return }
            ReminderLead.store(goodsLead, forKey: Self.goodsLeadKey)
            rescheduleSoon()
        }
    }

    static let goodsLeadKey = "goodsSaleLead"
    /// An hour: long enough to get to the hall for the queue.
    static let defaultGoodsLead = 60
    /// What Settings offers: an event reminder's leads, At the Time
    /// included, since the sale opening is worth hearing about as it opens.
    static let goodsLeads = ReminderLead.choices

    /// The event a tapped reminder named, until ``RootView`` opens it. Handed
    /// over by ``LotteryReminders``, the app's one notification delegate.
    var opened: Event.ID?

    @ObservationIgnored private let center = UNUserNotificationCenter.current()
    @ObservationIgnored private weak var store: EventStore?
    @ObservationIgnored private let scheduling = AfterBurst()

    private init() {
        isEnabled = UserDefaults.standard.object(forKey: Self.storageKey) as? Bool ?? true
        goodsLead = ReminderLead.stored(forKey: Self.goodsLeadKey, default: Self.defaultGoodsLead)
    }

    /// Brings what is scheduled into line with `store` a second from now —
    /// once after a burst of edits rather than once for each
    /// (``AfterBurst``).
    func schedule(from store: EventStore) {
        self.store = store
        scheduling.run { [weak self] in await self?.reconcile() }
    }

    private func rescheduleSoon() {
        if let store { schedule(from: store) }
    }

    /// Asks the system for the right to notify, where nobody has answered yet
    /// and `reminder` has a notification to come.
    func askIfNeeded(for reminder: EventReminder, at event: Event) {
        guard isEnabled, let goodsLead,
              ReminderAlert(reminder: reminder, event: event, lead: goodsLead) != nil
        else { return }
        Task { if await center.askIfUnanswered() { rescheduleSoon() } }
    }

    /// What is pending made to match the library, and a reminder already
    /// shown taken out of Notification Center once its time has been taken
    /// out or its event has gone.
    private func reconcile() async {
        guard let store else { return }
        let canNotify = await center.canNotify()
        let events = store.upcoming
        let due = isEnabled && canNotify
            ? goodsLead.map {
                ReminderAlert.due(in: events, tracking: store.tracking(for:), lead: $0, clock: TimeDisplay.stored)
            } ?? []
            : []
        // One whose time has been taken off, or folded into another, has
        // nothing left to say.
        let standing = Set(events.flatMap { event in
            let record = store.tracking(for: event)
            return ReminderKind.goods.compactMap(record.goodsReminder)
                .map { ReminderAlert.identifier(of: $0.id, at: event.id) }
        })
        await center.reconcile(due, standing: standing) { $0.hasPrefix(ReminderAlert.prefix) }
    }
}

/// One notification for one time of the goods sale: what it is about, and
/// when it comes.
nonisolated struct ReminderAlert: MomentAlert, Hashable {
    let eventID: Event.ID
    let reminderID: EventReminder.ID
    let eventTitle: String
    let title: String
    let body: String
    /// When it comes: the time, less the lead.
    let date: Date
    /// Whether it comes through a Focus and stays up: a queue an hour away is
    /// missed for good if it waits for the Focus to end. One a day ahead
    /// (``calmLead``) can wait, and asking iOS to treat it as urgent is what
    /// leads iOS to suggest the reader turn the whole thing off.
    let isTimeSensitive: Bool

    /// How many are scheduled at once, the soonest first: what iOS's 64
    /// leaves beside ``LotteryReminder/limit``, ``ActivityReminder/limit`` and
    /// ``OnThisDayReminder/limit``.
    /// The ones past these are scheduled as the earlier ones are delivered
    /// and the app next opens.
    static let limit = 20
    /// From how many minutes ahead a notification is no longer urgent.
    static let calmLead = 24 * 60

    static let prefix = "eventReminder."
    static let eventKey = "event"
    static let reminderKey = "reminder"

    /// The notification owed for `reminder` on `event` at `now`, `lead`
    /// minutes ahead and printed on `clock`: nil where it is no time of the
    /// goods sale, its moment has been, or it falls past the event's day
    /// (``Event/holds(_:)``). So nothing comes for an event gone by, and
    /// nothing is left scheduled to come after an event moved to an earlier
    /// day is over, with no way for the app to take it back.
    init?(reminder: EventReminder, event: Event, lead: Int, clock: TimeDisplay = .venue, at now: Date = .now) {
        let date = reminder.date(in: event.timeZone).addingTimeInterval(-Double(lead) * 60)
        guard let kind = reminder.goodsKind, event.holds(reminder), date > now else { return nil }
        eventID = event.id
        reminderID = reminder.id
        eventTitle = event.title
        title = kind.label
        let time = event.printedTime(of: reminder, on: clock)
        body = lead > 0 ? "\(time) · \(ReminderLead.label(of: lead))" : time
        self.date = date
        isTimeSensitive = lead < Self.calmLead
    }

    /// The notifications owed: the times of the goods sale on each of
    /// `events` with one to come, `lead` minutes ahead, the soonest first, up
    /// to ``limit``.
    static func due(in events: [Event], tracking: (Event) -> Tracking, lead: Int, clock: TimeDisplay = .venue,
                    at now: Date = .now) -> [ReminderAlert] {
        var owed: [ReminderAlert] = []
        for event in events {
            let record = tracking(event)
            for reminder in ReminderKind.goods.compactMap(record.goodsReminder) {
                if let alert = ReminderAlert(reminder: reminder, event: event, lead: lead, clock: clock, at: now) {
                    owed.append(alert)
                }
            }
        }
        owed.sort { $0.date != $1.date ? $0.date < $1.date : $0.identifier < $1.identifier }
        return Array(owed.prefix(limit))
    }

    static func identifier(of reminder: EventReminder.ID, at event: Event.ID) -> String {
        "\(prefix)\(event).\(reminder.uuidString)"
    }

    var identifier: String { Self.identifier(of: reminderID, at: eventID) }

    /// One event's stack together, however many times its day has.
    var thread: String { "event-reminders-\(eventID)" }
    var userInfo: [String: String] { [Self.eventKey: eventID, Self.reminderKey: reminderID.uuidString] }
}

nonisolated extension Event {
    /// Whether `reminder` falls by the end of this event's day: as late as one
    /// can be written (``EventReminderView``). An event moved to an earlier day
    /// leaves its reminders where they were written, and they stay to be read.
    func holds(_ reminder: EventReminder) -> Bool {
        reminder.date(in: timeZone) < dayEnds
    }

    /// When `reminder` falls, as it is printed on `clock`: the time alone on
    /// the day the event is printed on, and with its date on any other.
    func printedTime(of reminder: EventReminder, on clock: TimeDisplay) -> String {
        let date = reminder.date(in: timeZone)
        // The reader's clock whether or not the event has a time to move onto
        // it: this one has.
        let zone = clock == .local ? TimeZone.current : timeZone
        let shown = shown(on: clock)
        let eventDay = CalendarDay(shown.date, in: .gregorian(in: shown.timeZone))
        guard CalendarDay(date, in: .gregorian(in: zone)) == eventDay else {
            return date.formatted(.gregorian(in: zone).month().day().hour().minute())
        }
        var style = Date.FormatStyle(date: .omitted, time: .shortened)
        style.timeZone = zone
        return date.formatted(style)
    }
}
