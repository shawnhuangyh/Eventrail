import Foundation
import OSLog
import UserNotifications

/// A notification one of the reminder services schedules: what it says, when
/// it comes, and whether one already pending is the same.
///
/// One account of it for all of them — the results days, the openings, the
/// deadlines, the payments and pickups (``LotteryAlert``), the goods sale
/// (``ReminderAlert``) and the Live Activity (``ActivityReminder``) — so a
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
    /// Whether `trigger`, off a request already pending, comes when this does.
    func comes(with trigger: UNNotificationTrigger?) -> Bool
}

/// One that comes at an instant, wherever the phone is by then: a trigger by
/// interval rather than an hour on whatever clock the phone keeps.
nonisolated protocol MomentAlert: ScheduledAlert {
    var date: Date { get }
}

nonisolated extension MomentAlert {
    var trigger: UNNotificationTrigger { .at(date) }

    func comes(with trigger: UNNotificationTrigger?) -> Bool { trigger.comes(at: date) }
}

nonisolated extension ScheduledAlert {
    var isTimeSensitive: Bool { false }
    var category: String { "" }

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
        content.userInfo = userInfo
        content.categoryIdentifier = category
        return UNNotificationRequest(identifier: identifier, content: content, trigger: trigger)
    }

    /// Whether `request` is this one as it would be scheduled now: the same
    /// moment (``comes(with:)``), the same words — which change with the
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
            && content.userInfo as? [String: String] == userInfo
    }
}

nonisolated extension UNNotificationTrigger {
    /// Comes at `date`, or a second from now where that has been.
    static func at(_ date: Date) -> UNNotificationTrigger {
        UNTimeIntervalNotificationTrigger(timeInterval: max(1, date.timeIntervalSinceNow), repeats: false)
    }
}

nonisolated extension UNNotificationTrigger? {
    /// Whether it comes within a minute of `date`: an interval is counted
    /// from the moment it was asked for, so it never lands twice on the same
    /// one.
    func comes(at date: Date) -> Bool {
        guard let next = (self as? UNTimeIntervalNotificationTrigger)?.nextTriggerDate() else { return false }
        return abs(next.timeIntervalSince(date)) < 60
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
