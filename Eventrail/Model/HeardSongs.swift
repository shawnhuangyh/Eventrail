import Foundation
import MusicKit

/// The songs the reader has heard live: every song on the Apple Music playlists
/// kept as the set lists of the events they went to, and how many times each
/// was played there.
///
/// Counted by the playing: one played again at the encore was heard twice, so
/// a song's count can be more than the events its row opens. Two set lists of
/// one event are two accounts of the same show, though, and the one that has a
/// song more often is believed, rather than both added up. A live take, a
/// remaster or an anniversary version is the song it is a version of; another
/// band's cover is a song of its own (``SongName``).
///
/// It also says which time each song on a set list was (``times``) and which
/// of the songs it is (``played``), for the set list's own page, and how many
/// an event was the first to play (``firsts``), for My Events.
nonisolated struct HeardSongs {
    nonisolated struct Song: Identifiable {
        /// Told apart by this: see ``SongName/key(title:artist:)``.
        let id: String
        /// As Apple Music has it, the plainest of the versions heard.
        let title: String
        let artist: String
        /// How many times it was played, over all the events.
        let count: Int
        /// The events it was played at, latest first.
        let events: [Event]
        /// Its cover and its page in Apple Music, off the latest's set list.
        let artwork: Artwork?
        let page: URL?
    }

    /// An artist by the songs of theirs that were heard.
    nonisolated struct Artist: Identifiable {
        let id: String
        let name: String
        /// How many of their songs, each counted once.
        let songs: Int
        /// How many times one of them was heard, over all the events.
        let count: Int
        let events: [Event]
        /// The cover of the one heard most.
        let artwork: Artwork?
    }

    /// One event's set lists, as far as they have been read.
    struct Show {
        let event: Event
        let playlists: [ApplePlaylist]
    }

    /// Most heard first, and of two heard as often the one heard last.
    let songs: [Song]
    let artists: [Artist]
    /// How many songs were heard, each counted every time it was played.
    let heard: Int
    /// How many set lists they were counted on.
    let setLists: Int
    /// For each event, which time it was that each song on each of its set
    /// lists was heard, counting on from the events before: 1 is the first. In
    /// the set lists' own order, a song on two of them numbered on each.
    let times: [Event.ID: [[Int]]]
    /// Which of ``songs`` each of those is, by its place there.
    let played: [Event.ID: [[Int]]]
    /// How many songs were heard for the first time at each event.
    let firsts: [Event.ID: Int]

    init(_ shows: [Show]) {
        let shows = shows.filter { !$0.playlists.isEmpty }.sortedIndirectly { $0.event.sortDate > $1.event.sortDate }
        var tallies: [Tally] = []
        // A song goes by its name and by its recording: either finds it.
        var byName: [String: Int] = [:]
        var byRecording: [String: Int] = [:]
        // The tally another was found to be of: two versions whose names have
        // nothing in common, until a third had the one's name and the other's
        // recording.
        var joined: [Int: Int] = [:]
        func standing(_ index: Int?) -> Int? {
            guard var index else { return nil }
            while let next = joined[index] { index = next }
            return index
        }

        // The tally of each song on each set list, as first found.
        var found: [[[Int]]] = []

        for (place, show) in shows.enumerated() {
            found.append(show.playlists.map { _ in [] })
            for (setList, playlist) in show.playlists.enumerated() {
                for song in playlist.songs {
                    let named = standing(byName[song.key])
                    let recorded = standing(song.recording.flatMap { byRecording[$0] })
                    let index: Int
                    switch (named, recorded) {
                    case (let one?, let other?) where one != other:
                        index = min(one, other)
                        tallies[index].take(tallies[max(one, other)])
                        joined[max(one, other)] = index
                    case (let one?, _), (nil, let one?):
                        index = one
                    case (nil, nil):
                        index = tallies.count
                        tallies.append(Tally(song))
                    }
                    tallies[index].hear(song, at: place, on: setList)
                    found[place][setList].append(index)
                    byName[song.key] = index
                    if let recording = song.recording { byRecording[recording] = index }
                }
            }
        }

        // In the order they were first come upon, which is latest heard first
        // and then as they were played, so that is how equals stand.
        let ranked = tallies.indices.filter { joined[$0] == nil }
            .map { index in
                let tally = tallies[index]
                let places = tally.places
                return (index: index,
                        song: Song(id: tally.latest.key, title: tally.title, artist: tally.latest.artist,
                                   count: places.values.reduce(0, +),
                                   events: places.keys.sorted().map { shows[$0].event },
                                   artwork: tally.latest.artwork, page: tally.latest.page))
            }
            .sortedIndirectly { $0.song.count > $1.song.count }
        songs = ranked.map(\.song)
        artists = Self.artists(of: songs)
        heard = songs.reduce(0) { $0 + $1.count }
        setLists = shows.reduce(0) { $0 + $1.playlists.count }

        // Where each tally's song stands in `songs`.
        var ranks = Array(repeating: 0, count: tallies.count)
        for (rank, entry) in ranked.enumerated() { ranks[entry.index] = rank }

        // From the first event on, once every version has been joined.
        var before: [Int: Int] = [:]
        var times: [Event.ID: [[Int]]] = [:]
        var played: [Event.ID: [[Int]]] = [:]
        var firsts: [Event.ID: Int] = [:]
        for place in shows.indices.reversed() {
            let event = shows[place].event.id
            let setLists = found[place].map { $0.map { ranks[standing($0) ?? $0] } }
            played[event] = setLists
            var here: [Int: Int] = [:]
            times[event] = setLists.map { songs in
                var plays: [Int: Int] = [:]
                let times = songs.map { song in
                    plays[song, default: 0] += 1
                    return before[song, default: 0] + plays[song, default: 0]
                }
                // As ``Tally/places`` has it: an event's set lists are not
                // added up.
                here.merge(plays, uniquingKeysWith: max)
                return times
            }
            firsts[event] = here.keys.count { before[$0] == nil }
            before.merge(here, uniquingKeysWith: +)
        }
        self.times = times
        self.played = played
        self.firsts = firsts
    }

    /// One song while it is counted.
    private struct Tally {
        /// The version heard last.
        let latest: ApplePlaylist.Song
        var title: String
        /// How many times each set list it is on has it.
        private var plays: [SetListPlace: Int] = [:]

        private struct SetListPlace: Hashable {
            /// Where in the shows the event stands, and where in the event's
            /// set lists this one does.
            let show: Int
            let setList: Int
        }

        /// Where in the shows each it was heard at stands, and how many times
        /// it was played there.
        var places: [Int: Int] {
            Dictionary(plays.map { ($0.key.show, $0.value) }, uniquingKeysWith: max)
        }

        init(_ song: ApplePlaylist.Song) {
            latest = song
            title = song.title
        }

        mutating func hear(_ song: ApplePlaylist.Song, at show: Int, on setList: Int) {
            plays[SetListPlace(show: show, setList: setList), default: 0] += 1
            if song.title.count < title.count { title = song.title }
        }

        mutating func take(_ other: Tally) {
            plays.merge(other.plays, uniquingKeysWith: +)
            if other.title.count < title.count { title = other.title }
        }
    }

    /// Whose songs were heard most, by the name Apple Music gives them.
    private static func artists(of songs: [Song]) -> [Artist] {
        Dictionary(grouping: songs) { SongName.folded($0.artist) }
            .map { key, songs in
                var seen: Set<Event.ID> = []
                let events = songs.flatMap(\.events).filter { seen.insert($0.id).inserted }
                    .sortedIndirectly { $0.sortDate > $1.sortDate }
                return Artist(id: key, name: songs[0].artist, songs: songs.count,
                              count: songs.reduce(0) { $0 + $1.count },
                              events: events, artwork: songs.lazy.compactMap(\.artwork).first)
            }
            .sorted {
                ($0.count, $0.events[0].sortDate, $1.id) > ($1.count, $1.events[0].sortDate, $0.id)
            }
    }
}

