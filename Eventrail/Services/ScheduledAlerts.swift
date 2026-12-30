import Foundation
import OSLog
import UserNotifications

/// A notification one of the reminder services schedules: what it says, when
/// it comes, and whether one already pending is the same.
///
/// One account of it for all of them — the results days, the openings, the
/// deadlines, the payments and pickups (``LotteryAlert``), the goods sale
/// (``ReminderAlert``), the Live Activity (``ActivityReminder``) and the days
/// gone to something in earlier years (``OnThisDayReminder``) — so a
/// reminder cannot be built one way and compared another. Each says only what
/// is its own.
nonisolated protocol ScheduledAlert {
    var identifier: String { get }
    var title: String { get }
    /// The event it is about, printed under the title.
    var eventTitle: String { get }
    var body: String { get }
    /// Whether it comes through a Focus and stays up.
    var isTimeSensitive: Bool { get }
    /// What it stacks with in Notification Center.
    var thread: String { get }
    /// What a tap is read by.
    var userInfo: [String: String] { get }
    /// Names the buttons under it, or empty for none.
    var category: String { get }
    var trigger: UNNotificationTrigger { get }
    /// The instant it comes at, or nil for one at an hour on whatever clock
    /// the phone keeps. Carried by the request (``momentKey``): a trigger by
    /// interval counts from whenever it is asked, so one already pending
    /// cannot say when it will come.
    var moment: Date? { get }
    /// Whether `trigger`, off a request already pending, is the one this
    /// would be given — the ``moment`` apart, which is compared by itself.
    func comes(with trigger: UNNotificationTrigger?) -> Bool
}

/// Names the moment a pending request comes at — see ``ScheduledAlert/moment``.
nonisolated let momentKey = "moment"

/// One that comes at an instant, wherever the phone is by then: a trigger by
/// interval rather than an hour on whatever clock the phone keeps.
nonisolated protocol MomentAlert: ScheduledAlert {
    var date: Date { get }
}

nonisolated extension MomentAlert {
    var trigger: UNNotificationTrigger { .at(date) }
    var moment: Date? { date }

    func comes(with trigger: UNNotificationTrigger?) -> Bool { trigger is UNTimeIntervalNotificationTrigger }
}

nonisolated extension ScheduledAlert {
    var isTimeSensitive: Bool { false }
    var category: String { "" }

    /// What the request carries: what a tap is read by, and its ``moment``
    /// to the second.
    private var carried: [String: String] {
        guard let moment else { return userInfo }
        return userInfo.merging([momentKey: String(Int(moment.timeIntervalSince1970))]) { own, _ in own }
    }

    private var interruptionLevel: UNNotificationInterruptionLevel {
        isTimeSensitive ? .timeSensitive : .active
    }

    var request: UNNotificationRequest {
        let content = UNMutableNotificationContent()
        content.title = title
        content.subtitle = eventTitle
        content.body = body
        content.sound = .default
        content.interruptionLevel = interruptionLevel
        content.threadIdentifier = thread
        content.userInfo = carried
        content.categoryIdentifier = category
        return UNNotificationRequest(identifier: identifier, content: content, trigger: trigger)
    }

    /// Whether `request` is this one as it would be scheduled now: the same
    /// ``moment`` and kind of trigger (``comes(with:)``), the same words — which change with the
    /// event's title, Settings' clock or the app's language — buttons and
    /// page, and just as urgent.
    func isScheduled(as request: UNNotificationRequest?) -> Bool {
        guard let request, comes(with: request.trigger) else { return false }
        let content = request.content
        return content.title == title
            && content.subtitle == eventTitle
            && content.body == body
            && content.interruptionLevel == interruptionLevel
            && content.categoryIdentifier == category
            && content.userInfo as? [String: String] == carried
    }
}

nonisolated extension UNNotificationTrigger {
    /// Comes at `date`, or a second from now where that has been.
    static func at(_ date: Date) -> UNNotificationTrigger {
        UNTimeIntervalNotificationTrigger(timeInterval: max(1, date.timeIntervalSinceNow), repeats: false)
    }
}

