import SwiftUI

/// A group as the reader has said who is in it: the name Eventernote bills
/// it under, and the names it bills the people in it under (Shawn).
///
/// Eventernote publishes no membership — a band's page and its voice actors'
/// are performers with nothing between them — and a 2.5D band's live is
/// billed as the band *and* each of its members. So every count of
/// performers counted one evening six times over: MyGO!!!!! and its five,
/// Roselia and its five. The reader says who is in a group, from the group's
/// page (``PerformerGroupEditor``), and every count reads the bill through it
/// (``PerformerGroups``, ``PerformerCounting``).
///
/// Names as billed, the names the Passport ranks by: a listing row prints the
/// bill without actor ids, so a name is the one key every event carries.
nonisolated struct PerformerGroup: Codable, Hashable, Identifiable, Sendable {
    /// As Eventernote bills the group.
    var name: String
    /// As Eventernote bills each of them, in the order the reader picked them.
    var members: [String]

    var id: String { name }

    init(name: String, members: [String]) {
        self.name = name
        self.members = members
    }

    private enum CodingKeys: String, CodingKey {
        case name, members
    }

    init(from decoder: any Decoder) throws {
        let record = try decoder.container(keyedBy: CodingKeys.self)
        name = try record.decode(String.self, forKey: .name)
        members = (try? record.decodeIfPresent([String].self, forKey: .members)) ?? []
    }
}

/// How a group and the people in it are counted wherever performers are
/// counted: the Passport's figure and ranking, the Me tab's Performers Seen,
/// and what a ranked row opens (Shawn).
///
/// A setting of the device's rather than of the library's: it is how the
/// reader is reading their record today, not part of it. Who is in a group
/// is part of it, and syncs (``EventStore/performerGroups``).
nonisolated enum PerformerCounting: String, CaseIterable, Identifiable, Sendable {
    /// A member billed beside their group is counted under the group alone;
    /// billed without it — a solo live, another unit — as themselves.
    case groups
    /// A group is counted for the people in it, and never as itself.
    case members

    /// Where the device keeps it.
    static let storageKey = "performerCounting"

    var id: Self { self }

    var label: LocalizedStringKey {
        switch self {
        case .groups: "By Group"
        case .members: "By Member"
        }
    }
}

