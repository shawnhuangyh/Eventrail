import Foundation

/// The events the reader went to around today's date in earlier years — what
/// the Me tab's On This Day card samples and ``OnThisDayView`` lists whole, as
/// `Eventrail.dc.html`'s On This Day board draws them. The board has today's
/// alone, which left most days with none, and one night of two.
///
/// Read off the library alone, as the Passport is, and nothing is kept for
/// it: an event counts where its written day — the day its hall says it fell
/// on, read on the hall's clock as ``Event/localDay`` reads it, not the day
/// the reader's clock puts the instant on — comes round within a few days of
/// today (``CalendarDay/comesRound(near:)``), and the reader went
/// (``EventStore/hasAttended(_:)``: a ticket held, which in an earlier year
/// is a ticket held for a day that is over).
///
/// Takes `tracking` as a closure rather than the store, as ``LotteryList``
/// does, so it stays `nonisolated` and testable with no store behind it.
nonisolated struct OnThisDay {
    /// One event gone to around this day.
    struct Memory: Identifiable {
        let event: Event
        /// How long ago it was, and how far from today it comes round.
        let round: CalendarDay.Round

        /// How many years ago it was — one at the least.
        var yearsAgo: Int { round.years }

        var id: Event.ID { event.id }
    }

    /// Today, on the reader's calendar.
    let day: CalendarDay
    /// Today's first, then by how near today they come round; of those as
    /// near, the most recent year first, in the order they ran.
    let memories: [Memory]

    init(events: some Sequence<Event>, on now: Date = .now, tracking: (Event) -> Tracking) {
        // Counted on the Gregorian calendar whatever the reader's is set to:
        // on the Japanese one a year is an era's, and Heisei 31 is not before
        // Reiwa 8. The reader's zone says which day it is here; each hall's
        // says which day its event fell on.
        let today = CalendarDay(now)
        day = today
        var halls: [TimeZone: Calendar] = [:]
        memories = events
            .compactMap { event -> Memory? in
                let hall = halls[event.timeZone] ?? .gregorian(in: event.timeZone)
                halls[event.timeZone] = hall
                let written = CalendarDay(event.date, in: hall)
                // The day first: it rules out nearly the whole library without
                // reading anybody's record.
                guard let round = written.comesRound(near: today), tracking(event).hasTicket else { return nil }
                return Memory(event: event, round: round)
            }
            .sortedIndirectly {
                (abs($0.round.days), $0.yearsAgo, $0.event.sortDate)
                    < (abs($1.round.days), $1.yearsAgo, $1.event.sortDate)
            }
    }

    /// How many different years the memories come from.
    var years: Int { Set(memories.map(\.yearsAgo)).count }

    /// The start of today, to be printed.
    var date: Date { day.date() }
}