nonisolated extension CalendarDay {
    /// `hour` on this day, on `calendar`'s clock. The day is a Gregorian one
    /// whatever `calendar` counts in.
    func oclock(_ hour: Int, in calendar: Calendar = .current) -> Date? {
        calendar.asGregorian
            .date(from: DateComponents(year: year, month: month, day: day, hour: hour, minute: 0))
    }

    /// The same as a trigger's date, with no zone: it comes at `hour` wherever
    /// the phone is that day.
    ///
    /// Written in `calendar`'s own terms — the phone's, which is what the
    /// system matches a trigger with no calendar against — era and all. The
    /// Gregorian year handed over as it stands was the year 2026 of Reiwa on
    /// a phone set to the Japanese calendar, which no day ever reaches.
    func components(atHour hour: Int, in calendar: Calendar = .current) -> DateComponents {
        guard let moment = oclock(hour, in: calendar) else {
            return DateComponents(year: year, month: month, day: day, hour: hour, minute: 0)
        }
        return calendar.dateComponents([.era, .year, .month, .day, .hour, .minute], from: moment)
    }
}

nonisolated extension UNNotificationTrigger {
    /// Whether it comes at the day and hour of `wanted`, on whatever clock the
    /// phone keeps (``CalendarDay/components(atHour:in:)``).
    func comes(on wanted: DateComponents) -> Bool {
        guard let when = (self as? UNCalendarNotificationTrigger)?.dateComponents else { return false }
        return when.era == wanted.era && when.year == wanted.year && when.month == wanted.month
            && when.day == wanted.day && when.hour == wanted.hour
    }
}

extension UNUserNotificationCenter {
    private static let log = Logger(subsystem: "moe.shawn.Eventrail", category: "reminders")

    /// Whether the system lets the app notify at all.
    func canNotify() async -> Bool {
        await notificationSettings().authorizationStatus.canNotify
    }

    /// Asks the system for the right to notify where nobody has answered yet,
    /// and says whether it asked.
    @discardableResult
    func askIfUnanswered() async -> Bool {
        guard await notificationSettings().authorizationStatus == .notDetermined else { return false }
        do {
            _ = try await requestAuthorization(options: [.alert, .sound])
        } catch {
            Self.log.error("Notifications could not be asked for: \(error.localizedDescription, privacy: .public)")
        }
        return true
    }

    /// Asks as a switch is thrown on, which is the reader asking — and has
    /// Settings told the answer: it reads every switch's refusal off the
    /// results-day reminders'.
    func askAsSwitchedOn() async {
        guard await askIfUnanswered() else { return }
        await LotteryReminders.shared.refreshAuthorization()
    }

    /// What is pending under the names `isOwn` knows made to match `due`,
    /// adding only what differs and taking back what is no longer owed; and
    /// what was already shown taken out of Notification Center, except what
    /// is still `standing` for something.
    func reconcile(_ due: [any ScheduledAlert], standing: Set<String>, isOwn: (String) -> Bool) async {
        let wanted = Set(due.map(\.identifier))
        let pending = await pendingNotificationRequests().filter { isOwn($0.identifier) }
        let gone = pending.map(\.identifier).filter { !wanted.contains($0) }
        if !gone.isEmpty { removePendingNotificationRequests(withIdentifiers: gone) }

        let held = Dictionary(pending.map { ($0.identifier, $0) }) { first, _ in first }
        for alert in due where !alert.isScheduled(as: held[alert.identifier]) {
            do {
                try await add(alert.request)
            } catch {
                Self.log.error("A reminder could not be scheduled: \(error.localizedDescription, privacy: .public)")
            }
        }

        let spent = await deliveredNotifications().map(\.request.identifier)
            .filter { isOwn($0) && !standing.contains($0) }
        if !spent.isEmpty { removeDeliveredNotifications(withIdentifiers: spent) }
    }
}

nonisolated extension UNAuthorizationStatus {
    var canNotify: Bool {
        switch self {
        case .authorized, .provisional, .ephemeral: true
        default: false
        }
    }
}

/// Something done once after a burst of changes rather than once for each — a
/// note typed is a write a keystroke — a moment after the last of them.
///
/// Each run waits for the one before it, cut short, so two never interleave
/// their reads and writes of the same thing.
@MainActor
final class AfterBurst {
    private var pending: Task<Void, Never>?

    func run(after delay: Duration = .seconds(1), _ work: @escaping @MainActor () async -> Void) {
        let previous = pending
        previous?.cancel()
        pending = Task {
            await previous?.value
            try? await Task.sleep(for: delay)
            guard !Task.isCancelled else { return }
            await work()
        }
    }
}