/// Every group the reader has said who is in, read together: who counts for
/// an event, read as ``PerformerCounting`` says.
///
/// **A group is never in another.** A name that is a group is left out of
/// every group's members, so a unit and the band around it are two groups of
/// people rather than one inside the other, and two devices' edits can never
/// leave two groups each holding the other.
///
/// **A group kept with nobody in it is a name the reader said is no group** —
/// a suggestion turned down, or a group deleted (``dismissed``) — so nothing
/// suggests it again (``suggestions(in:)``).
nonisolated struct PerformerGroups: Hashable, Sendable {
    /// Every name as kept, each once: what is written back.
    let kept: [PerformerGroup]
    /// The groups with somebody in them, in the order they were kept.
    let groups: [PerformerGroup]
    /// The names the reader said are no group.
    let dismissed: Set<String>
    private let byName: [String: PerformerGroup]
    private let byMember: [String: [String]]

    static let none = PerformerGroups([])

    init(_ kept: [PerformerGroup]) {
        var seen = Set<String>()
        let named = kept.filter { !$0.name.isEmpty && seen.insert($0.name).inserted }
        self.kept = named
        dismissed = Set(named.filter(\.members.isEmpty).map(\.name))
        let names = Set(named.filter { !$0.members.isEmpty }.map(\.name))
        var members = Set<String>()
        groups = named.compactMap { group in
            members.removeAll(keepingCapacity: true)
            let people = group.members.filter { !$0.isEmpty && !names.contains($0) && members.insert($0).inserted }
            return people.isEmpty ? nil : PerformerGroup(name: group.name, members: people)
        }
        byName = Dictionary(uniqueKeysWithValues: groups.map { ($0.name, $0) })
        var byMember: [String: [String]] = [:]
        for group in groups {
            for member in group.members { byMember[member, default: []].append(group.name) }
        }
        self.byMember = byMember
    }

    var isEmpty: Bool { groups.isEmpty }

    func group(named name: String) -> PerformerGroup? { byName[name] }

    /// The groups `name` is in, in the order they were kept.
    func groups(of name: String) -> [String] { byMember[name] ?? [] }

    /// Who counts for `event`, read as `counting` says.
    func names(on event: Event, counting: PerformerCounting) -> Set<String> {
        names(billed: Set(event.performers.map(\.name)), counting: counting)
    }

    /// Who counts for a bill of `billed`, read as `counting` says.
    ///
    /// By group, a member billed beside a group of theirs counts under the
    /// group alone; billed without it, as themselves. By member, a group
    /// counts for the people in it — every one of them where the page bills
    /// the group alone, and only those it names where it names any: a stage
    /// greeting billed as the band and two of its five is those two.
    func names(billed: Set<String>, counting: PerformerCounting) -> Set<String> {
        guard !byName.isEmpty else { return billed }
        let groupsBilled = billed.compactMap { byName[$0] }
        guard !groupsBilled.isEmpty else { return billed }
        var names = billed
        switch counting {
        case .groups:
            for group in groupsBilled { names.subtract(group.members) }
        case .members:
            for group in groupsBilled {
                names.remove(group.name)
                if !group.members.contains(where: billed.contains) { names.formUnion(group.members) }
            }
        }
        return names
    }

    /// Whether `name` was at `event`, read as their own page reads it: billed
    /// there, or one of the people a group of theirs billed there counts for.
    func isBilled(_ name: String, on event: Event) -> Bool {
        let billed = Set(event.performers.map(\.name))
        if billed.contains(name) { return true }
        guard byMember[name] != nil else { return false }
        return names(billed: billed, counting: .members).contains(name)
    }

    /// Whether `name` counts for `event`, read as `counting` says — or, with
    /// none, as their own page reads it (``isBilled(_:on:)``).
    func counts(_ name: String, on event: Event, counting: PerformerCounting?) -> Bool {
        guard let counting else { return isBilled(name, on: event) }
        return names(on: event, counting: counting).contains(name)
    }
}

// MARK: - The bill, group by group

/// One line of an event's bill laid out by group: somebody billed, and — for
/// a group — whoever of its members is billed beside it.
nonisolated struct BillLine: Identifiable, Hashable, Sendable {
    let performer: Performer
    /// In the bill's order. Empty for a group billed alone, and for anybody
    /// who is no group.
    var members: [Performer] = []

    var id: Performer.ID { performer.id }
}

nonisolated extension PerformerGroups {
    /// Which group each member billed on `event` stands under: one of theirs
    /// billed there too. Nobody who is billed without a group of theirs.
    ///
    /// Each once, under one group: with two of theirs on the bill, the last
    /// billed before them, since Eventernote bills a group before its members
    /// — else the first billed at all.
    func holders(on event: Event) -> [String: String] {
        guard !byName.isEmpty else { return [:] }
        let bill = event.performers.map(\.name)
        let billed = bill.filter { byName[$0] != nil }
        guard !billed.isEmpty else { return [:] }
        var holders: [String: String] = [:]
        var above: [String] = []
        for name in bill {
            if byName[name] != nil { above.append(name); continue }
            guard holders[name] == nil, let theirs = byMember[name] else { continue }
            holders[name] = above.last(where: theirs.contains) ?? billed.first(where: theirs.contains)
        }
        return holders
    }

    /// `event`'s bill in its order, each member billed beside a group of
    /// theirs under that group (``holders(on:)``) — how its sheet lays the
    /// bill out (Shawn). Everybody billed is on it once.
    func lines(of event: Event) -> [BillLine] {
        let holders = holders(on: event)
        guard !holders.isEmpty else { return event.performers.map { BillLine(performer: $0) } }
        let members = Dictionary(grouping: event.performers.filter { holders[$0.name] != nil }) { holders[$0.name] ?? "" }
        var placed = Set<String>()
        return event.performers.compactMap { performer in
            guard holders[performer.name] == nil else { return nil }
            // A name printed twice takes its members once.
            let theirs = placed.insert(performer.name).inserted ? members[performer.name] ?? [] : []
            return BillLine(performer: performer, members: theirs)
        }
    }
}