/// What a song is called, apart from which version of it a playlist holds.
nonisolated enum SongName {
    /// One for every version of a song by one artist: its title without the
    /// version named after it, and who it is by.
    static func key(title: String, artist: String) -> String {
        var plain = title.precomposedStringWithCompatibilityMapping.trimmingCharacters(in: .whitespacesAndNewlines)
        while let shorter = withoutVersion(plain) { plain = shorter }
        return folded(plain) + "\n" + folded(artist)
    }

    /// Full width or half, capitals or not, however it is spaced.
    static func folded(_ text: String) -> String {
        text.precomposedStringWithCompatibilityMapping.lowercased()
            .filter { !$0.isWhitespace }
            .replacing("’", with: "'")
    }

    /// `title` without a version named at its end — in brackets, between
    /// dashes or waves, or after a dash — or nil where none is.
    private static func withoutVersion(_ title: String) -> String? {
        func rest(before start: String.Index, naming version: Substring) -> String? {
            let rest = title[..<start].trimmingCharacters(in: .whitespaces)
            return !rest.isEmpty && namesVersion(version) ? rest : nil
        }
        guard let last = title.last else { return nil }
        let inside = title.dropLast()
        if let opening = closings[last], let start = inside.lastIndex(of: opening),
           let rest = rest(before: start, naming: inside[inside.index(after: start)...]) {
            return rest
        }
        if let dash = title.ranges(of: " - ").last {
            return rest(before: dash.lowerBound, naming: title[dash.upperBound...])
        }
        return nil
    }

    private static let closings: [Character: Character] = [
        ")": "(", "]": "[", ">": "<", "】": "【", "〉": "〈", "》": "《", "〕": "〔",
        "-": "-", "–": "–", "—": "—", "~": "~", "〜": "〜", "∼": "∼",
    ]

    private static func namesVersion(_ words: Substring) -> Bool {
        let words = words.lowercased()
        return words.split { !($0.isASCII && $0.isLetter) }.contains { versionWords.contains(String($0)) }
            || versionMarks.contains { words.contains($0) }
    }

    private static let versionWords: Set<String> = [
        "ver", "version", "live", "remaster", "remastered", "mix", "remix", "edit", "size",
        "acoustic", "anniv", "anniversary", "feat",
    ]
    private static let versionMarks = ["バージョン", "ヴァージョン", "リマスター", "ライブ", "ライヴ", "サイズ"]
}
