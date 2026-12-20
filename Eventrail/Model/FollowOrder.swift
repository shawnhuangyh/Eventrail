import Foundation

/// The order Following names performers in: the starred before the rest, and —
/// once the reader has arranged them (``ArrangePerformersView``) — everybody
/// where they were put, in either half (Shawn). Until then each screen keeps
/// an order of its own within the halves: the pills by next date, a row's
/// names with the groups first, Sort By Performer as Contacts files names.
///
/// Made by ``EventStore/followOrder``, by name, the one key a bill carries.
nonisolated struct FollowOrder: Equatable, Sendable {
    /// Everybody starred, and the groups they are in: a group stands for its
    /// members on a row (``FollowedDates/credited(on:among:groups:order:)``),
    /// so it comes first with them.
    private(set) var starred: Set<String> = []
    /// Where each name stands, a group with the first of its members. Nil
    /// until the reader arranges them.
    private(set) var places: [String: Int]?

    /// Nobody starred, and nothing arranged.
    static let none = FollowOrder()

    private init() {}

    /// The order of `profiles`, which stand in it already.
    init(_ profiles: [PerformerProfile], starred: Set<PerformerProfile.ID>, isArranged: Bool,
         groups: PerformerGroups) {
        var places: [String: Int] = [:]
        for (place, profile) in profiles.enumerated() {
            for name in [profile.name] + groups.groups(of: profile.name) {
                if starred.contains(profile.id) { self.starred.insert(name) }
                places[name] = min(places[name] ?? place, place)
            }
        }
        if isArranged { self.places = places }
    }

    /// `names` in this order, each half as it came where nothing is arranged.
    func sorted(_ names: [PerformerLink]) -> [PerformerLink] {
        guard names.count > 1 else { return names }
        if let places {
            return names.sortedIndirectly { (places[$0.name] ?? .max) < (places[$1.name] ?? .max) }
        }
        guard !starred.isEmpty else { return names }
        return names.filter { starred.contains($0.name) } + names.filter { !starred.contains($0.name) }
    }
}
