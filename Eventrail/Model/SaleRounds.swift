import Foundation
import Synchronization

/// A round of a ticket sale as the reader keeps it: one of the five
/// ``LotteryRound`` names, or one the reader named themselves — FC先行,
/// オフィシャル先行, 当日券 — with whether it is drawn or sold first come
/// (Shawn).
///
/// The reader's own rounds are kept in the library, in the order a sale runs
/// them with the five among them (``SaleRounds``, ``EventStore/saleRounds``),
/// so every event offers them as chips. **The rule is written on the entry
/// too** (``LotteryEntry/firstCome``), as the round is chosen: what the
/// Passport counts, and how a round reads anywhere, never hangs on a list
/// another device may not have yet or the reader may since have changed.
nonisolated struct SaleRound: Codable, Hashable, Identifiable, Sendable {
    /// As the round is written on an entry (``LotteryEntry/round``): one of
    /// the five as the site prints it, or the reader's own as they typed it.
    var name: String
    /// Whether it sells first come, first served rather than by lottery. One
    /// of the five says it itself (``LotteryRound/isFirstCome``).
    var isFirstCome: Bool

    var id: String { name }

    init(name: String, isFirstCome: Bool) {
        self.name = name
        self.isFirstCome = isFirstCome
    }

    init(_ round: LotteryRound) {
        self.init(name: round.rawValue, isFirstCome: round.isFirstCome)
    }

    /// Whether it is one of the five rather than one the reader named.
    var isBuiltIn: Bool { LotteryRound(rawValue: name) != nil }

    /// As the reader reads it: one of the five in their language, their own
    /// as they typed it.
    var label: String { LotteryRound.label(of: name) }

    /// As long as a name is kept: a chip has room for a short one.
    static let longestName = 24

    /// A name as it is kept: width folded (NFKC) and the ends trimmed, as a
    /// typed class is (``SeatClass/typed(_:)``), cut to ``longestName``;
    /// nil where nothing is left.
    static func typedName(_ text: String) -> String? {
        let name = text.precomposedStringWithCompatibilityMapping.trimmingCharacters(in: .whitespacesAndNewlines)
        return name.isEmpty ? nil : String(name.prefix(longestName))
    }

    private enum CodingKeys: String, CodingKey {
        case name, firstCome
    }

    init(from decoder: any Decoder) throws {
        let record = try decoder.container(keyedBy: CodingKeys.self)
        name = try record.decode(String.self, forKey: .name)
        isFirstCome = (try? record.decodeIfPresent(Bool.self, forKey: .firstCome)) ?? false
    }

    func encode(to encoder: any Encoder) throws {
        var record = encoder.container(keyedBy: CodingKeys.self)
        try record.encode(name, forKey: .name)
        if isFirstCome { try record.encode(true, forKey: .firstCome) }
    }
}

/// The rounds a sale runs through, in the order it runs them: the five
/// (``LotteryRound``) and the reader's own among them, as Settings › Ticket
/// Rounds keeps them (``EventStore/saleRounds``).
///
/// That order is what every list of rounds reads (``LotteryRound/order(of:)``):
/// the ticket sheet's, the Tickets screen's and the Passport's — whose Rounds
/// to Win counts the rounds up to the first win in it, so an FC先行 put first
/// is counted first. Held here for the whole process (``inForce``), set by the
/// store as it reads the library, since everything that orders rounds is
/// `nonisolated` and handed records, not the store.
nonisolated enum SaleRounds {
    /// The five, in the order a sale runs them.
    static let builtIn: [SaleRound] = LotteryRound.allCases.map(SaleRound.init)

    /// The rounds as kept, made whole: each name once, the five as they say
    /// themselves, any of them missing put back beside the one it follows —
    /// so an empty list, as a library that never changed it holds, is the
    /// five — and **the five in their own order** (Shawn): only the reader's
    /// own are moved, so a list that says otherwise (an earlier build let the
    /// five move) has them put back in the places they hold, the reader's own
    /// staying where they stand.
    static func whole(_ kept: [SaleRound]) -> [SaleRound] {
        var seen = Set<String>()
        var rounds: [SaleRound] = []
        for round in kept where !round.name.isEmpty && seen.insert(round.name).inserted {
            rounds.append(LotteryRound(rawValue: round.name).map(SaleRound.init) ?? round)
        }
        for (index, round) in builtIn.enumerated() where !seen.contains(round.name) {
            let before = builtIn[..<index].map(\.name)
            if let after = rounds.lastIndex(where: { before.contains($0.name) }) {
                rounds.insert(round, at: after + 1)
            } else {
                rounds.insert(round, at: 0)
            }
            seen.insert(round.name)
        }
        let places = rounds.indices.filter { rounds[$0].isBuiltIn }
        for (place, round) in zip(places, builtIn) {
            rounds[place] = round
        }
        return rounds
    }

    /// Where `round` falls in `order`: its place there, and after every one
    /// of them for a round it doesn't hold — no round, one taken out of the
    /// list since, or one a later build names.
    static func order(of round: String, in order: [String]) -> Int {
        order.firstIndex(of: round) ?? order.count
    }

    /// The names in the order the library keeps, for everything that orders
    /// rounds (``LotteryRound/order(of:)``): the five until the store reads
    /// the library.
    static var inForce: [String] {
        get { held.withLock { $0 } }
        set { held.withLock { $0 = newValue } }
    }

    private static let held = Mutex<[String]>(builtIn.map(\.name))

    /// Whether `name` is taken already: by one of `rounds`, or by one of the
    /// five as the site prints it or as the reader reads it, compared width
    /// and case folded — "First Lottery" is プレイガイド先行.
    static func isTaken(_ name: String, among rounds: [SaleRound]) -> Bool {
        round(named: name, among: whole(rounds)) != nil
    }

    /// The round of `rounds` that `name` names: by its name, or for one of
    /// the five as the reader reads it, width and case folded.
    static func round(named name: String, among rounds: [SaleRound]) -> SaleRound? {
        let folded = fold(name)
        return rounds.first { fold($0.name) == folded || $0.isBuiltIn && fold($0.label) == folded }
    }

    private static func fold(_ name: String) -> String {
        name.precomposedStringWithCompatibilityMapping.lowercased()
            .filter { !$0.isWhitespace }
    }

    /// The list kept as text, for the settings row's column: JSON, nothing
    /// for none.
    static func text(of rounds: [SaleRound]) -> String {
        guard !rounds.isEmpty else { return "" }
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        return (try? encoder.encode(rounds)).map { String(decoding: $0, as: UTF8.self) } ?? ""
    }

    /// The list a column holds: nothing where it holds none, or none this
    /// build can read — which reads as the five.
    static func rounds(inText text: String) -> [SaleRound] {
        guard !text.isEmpty else { return [] }
        return (try? JSONDecoder().decode([SaleRound].self, from: Data(text.utf8))) ?? []
    }
}
