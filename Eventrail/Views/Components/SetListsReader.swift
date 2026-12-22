import MusicKit
import SwiftUI

/// Some events' set lists that are playlists in Apple Music — the ones whose
/// songs can be counted (``HeardSongs``).
struct KeptSetLists {
    private struct Show {
        let event: Event
        let links: [ApplePlaylistLink]
    }

    private let shows: [Show]
    /// The library and the playlists as they stood — see ``HeardSongsMemo``.
    let key: Key

    struct Key: Equatable {
        let library: Int
        let playlists: Int
        let events: [Event.ID]
        let links: [[ApplePlaylistLink]]
    }

    init(events: [Event], store: EventStore) {
        shows = events.compactMap { event in
            let links = store.tracking(for: event).playlists
            return links.isEmpty ? nil : Show(event: event, links: links)
        }
        key = Key(library: store.revision, playlists: ApplePlaylists.shared.revision,
                  events: shows.map(\.event.id), links: shows.map(\.links))
    }

    /// Every playlist, each once: a tour's may stand on all of its dates.
    var links: [ApplePlaylistLink] {
        var seen: Set<ApplePlaylistLink> = []
        return shows.flatMap(\.links).filter { seen.insert($0).inserted }
    }

    var count: Int { shows.reduce(0) { $0 + $1.links.count } }

    /// How many of them have been read.
    var read: Int { shows.reduce(0) { $0 + Self.read($1).count } }

    /// Whether any of those read has a song on it.
    var hasSongs: Bool {
        links.contains { ApplePlaylists.shared.playlist(at: $0)?.songs.isEmpty == false }
    }

    /// How many songs were heard, where every one of them has been read — a
    /// count that can be held against another.
    func whole(_ heard: @autoclosure () -> HeardSongs) -> Int? {
        read == count ? heard().heard : nil
    }

    /// Whether Apple Music has said of every one what it holds, or that it is
    /// not there — so that nothing counted on them will move as more come in.
    var isSettled: Bool { links.allSatisfy(ApplePlaylists.shared.hasAnswer) }

    /// The songs on the playlists read so far.
    var heard: HeardSongs {
        HeardSongs(shows.map { show in
            HeardSongs.Show(event: show.event,
                            playlists: Self.read(show).compactMap { ApplePlaylists.shared.playlist(at: $0) })
        })
    }

    /// A song on a set list as it was counted: which time it was heard there,
    /// and the song over all the events.
    struct Hearing {
        let time: Int
        let song: HeardSongs.Song
    }

    /// Each song on one of an event's set lists as it was counted — out of
    /// ``heard``, which numbers the set lists by those read.
    func hearings(on link: ApplePlaylistLink, at event: Event, in heard: HeardSongs) -> [Hearing]? {
        guard let show = shows.first(where: { $0.event.id == event.id }),
              let place = Self.read(show).firstIndex(where: { $0.id == link.id }),
              let times = heard.times[event.id]?[place], let played = heard.played[event.id]?[place]
        else { return nil }
        return zip(times, played).map { Hearing(time: $0, song: heard.songs[$1]) }
    }

    private static func read(_ show: Show) -> [ApplePlaylistLink] {
        show.links.filter { ApplePlaylists.shared.playlist(at: $0) != nil }
    }
}

extension EventStore {
    /// Whether one of the event's set lists is a playlist in Apple Music, whose
    /// songs can be counted.
    func keepsPlaylist(for event: Event) -> Bool {
        tracking(for: event).setLists.contains { ApplePlaylistLink($0.link) != nil }
    }

    /// Whether the reader went to the event and keeps no playlist for it, so
    /// its songs are left out of what they have heard: no set list at all, or
    /// only a page — what My Events' Past marks, and can be held to.
    func lacksPlaylist(_ event: Event) -> Bool {
        hasAttended(event) && !keepsPlaylist(for: event)
    }
}

/// The songs as last counted, kept while nothing they are counted from moves —
/// for the reason ``PassportStatsMemo`` keeps its figures.
private final class HeardSongsMemo {
    private var kept: (key: KeptSetLists.Key, heard: HeardSongs)?

