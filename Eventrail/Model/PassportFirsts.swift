import Foundation

/// What a year was the first to bring the reader: the halls and the
/// prefectures they had never been to before it, and the songs they had never
/// heard live.
///
/// Nil where it brought none — and for the first year the library has, in
/// which everything is new only because the record reaches no further back.
nonisolated struct PassportFirsts: Hashable {
    let year: Int
    let venues: Int
    let prefectures: Int
    private(set) var songs: Int

    /// `attended` is the whole library's. `songs` is how many songs each event
    /// was the first to play (``HeardSongs/firsts``), nil while a set list up
    /// to the year's end is still to be read: a song the reader knows would
    /// pass for a new one.
    init?(in year: Int, attended: [Event], songs firsts: [Event.ID: Int]? = nil) {
        let during = attended.filter { PassportStats.year(of: $0) == year }
        let before = attended.filter { PassportStats.year(of: $0) < year }
        guard !before.isEmpty else { return nil }

        // A hall's address may have been read with one of its events and not
        // with another.
        var prefecture: [String: String] = [:]
        for event in attended where event.isAtHall && prefecture[event.venue] == nil {
            prefecture[event.venue] = PassportStats.prefecture(of: event)
        }
        let known = Set(before.filter(\.isAtHall).map(\.venue))
        let halls = Set(during.filter(\.isAtHall).map(\.venue))
        let reached = Set(during.filter(\.isAtHall).compactMap(PassportStats.prefecture(of:)))

        self.year = year
        venues = halls.subtracting(known).count
        prefectures = reached.subtracting(known.compactMap { prefecture[$0] }).count
        // As with the halls, new only against an earlier year that has some.
        if let firsts, before.contains(where: { firsts[$0.id] != nil }) {
            songs = during.reduce(0) { $0 + (firsts[$1.id] ?? 0) }
        } else {
            songs = 0
        }
        if isEmpty { return nil }
    }

    private var isEmpty: Bool { venues + prefectures + songs == 0 }

    /// The same with the songs left out, nil where they were all there was.
    var withoutSongs: PassportFirsts? {
        var firsts = self
        firsts.songs = 0
        return firsts.isEmpty ? nil : firsts
    }
}