// MARK: - Picking the members

/// One name the member picker offers for a group: how many of the group's
/// events billed it beside the group.
nonisolated struct GroupCandidate: Identifiable, Hashable, Sendable {
    let name: String
    let together: Int

    var id: String { name }
}

nonisolated extension PerformerGroups {
    /// The names billed beside `group` on `events`, most often first, and
    /// where as often, in the order the bills put them — what the member
    /// picker offers, since nothing on Eventernote says who is in a group
    /// but the bills themselves. Each event once, by its id, however many
    /// lists it came from; another group is never offered.
    func candidates(for group: String, in events: [Event]) -> [GroupCandidate] {
        var seen = Set<Event.ID>()
        var counts: [String: Int] = [:]
        var places: [String: Int] = [:]
        for event in events where seen.insert(event.id).inserted {
            let bill = Self.bill(of: event)
            guard bill.contains(group) else { continue }
            for (place, name) in bill.enumerated() where name != group && byName[name] == nil {
                counts[name, default: 0] += 1
                places[name, default: 0] += place
            }
        }
        return Self.ordered(counts, places: places).map { GroupCandidate(name: $0.name, together: $0.count) }
    }

    /// How many of `events` bill `group` beside anybody — what the picker's
    /// guess is a share of. A screening billed as the band alone says nothing
    /// about who is in it.
    static func sharedBills(of group: String, in events: [Event]) -> Int {
        var seen = Set<Event.ID>()
        return events.count { event in
            seen.insert(event.id).inserted && event.performers.contains { $0.name == group }
                && event.performers.contains { $0.name != group }
        }
    }

    /// The candidates billed beside the group on at least half the `of`
    /// events that bill it beside anybody — and on two of them at least: the
    /// members, as a guess the reader confirms. A guest on most of a short
    /// run is a guest.
    static func suggested(_ candidates: [GroupCandidate], of events: Int) -> [GroupCandidate] {
        candidates.filter { $0.together >= 2 && $0.together * 2 >= events }
    }

    /// An event's bill in its order, each name once.
    fileprivate static func bill(of event: Event) -> [String] {
        var seen = Set<String>()
        return event.performers.map(\.name).filter { !$0.isEmpty && seen.insert($0).inserted }
    }

    /// Names most counted first, and where as often, the earlier on the bills
    /// first — the order the site bills a band's members in — then by name.
    fileprivate static func ordered(_ counts: [String: Int], places: [String: Int]) -> [(name: String, count: Int)] {
        counts.sorted { left, right in
            if left.value != right.value { return left.value > right.value }
            let leftPlace = places[left.key, default: 0], rightPlace = places[right.key, default: 0]
            if leftPlace != rightPlace { return leftPlace < rightPlace }
            return left.key < right.key
        }
        .map { (name: $0.key, count: $0.value) }
    }
}

// MARK: - Finding groups

/// A group the library's bills look to hold, for the reader to confirm: a
/// name the same people are billed after, event after event.
nonisolated struct GroupSuggestion: Identifiable, Hashable, Sendable {
    /// As Eventernote bills the group.
    let name: String
    /// Who it looks to hold, most often first, in the order the bills put them.
    let members: [String]
    /// How many events bill it before them.
    let events: Int

    var id: String { name }
}

