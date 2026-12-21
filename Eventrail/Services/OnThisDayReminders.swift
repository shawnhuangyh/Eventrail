import Foundation
import Observation
import UserNotifications

/// A notification on a day the reader went to something in an earlier year,
/// at ten that morning: how long ago it was, and what. Tapped, it opens On
/// This Day (``OnThisDayView``), where the ticket, the note and the set list
/// to play again are.
///
/// **On the day itself, and once a day.** The screen lists the days around
/// today as well (``CalendarDay/memoryReach``), which said each would be a
/// week of notifications for one tour.
///
/// Scheduled as ``ActivityReminders`` schedules: from ``RootView``, from the
/// library as it stands, adding only what differs and taking back what no
/// longer applies. The soonest ``OnThisDayReminder/limit`` only, the ones past
/// these as the app next opens.
///
/// **On until the reader turns it off**, per device, and never asked for by
/// itself: it comes where the reader has already let the app notify them.
/// Nothing asks the system for it but the switch turned back on.
@MainActor
@Observable
final class OnThisDayReminders {
    static let shared = OnThisDayReminders()

    /// The per-device preference in `UserDefaults`.
    static let storageKey = "onThisDayRemindersEnabled"

    /// Whether this device reminds the reader. On until they turn it off.
    var isEnabled: Bool {
        didSet {
            guard isEnabled != oldValue else { return }
            UserDefaults.standard.set(isEnabled, forKey: Self.storageKey)
            Task {
                if isEnabled, await center.askIfUnanswered() {
                    // Settings reads every switch's refusal off the
                    // results-day reminders'.
                    await LotteryReminders.shared.refreshAuthorization()
                }
                if let store { schedule(from: store) }
            }
        }
    }

    /// Whether a reminder was tapped, until ``RootView`` opens the screen.
    /// Handed over by ``LotteryReminders``, the app's one notification
    /// delegate.
    var isOpened = false

    @ObservationIgnored private let center = UNUserNotificationCenter.current()
    @ObservationIgnored private weak var store: EventStore?
    @ObservationIgnored private let scheduling = AfterBurst()

    private init() {
        isEnabled = UserDefaults.standard.object(forKey: Self.storageKey) as? Bool ?? true
    }

    /// Brings what is scheduled into line with `store` a second from now —
    /// once after a burst of edits rather than once for each
    /// (``AfterBurst``).
    func schedule(from store: EventStore) {
        self.store = store
        scheduling.run { [weak self] in await self?.reconcile() }
    }

    private func reconcile() async {
        let canNotify = await center.canNotify()
        guard let store else { return }
        let attended = store.attended
        await center.reconcile(isEnabled && canNotify ? OnThisDayReminder.due(in: attended) : [],
                               standing: OnThisDayReminder.standing(in: attended)) {
            $0.hasPrefix(OnThisDayReminder.prefix)
        }
    }
}

/// One day's reminder: the day it comes on, and what the reader went to on it.
nonisolated struct OnThisDayReminder: ScheduledAlert, Hashable {
    let day: CalendarDay
    /// The most recent of the day's events, and how many years ago it was.
    let eventTitle: String
    let years: Int
    /// How many the reader went to on the day, over every year.
    let count: Int

    /// The hour it comes at, on the reader's clock: a morning's, well clear
    /// of the results days' eight in the evening.
    static let hour = 10
    /// How many are scheduled at once, the soonest first: what iOS's 64
    /// leaves beside ``LotteryReminder/limit``, ``ReminderAlert/limit`` and
    /// ``ActivityReminder/limit``.
    static let limit = 4

    static let prefix = "onThisDay."

    /// An event gone to, and the day its hall says it fell on.
    private typealias Dated = (event: Event, day: CalendarDay)

    private static func dated(_ attended: [Event]) -> [Dated] {
        attended.map { ($0, CalendarDay($0.date, in: .gregorian(in: $0.timeZone))) }
    }

    /// Nil on a day nothing was gone to in an earlier year.
    private init?(on day: CalendarDay, of attended: [Dated]) {
        let memories = attended.compactMap { event, written -> (event: Event, years: Int)? in
            guard let round = written.comesRound(near: day), round.days == 0 else { return nil }
            return (event, round.years)
        }
        guard let latest = memories.min(by: {
            ($0.years, $0.event.sortDate) < ($1.years, $1.event.sortDate)
        }) else { return nil }
        self.init(day: day, eventTitle: latest.event.title, years: latest.years, count: memories.count)
    }

    init(day: CalendarDay, eventTitle: String, years: Int, count: Int) {
        self.day = day
        self.eventTitle = eventTitle
        self.years = years
        self.count = count
    }

    /// The reminders owed the events in `attended`: one for each day one
    /// comes round on whose hour is still to come on `calendar`'s clock, the
    /// soonest first, up to ``limit``.
    static func due(in attended: [Event], asOf now: Date = .now, calendar: Calendar = .current) -> [OnThisDayReminder] {
        let dated = dated(attended)
        let today = CalendarDay(now, in: calendar)
        let isAhead = today.oclock(hour, in: calendar).map { $0 > now } ?? false
        let first = isAhead ? today : today.adding(days: 1)
        return Set(dated.compactMap { $0.day.comingRound(from: first) })
            .sorted()
            .prefix(limit)
            .compactMap { OnThisDayReminder(on: $0, of: dated) }
    }

    /// The ones already shown that still have something to open: the screen
    /// lists a day's events for a few days after it.
    static func standing(in attended: [Event], asOf now: Date = .now, calendar: Calendar = .current) -> Set<String> {
        let dated = dated(attended)
        let today = CalendarDay(now, in: calendar)
        return Set((0 ... CalendarDay.memoryReach).compactMap {
            OnThisDayReminder(on: today.adding(days: -$0), of: dated)?.identifier
        })
    }

    var identifier: String { Self.prefix + day.text }
    var thread: String { "on-this-day" }
    /// A tap opens the screen, whichever day it is for.
    var userInfo: [String: String] { [:] }

    /// At ten wherever the phone is that morning.
    var trigger: UNNotificationTrigger {
        UNCalendarNotificationTrigger(dateMatching: day.components(atHour: Self.hour), repeats: false)
    }

    var moment: Date? { nil }

    func comes(with trigger: UNNotificationTrigger?) -> Bool {
        trigger?.comes(on: day.components(atHour: Self.hour)) ?? false
    }

    var title: String {
        String(localized: "\(years) years ago today",
               comment: "A notification's title, on the day of the year the reader went to an event in an earlier year. The event's title is under it.")
    }

    var body: String {
        guard count > 1 else {
            return String(localized: "Tap to look back.",
                          comment: "A notification's text, under the title of an event the reader went to on this day in an earlier year.")
        }
        return String(localized: "You went to \(count) events on this day. Tap to look back.",
                      comment: "A notification's text, where the reader went to several events on this day in earlier years. Always two or more.")
    }
}
