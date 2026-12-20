import SwiftUI

/// The events a round for several is for (``LotteryEntry/shows``), as its
/// cards and its page name them: by the part of their titles that differs —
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

    /// The name of one of the round's shows, by its id, as the round's cards
    /// name it among the others; nil where this device can't name it.
    static func name(of show: Event.ID, in entry: LotteryEntry, from event: Event, store: EventStore) -> String? {
        let shows = events(of: entry, from: event, in: store)
        return zip(shows, names(of: shows)).first { $0.0.id == show }?.1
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
    /// Tokyo / Osaka" for a round whose choices name its shows.
    static func caption(of entry: LotteryEntry, from event: Event, in store: EventStore) -> Text {
        let shows = events(of: entry, from: event, in: store)
        return entry.isPass
            ? Text("Pass · \(summary(of: shows))")
            : Text("Shows · \(names(of: shows).joined(separator: " / "))")
    }

    /// What a choice is for, after its class, on a round for several shows:
    /// " · Tokyo", or nothing for a pass's choice or a round of one event.
    static func choiceSuffix(_ choice: LotteryChoice, in entry: LotteryEntry, from event: Event,
                             store: EventStore) -> String {
        guard entry.spansShows, let show = choice.show,
              let name = name(of: show, in: entry, from: event, store: store)
        else { return "" }
        return " · " + name
    }
}