nonisolated extension PerformerGroups {
    /// The groups `events` look to bill, the most billed first (Shawn).
    ///
    /// Eventernote bills a band before its members — "Roselia 相羽あいな 工藤晴香
    /// 中島由貴 櫻川めぐ 志崎樺音", and on a festival's bill "MyGO!!!!! 羊宮妃那 …
    /// Ave Mujica 佐々木李子 …" — and a name says nothing of whether it is a band
    /// or a person. So a group is read off the order: **a name the same two
    /// people or more are billed after on four in five of the events billing
    /// it beside anybody**, and on two at least. Its members are everyone
    /// billed after it on half of those, as the picker guesses
    /// (``suggested(_:of:)``). A name that is one of another's members is that
    /// group's member rather than a group of its own: 相羽あいな, billed before
    /// the other four of Roselia every time, is Roselia's.
    ///
    /// Only a guess — a singer billed before the same two guests reads the
    /// same — so each is the reader's to confirm or turn down. Never a group
    /// already kept, a name turned down, or a member of a group kept.
    func suggestions(in events: [Event]) -> [GroupSuggestion] {
        var seen = Set<Event.ID>()
        // How many events bill each name before anybody, and who after it,
        // how often and how far down.
        var leads: [String: Int] = [:]
        var after: [String: [String: Int]] = [:]
        var places: [String: [String: Int]] = [:]
        for event in events where seen.insert(event.id).inserted {
            let bill = Self.bill(of: event)
            guard bill.count >= 3 else { continue }
            for index in bill.indices.dropLast() {
                let name = bill[index]
                leads[name, default: 0] += 1
                for place in (index + 1) ..< bill.count {
                    after[name, default: [:]][bill[place], default: 0] += 1
                    places[name, default: [:]][bill[place], default: 0] += place - index
                }
            }
        }

        // Every name the bills read as a group, a name turned down too: its
        // members are still its members, and none of them a group — turned
        // down, MyGO!!!!! is no reason to read 立石凛, billed before three of
        // the five, as one.
        var found: [String: (members: [String], events: Int)] = [:]
        for (name, followers) in after where byName[name] == nil {
            let shared = leads[name] ?? 0
            let people = followers.filter { byName[$0.key] == nil && $0.value >= 2 }
            guard people.count(where: { $0.value * 5 >= shared * 4 }) >= 2 else { continue }
            let members = Self.ordered(people.filter { $0.value * 2 >= shared }, places: places[name] ?? [:])
            found[name] = (members.map(\.name), shared)
        }
        let taken = Set(found.values.flatMap(\.members))
        return found
            .filter { !taken.contains($0.key) && !dismissed.contains($0.key) && byMember[$0.key] == nil }
            .map { GroupSuggestion(name: $0.key, members: $0.value.members, events: $0.value.events) }
            .sorted { $0.events != $1.events ? $0.events > $1.events : $0.name < $1.name }
    }
}

// MARK: - Keeping them

nonisolated extension PerformerGroups {
    /// The names in `kept` with `group` holding `members`, where it stood or
    /// last where it is new — and with nobody, kept as a name that is no
    /// group (``dismissed``), so a group deleted is not suggested again.
    static func setting(_ members: [String], of group: String, in kept: [PerformerGroup]) -> [PerformerGroup] {
        var groups = kept.filter { $0.name != group }
        let updated = PerformerGroup(name: group, members: members)
        let index = kept.firstIndex { $0.name == group } ?? groups.count
        groups.insert(updated, at: min(index, groups.count))
        return groups
    }

    /// The names in `kept` without `name` where it was turned down, so it may
    /// be suggested again; a group made of it since stays.
    static func suggesting(_ name: String, in kept: [PerformerGroup]) -> [PerformerGroup] {
        kept.filter { $0.name != name || !$0.members.isEmpty }
    }
}

// MARK: - As the library keeps them

/// The groups as one column of the library's settings row: JSON, empty for
/// none — one answer, dated as a whole, as the reader's ticket rounds are
/// (``SaleRounds``).
nonisolated enum PerformerGroupText {
    /// The groups a column holds: none where it holds none, or none this
    /// build can read.
    static func groups(inText text: String) -> [PerformerGroup] {
        guard !text.isEmpty else { return [] }
        return (try? JSONDecoder().decode([PerformerGroup].self, from: Data(text.utf8))) ?? []
    }

    /// The groups kept as text: JSON, nothing for none.
    static func text(of groups: [PerformerGroup]) -> String {
        guard !groups.isEmpty else { return "" }
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        return (try? encoder.encode(groups)).map { String(decoding: $0, as: UTF8.self) } ?? ""
    }
}
