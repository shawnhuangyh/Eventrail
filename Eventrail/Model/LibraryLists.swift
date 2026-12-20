import Foundation

// How the store's lists (``EventStore/library``, ``EventStore/favorites``) are
// cut and ordered, once for every screen that shows them.

extension Sequence where Element == Event {
    /// The events whose day is over — the library's past, every event the
    /// reader meant to go to, ticket or not. What they went to is the part of
    /// it they held a ticket for (``EventStore/hasAttended(_:)``).
    var past: [Event] { filter { !$0.isUpcoming } }

    /// Upcoming first, soonest first, and then the past, most recent first —
    /// the order the favourites are listed in, the same the library uses.
    func upcomingFirst() -> [Event] {
        let upcoming = filter(\.isUpcoming).sortedIndirectly { $0.sortDate < $1.sortDate }
        let past = filter { !$0.isUpcoming }.sortedIndirectly { $0.sortDate > $1.sortDate }
        return upcoming + past
    }
}

extension EventGroup {
    /// One list broken down the way the sheet says: the half the filter
    /// picks, grouped by month or under the first performer billed, the
    /// performers ``filedByName(_:)`` — a listing prints no reading for a
    /// bill, so each name as the device reads it.
    static func groups(of pool: some Sequence<Event>, filter: LibraryFilter,
                       grouping: Grouping) -> [EventGroup] {
        let events = filter.rows(of: pool)
        switch grouping {
        case .date:
            return byMonth(events)
        case .performer:
            var buckets: [String: [Event]] = [:]
            for event in events { buckets[event.artist, default: []].append(event) }
            return filedByName(buckets.map { (EventGroup(id: $0.key, label: $0.key, events: $0.value), nil) })
        }
    }
}
