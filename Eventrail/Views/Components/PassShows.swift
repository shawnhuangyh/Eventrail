import SwiftUI

/// The events a round for several is for (``LotteryEntry/shows``) and its
/// groups (``LotteryEntry/groups``), as its cards and its page name them: a
/// show by the part of its title that differs —
/// DAY1, DAY2 — or, where the titles don't differ so, by their days.
enum PassShows {
    /// The round's events this device can name, by date: `event`, the one it
    /// is opened from, and every other the library or a search holds.
    static func events(of entry: LotteryEntry, from event: Event, in store: EventStore) -> [Event] {
        let ids = entry.spansShows ? entry.shows : [event.id]
        return ids.compactMap { $0 == event.id ? event : store.event(id: $0) }
            .sortedIndirectly { $0.sortDate != $1.sortDate ? $0.sortDate < $1.sortDate : $0.id < $1.id }
    }

    /// Each event's name, in the order given.
    static func names(of events: [Event]) -> [String] {
        ShowNames.labels(of: events.map(\.title)) ?? events.map(day(of:))
    }

    /// Something a round can be applied for: one of its shows, or a pass for
    /// every one of them.
    struct Target: Identifiable {
        /// The show's id, or ``LotteryGroup/pass``.
        let id: String
        let name: String
        /// The show; nil for the pass.
        let show: Event?
    }

    /// What each group of the round can be for (``LotteryGroup/show``): its
    /// shows by date, then, on one for several, the pass.
    static func targets(of entry: LotteryEntry, from event: Event, in store: EventStore) -> [Target] {
        let shows = events(of: entry, from: event, in: store)
        let named = zip(shows, names(of: shows)).map { Target(id: $0.id, name: $1, show: $0) }
        guard entry.spansShows else { return named }
        return named + [Target(id: LotteryGroup.pass, name: String(localized: "Pass"), show: nil)]
    }

    /// A group of a round, as its page, its codes and its card name it.
    struct Group: Identifiable {
        let id: LotteryGroup.ID
        /// "Group 2", by its place on the round.
        let number: String
        /// What it is for among the round's shows — "DAY1", "Pass" — and nil
        /// on a round of one event.
        let place: String?
        /// ``place`` and its classes, "DAY1 S席/一般席"; the number where there
        /// is neither. No two of a round's are the same.
        let name: String
        /// The show it is for; nil for a pass.
        let show: Event?
    }

    /// The round's groups in order (``LotteryEntry/groups``); one of one
    /// group is that alone, under the event's id, as its codes have it
    /// (``SerialCode/groups``).
    static func groups(of entry: LotteryEntry, from event: Event, in store: EventStore) -> [Group] {
        let targets = targets(of: entry, from: event, in: store)
        let held = entry.groups.isEmpty
            ? [LotteryGroup(id: event.id, show: event.id, choices: entry.choices)] : entry.groups
        var named: [String: Int] = [:]
        return held.enumerated().map { index, group in
            let target = targets.first { $0.id == group.show }
            let number = String(localized: "Group \(index + 1)")
            let place = entry.spansShows ? target?.name ?? "—" : nil
            let classes = group.choices.map(\.seatClass).filter { !$0.isEmpty }
                .map { SeatClass(rawValue: $0)?.name ?? $0 }.joined(separator: "/")
            var name = [place, classes.isEmpty ? nil : classes].compactMap(\.self).joined(separator: " ")
            if name.isEmpty { name = number }
            let same = named[name, default: 0] + 1
            named[name] = same
            return Group(id: group.id, number: number, place: place, name: same == 1 ? name : "\(name) (\(same))",
                         show: target?.show)
        }
    }

    /// Puts the round's groups in the order of their shows' dates, the
    /// passes last (``LotteryEntry/orderGroups(by:)``).
    static func order(_ entry: inout LotteryEntry, from event: Event, in store: EventStore) {
        entry.orderGroups(by: targets(of: entry, from: event, in: store).map(\.id))
    }

    /// "Apr 29" — the day on the hall's calendar.
    static func day(of event: Event) -> String {
        var style = Date.FormatStyle.dateTime.month(.abbreviated).day()
        style.timeZone = event.timeZone
        style.calendar = .gregorian(in: event.timeZone)
        return event.date.formatted(style)
    }

    /// "DAY1 + DAY2".
    static func summary(of events: [Event]) -> String {
        names(of: events).joined(separator: " + ")
    }

    /// "Pass · DAY1 + DAY2" for a pass (``LotteryEntry/isPass``), "Shows ·
    /// DAY1 / DAY2" for any other round for several, the pass among them
    /// where it was applied for too.
    static func caption(of entry: LotteryEntry, from event: Event, in store: EventStore) -> Text {
        if entry.isPass { return Text("Pass · \(summary(of: events(of: entry, from: event, in: store)))") }
        let applied = Set(entry.groups.map(\.show))
        let names = targets(of: entry, from: event, in: store).filter { applied.contains($0.id) }.map(\.name)
        return Text("Shows · \(names.joined(separator: " / "))")
    }
}