    func heard(on setLists: KeptSetLists) -> HeardSongs {
        if let kept, kept.key == setLists.key { return kept.heard }
        let heard = setLists.heard
        kept = (setLists.key, heard)
        return heard
    }
}

/// What ``SetListsReader`` has to show for itself.
struct SetListsReading {
    let setLists: KeptSetLists
    /// Those of the events it is held against (``SetListsReader/before``).
    let setListsBefore: KeptSetLists
    let isReading: Bool
    let access: MusicAuthorization.Status
    let readAgain: () -> Void
    fileprivate let memo: HeardSongsMemo
    fileprivate let memoBefore: HeardSongsMemo

    /// The songs on what has been read. Counted as it is first asked for, so a
    /// screen that waits for the last of them counts once.
    var heard: HeardSongs { memo.heard(on: setLists) }
    var heardBefore: HeardSongs { memoBefore.heard(on: setListsBefore) }

    /// The set lists left out of the count.
    var unread: Int { setLists.count - setLists.read }
}

/// Reads the playlists kept as some events' set lists, and hands on what there
/// is as they come in. Asks Apple Music only where the reader has allowed it,
/// and never has them asked by itself.
struct SetListsReader<Content: View>: View {
    @Environment(EventStore.self) private var store
    @Environment(\.scenePhase) private var scenePhase

    let events: [Event]
    /// Earlier events whose songs these are held against, their playlists read
    /// after the events' own — and not at all where those have none.
    var before: [Event] = []
    @ViewBuilder let content: (SetListsReading) -> Content

    /// Counted up as the reader asks again.
    @State private var attempt = 0
    /// What was last read to the end.
    @State private var finished: Run?
    @State private var memo = HeardSongsMemo()
    @State private var memoBefore = HeardSongsMemo()

    private struct Run: Equatable {
        let links: [ApplePlaylistLink]
        let access: MusicAuthorization.Status
        let attempt: Int
    }

    private struct Turn: Equatable {
        let run: Run
        let isActive: Bool
    }

    var body: some View {
        let playlists = ApplePlaylists.shared
        let setLists = KeptSetLists(events: events, store: store)
        let setListsBefore = KeptSetLists(events: setLists.count > 0 ? before : [], store: store)
        let run = Run(links: setLists.links + setListsBefore.links, access: playlists.access, attempt: attempt)
        let isActive = scenePhase == .active
        content(SetListsReading(
            setLists: setLists,
            setListsBefore: setListsBefore,
            isReading: run.access == .authorized && setLists.read < setLists.count && finished != run,
            access: run.access,
            readAgain: { attempt += 1 },
            memo: memo,
            memoBefore: memoBefore))
            // Another year, or an event's set list changed, is read afresh:
            // what is held already is not asked for again.
            .task(id: Turn(run: run, isActive: isActive)) {
                guard isActive else { return }
                await playlists.read(all: run.links)
                if !Task.isCancelled { finished = run }
            }
    }
}

/// Works out how many songs each past event was the first to play the reader,
/// for the rows of My Events (``FirstHeardTag``), and draws nothing.
///
/// Apart from the list, which would otherwise be drawn again as each playlist
/// came in — and handed on only once all of them have: with an earlier set
/// list still to come, a song the reader knows would pass for a new one.
struct FirstHeardReader: View {
    @Environment(EventStore.self) private var store
    /// Declared to be drawn again as the day turns — see ``EnvironmentValues/today``.
    @Environment(\.today) private var today

    @Binding var firsts: [Event.ID: Int]

    var body: some View {
        SetListsReader(events: store.library.past.filter(store.hasAttended)) { reading in
            Color.clear
                .onChange(of: reading.setLists.isSettled ? reading.heard.firsts : nil, initial: true) { _, counted in
                    if let counted, counted != firsts {
                        withAnimation(.snappy) { firsts = counted }
                    }
                }
        }
        .accessibilityHidden(true)
    }
}
