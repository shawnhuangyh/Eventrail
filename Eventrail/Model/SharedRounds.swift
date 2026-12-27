import Foundation

/// Passes — 2DAYS通しチケット, one ticket for several events — read once where
/// things are added up across events.
///
/// A pass is a group of a round for several shows (``LotteryEntry/groups``),
/// and every event it is for reads it in its record beside its own draw, so
/// each holds the ticket it gives. What is added up over many events — the
/// Passport, the Tickets list, the notifications, the widgets — counts it on
/// one of them (``owners(in:at:tracking:)``): the first still to come, or
/// with every one over, the first. So a pass waiting on its DAY2 pickup once
/// DAY1 is over is still in progress, and the Passport counts it on DAY1. A
/// draw for one show is that event's alone, and needs no counting once.
nonisolated enum SharedRounds {
    /// The event each pass in `events`' records is counted on, by the draw:
    /// of the events among `events` it is for, the first still to come at
    /// `now`, else the first.
    static func owners(in events: some Sequence<Event>, at now: Date = .now,
                       tracking: (Event) -> Tracking) -> [LotteryEntry.ID: Event.ID] {
        var owners: [LotteryEntry.ID: Event] = [:]
        for event in events {
            for pass in tracking(event).draws where pass.isPass {
                if let held = owners[pass.id], !comesFirst(event, before: held, at: now) { continue }
                owners[pass.id] = event
            }
        }
        return owners.mapValues(\.id)
    }

    /// Every event of `events` beside its record as a list over all of them
    /// counts it: each pass on one alone (``owners(in:at:tracking:)``).
    static func counted(in events: some Sequence<Event>, at now: Date = .now,
                        tracking: (Event) -> Tracking) -> [(event: Event, record: Tracking)] {
        let events = Array(events)
        let owners = owners(in: events, at: now, tracking: tracking)
        return events.map { ($0, tracking($0).counted(on: $0.id, owners: owners)) }
    }

    /// The events a round written on `event` could also be for, among
    /// `events`: within ``reach`` of it, billing someone it bills or at its
    /// hall, and not one of `excluding` — the nearest first, then the
    /// earlier. A 2DAYS pass is for the next day; a tour's choices, for any
    /// of its dates over a few months.
    static func candidates(for event: Event, among events: some Sequence<Event>,
                           excluding: Set<Event.ID>) -> [Event] {
        let billed = Set(event.performers.map(\.name))
        var seen = excluding.union([event.id])
        return events
            .filter { other in
                guard seen.insert(other.id).inserted, abs(other.date.timeIntervalSince(event.date)) <= reach
                else { return false }
                return other.performers.contains { billed.contains($0.name) }
                    || (event.isAtHall && other.venue == event.venue)
            }
            .sortedIndirectly {
                let left = abs($0.date.timeIntervalSince(event.date))
                let right = abs($1.date.timeIntervalSince(event.date))
                if left != right { return left < right }
                if $0.sortDate != $1.sortDate { return $0.sortDate < $1.sortDate }
                return $0.id < $1.id
            }
    }

    /// How far from the event a show the round is also for can be: about
    /// three months, a tour's length.
    static let reach: TimeInterval = 92 * 24 * 3600

    /// Whether `event` is the one of the two a pass is counted on: still to
    /// come where the other is over, and otherwise the earlier.
    private static func comesFirst(_ event: Event, before other: Event, at now: Date) -> Bool {
        let isOver = !event.isUpcoming(at: now), otherIsOver = !other.isUpcoming(at: now)
        if isOver != otherIsOver { return !isOver }
        if event.sortDate != other.sortDate { return event.sortDate < other.sortDate }
        return event.id < other.id
    }
}

nonisolated extension Tracking {
    /// The record's ``draws``, each pass counted on another of `owners`'
    /// events left out (``SharedRounds/owners(in:at:tracking:)``): what a
    /// list or a figure over many events reads, so a pass is in it once. To
    /// be read, not written: its rounds are taken apart.
    func counted(on eventID: Event.ID, owners: [LotteryEntry.ID: Event.ID]) -> Tracking {
        reading { pass in owners[pass.id].map { $0 == eventID } ?? true }
    }

    /// The record with no pass in it (``LotteryEntry/isPass``): the draws
    /// whose ticket is the event's own. To be read, not written.
    var withoutPasses: Tracking { reading { _ in false } }

    /// The record's draws alone, of the passes those `keeping` takes.
    private func reading(keeping: (LotteryEntry) -> Bool) -> Tracking {
        guard lotteries.contains(where: \.spansShows) else { return self }
        var record = self
        record.lotteries = draws.filter { !$0.isPass || keeping($0) }
        return record
    }

    /// Whether the event holds a ticket of its own — from a draw for this
    /// event alone, or as an older record said it — rather than only through
    /// a pass it shares with other events.
    var holdsTicketOfItsOwn: Bool {
        ticket == .purchased || draws.contains { $0.holdsTicket && !$0.isPass }
    }

    /// The pass that is the event's ticket, where it holds none of its own:
    /// the first in the order the sale ran, that gives a ticket.
    var passHeld: LotteryEntry? {
        guard !holdsTicketOfItsOwn else { return nil }
        return drawsInOrder.first { $0.isPass && $0.holdsTicket }
    }

    /// Writes `entry`, as its page has it, into the record of `event` — in its
    /// place where it is already in the list, at the end where it is new.
    ///
    /// A lottery with its count left empty was applied for once: a round
    /// written down was tried for at least that, and so was each of its
    /// draws. A first-come round asks no count, so it keeps what it had. And
    /// it is read on this event again, as the store reads it
    /// (``LotteryEntry/readOn``), so the record holds no ticket another
    /// show's draw won.
    ///
    /// The round as it was written comes back, for a page that stays on it.
    @discardableResult
    mutating func put(_ entry: LotteryEntry, on event: Event.ID) -> LotteryEntry {
        var entry = entry
        if !entry.isFirstCome {
            // Not a ticket held with nothing said of how: it is no lottery.
            let isBareTicket = entry.id == LotteryEntry.carriedOverTicketID && entry.round.isEmpty
            if entry.applications == 0, !isBareTicket { entry.applications = 1 }
            for index in entry.groups.indices where entry.groups[index].applications == 0 {
                entry.groups[index].applications = 1
            }
        }
        entry.readOn = event
        movePrice(of: &entry)
        write(entry)
        return entry
    }

    private mutating func write(_ entry: LotteryEntry) {
        if let index = lotteries.firstIndex(where: { $0.id == entry.id }) {
            lotteries[index] = entry
        } else {
            lotteries.append(entry)
        }
    }

    /// A pass has one price, kept on the round, so a cost moves with the
    /// ticket as a pass is added to a round or taken off it: the event's own
    /// cost onto one given a pass, where no other round or draw is the
    /// event's ticket — one written on DAY1 as DAY1's, before the pass was
    /// named — and a pass's price back onto the event, where the event has
    /// none of its own, as the round is left with none.
    private mutating func movePrice(of entry: inout LotteryEntry) {
        let hadPass = lotteries.first { $0.id == entry.id }?.hasPass ?? false
        if entry.hasPass, !hadPass, entry.price == nil, let own = price {
            var after = self
            after.write(entry)
            guard !after.holdsTicketOfItsOwn else { return }
            entry.price = own
            price = nil
        } else if !entry.hasPass, let pass = entry.price {
            entry.price = nil
            if cost == nil { price = pass }
        }
    }

    /// What the event's ticket cost: its own cost (``price``), or where its
    /// ticket is a pass alone, the pass's one price — what the event's sheet,
    /// its stub, On This Day and the watch print. Nil where nothing is
    /// written. What adds up costs across events reads each pass once
    /// instead (``PassportStats``).
    var ticketPrice: Money? {
        if let pass = passHeld { return pass.price }
        return price
    }
}

/// What tells a pass's events apart, as a card names them: the part of their
/// titles that differs — DAY1 and DAY2 out of "MyGO!!!!! 10th LIVE【DAY1】"
/// and "…【DAY2】" — cut at a space or a bracket, so a word is never split.
/// Nil where the titles do not differ so, or there is one event: the caller
/// names them by their day.
nonisolated enum ShowNames {
    static func labels(of titles: [String]) -> [String]? {
        guard titles.count > 1, Set(titles).count == titles.count else { return nil }
        let characters = titles.map(Array.init)
        let shortest = characters.map(\.count).min() ?? 0
        var prefix = 0
        while prefix < shortest, characters.allSatisfy({ $0[prefix] == characters[0][prefix] }) { prefix += 1 }
        // Back to just after a break, so a word shared in part stays whole.
        while prefix > 0, !isBreak(characters[0][prefix - 1]) { prefix -= 1 }
        var suffix = 0
        while suffix < shortest - prefix,
              characters.allSatisfy({ $0[$0.count - 1 - suffix] == characters[0][characters[0].count - 1 - suffix] }) {
            suffix += 1
        }
        while suffix > 0, !isBreak(characters[0][characters[0].count - suffix]) { suffix -= 1 }
        let labels = characters.map { title in
            String(title[prefix..<(title.count - suffix)])
                .trimmingCharacters(in: CharacterSet.whitespacesAndNewlines.union(breaks))
        }
        guard labels.allSatisfy({ !$0.isEmpty }), Set(labels).count == labels.count,
              labels.allSatisfy({ $0.count <= longest })
        else { return nil }
        return labels
    }

    /// Past this the part that differs is most of a title, and a day says
    /// more.
    private static let longest = 16

    private static let breaks = CharacterSet(charactersIn: "【】[]()（）「」『』〈〉<>＜＞・/／-－–—~〜～:：,、|｜")

    private static func isBreak(_ character: Character) -> Bool {
        character.unicodeScalars.allSatisfy { breaks.contains($0) || CharacterSet.whitespaces.contains($0) }
    }
}
