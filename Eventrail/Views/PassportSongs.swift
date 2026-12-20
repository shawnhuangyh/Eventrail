import MusicKit
import SwiftUI

/// The way onto every song the reader heard, in the slice the Passport was
/// showing.
nonisolated struct PassportSongsLink: Hashable {
    let scope: PassportScope
}

// MARK: - Reading the set lists

/// The events of a Passport slice that keep a set list as a playlist in Apple
/// Music, and those playlists.
struct PassportSetLists {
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
            // One playlist pasted twice, in two countries say, is one set list.
            var held: Set<String> = []
            let links = store.tracking(for: event).setLists
                .compactMap { ApplePlaylistLink($0.link) }
                .filter { held.insert($0.id).inserted }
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

    /// The songs on the playlists read so far.
    var heard: HeardSongs {
        HeardSongs(shows.map { show in
            HeardSongs.Show(event: show.event,
                            playlists: show.links.compactMap { ApplePlaylists.shared.playlist(at: $0) })
        })
    }
}

/// The songs as last counted, kept while nothing they are counted from moves —
/// for the reason ``PassportStatsMemo`` keeps its figures.
private final class HeardSongsMemo {
    private var kept: (key: PassportSetLists.Key, heard: HeardSongs)?

    func heard(on setLists: PassportSetLists) -> HeardSongs {
        if let kept, kept.key == setLists.key { return kept.heard }
        let heard = setLists.heard
        kept = (setLists.key, heard)
        return heard
    }
}

/// What ``PassportSongsReader`` has to show for itself.
private struct PassportSongsReading {
    let heard: HeardSongs
    /// How many set lists there are to count songs on, read or not.
    let setLists: Int
    let isReading: Bool
    let access: MusicAuthorization.Status
    let readAgain: () -> Void

    var unread: Int { setLists - heard.setLists }
}

/// Reads the playlists of a slice's set lists, and hands on the songs as they
/// come in. Asks Apple Music only where the reader has allowed it, and never
/// has them asked by itself.
private struct PassportSongsReader<Content: View>: View {
    @Environment(EventStore.self) private var store
    @Environment(\.scenePhase) private var scenePhase

    let events: [Event]
    @ViewBuilder let content: (PassportSongsReading) -> Content

    /// Counted up as the reader asks again.
    @State private var attempt = 0
    /// What was last read to the end.
    @State private var finished: Run?
    @State private var memo = HeardSongsMemo()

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
        let setLists = PassportSetLists(events: events, store: store)
        let heard = memo.heard(on: setLists)
        let run = Run(links: setLists.links, access: playlists.access, attempt: attempt)
        let isActive = scenePhase == .active
        content(PassportSongsReading(
            heard: heard, setLists: setLists.count,
            isReading: run.access == .authorized && heard.setLists < setLists.count && finished != run,
            access: run.access,
            readAgain: { attempt += 1 }))
            // Another year, or an event's set list changed, is read afresh:
            // what is held already is not asked for again.
            .task(id: Turn(run: run, isActive: isActive)) {
                guard isActive else { return }
                await playlists.read(all: run.links)
                if !Task.isCancelled { finished = run }
            }
    }
}

// MARK: - The card

/// Songs Heard: how many songs the reader heard live, and the ones they heard
/// most — counted on the set lists kept as playlists in Apple Music, and so
/// not there at all in a slice that has none.
struct PassportSongsCard: View {
    let events: [Event]
    let scope: PassportScope
    let limit: Int
    let share: () -> Void

    var body: some View {
        PassportSongsReader(events: events) { reading in
            if reading.setLists > 0 {
                PassportSongsPanel(heard: reading.heard, scope: scope, limit: limit,
                                   reading: reading, share: share)
            }
        }
    }
}

/// The card itself, drawn from what was counted — on screen, and as a picture
/// to share.
struct PassportSongsPanel: View {
    let heard: HeardSongs
    let scope: PassportScope
    let limit: Int
    /// Nil in a picture, which has nothing more to wait for.
    fileprivate var reading: PassportSongsReading?
    var share: () -> Void = {}

    init(heard: HeardSongs, scope: PassportScope, limit: Int) {
        self.heard = heard
        self.scope = scope
        self.limit = limit
    }

    fileprivate init(heard: HeardSongs, scope: PassportScope, limit: Int,
                     reading: PassportSongsReading, share: @escaping () -> Void) {
        self.init(heard: heard, scope: scope, limit: limit)
        self.reading = reading
        self.share = share
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            CardHeader(title: "Songs Heard", caption: caption) {
                if !heard.songs.isEmpty {
                    HStack(alignment: .firstTextBaseline, spacing: 10) {
                        if reading?.isReading == true {
                            // Kept from standing in for the title's baseline.
                            ProgressView()
                                .controlSize(.small)
                                .centredOnLine(of: .systemFont(ofSize: 14, weight: .semibold))
                        }
                        PassportShareButton(action: share)
                    }
                }
            }
            if heard.songs.isEmpty {
                if let reading { PassportSongsMissing(reading: reading) }
            } else {
                figures
                mostHeard
                if heard.songs.count > limit {
                    NavigationLink(value: PassportSongsLink(scope: scope)) { SeeAllLabel() }
                        .buttonStyle(.plain)
                        .leftOutOfPassportImage()
                }
            }
        }
        .padding(16)
        .panel(cornerRadius: 28)
    }

    /// The set lists left out of the count, where the card has one to show.
    private var caption: Text? {
        guard let reading, reading.access == .authorized, !reading.isReading,
              reading.unread > 0, !heard.songs.isEmpty else { return nil }
        return Text("^[\(reading.unread) set list](inflect: true) couldn't be read")
    }

    private var figures: some View {
        let number = Text(heard.heard.formatted())
            .font(.system(size: 40, weight: .bold))
            .kerning(-1.4)
            .foregroundStyle(Color.primary)
        return HStack(alignment: .bottom, spacing: 14) {
            (heard.heard == 1 ? Text("\(number) song") : Text("\(number) songs"))
                .font(.system(size: 15, weight: .semibold))
                .monospacedDigit()
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .frame(maxWidth: .infinity, alignment: .leading)
            HStack(spacing: 18) {
                passportReading(Text(heard.songs.count.formatted()), label: "Unique Songs", spacing: 3)
                passportReading(Text(heard.setLists.formatted()), label: "Set Lists", spacing: 3)
            }
            .fixedSize(horizontal: true, vertical: false)
            .padding(.bottom, 6)
        }
    }

    private var mostHeard: some View {
        let shown = Array(heard.songs.prefix(limit))
        let most = max(1, shown.first?.count ?? 1)
        return VStack(alignment: .leading, spacing: 2) {
            Text("Most Heard")
                .font(.system(size: 15.5, weight: .bold))
                .padding(.bottom, 8)
            ForEach(Array(shown.enumerated()), id: \.element.id) { index, song in
                PassportRowLink(value: AttendedLink(song, scope: scope)) {
                    PassportTopSongRow(song: song, rank: index + 1, most: most)
                }
            }
        }
        .padding(.top, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .overlay(alignment: .top) { Divider() }
    }
}

/// One of the songs heard most, against the one heard most of all.
private struct PassportTopSongRow: View {
    /// A cover is drawn by MusicKit as it comes in, so a picture goes without.
    @Environment(\.drawsPassportImage) private var isImage

    let song: HeardSongs.Song
    let rank: Int
    let most: Int

    var body: some View {
        HStack(spacing: 11) {
            PassportSongRank(rank: rank, width: 18)
            if !isImage { PassportSongCover(artwork: song.artwork) }
            VStack(alignment: .leading, spacing: 5) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(verbatim: song.title)
                        .font(.system(size: 14, weight: .semibold))
                        .lineLimit(1)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    PassportSongCount(count: song.count)
                        .font(.system(size: 13, weight: .bold))
                }
                HStack(spacing: 8) {
                    Text(verbatim: song.artist)
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .frame(width: 104, alignment: .leading)
                    PassportBar(fraction: Double(song.count) / Double(most),
                                fill: LinearGradient(colors: [.heardBright, .heard],
                                                     startPoint: .leading, endPoint: .trailing),
                                height: 6)
                }
            }
        }
        .padding(.vertical, 7)
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
    }
}

/// Where a song stands in the ranking, the first three in the card's colour.
private struct PassportSongRank: View {
    let rank: Int
    let width: CGFloat

    var body: some View {
        Text(rank.formatted())
            .font(.system(size: 14, weight: .bold))
            .monospacedDigit()
            .foregroundStyle(rank <= 3 ? AnyShapeStyle(Color.heard) : AnyShapeStyle(.tertiary))
            .lineLimit(1)
            .minimumScaleFactor(0.6)
            .frame(width: width)
    }
}

private struct PassportSongCover: View {
    let artwork: Artwork?

    var body: some View {
        PlaylistCover(artwork: artwork, width: 40, cornerRadius: 8)
            .overlay {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(.black.opacity(0.08), lineWidth: 0.5)
            }
    }
}

/// How many times, as a multiple.
private struct PassportSongCount: View {
    let count: Int

    var body: some View {
        Text(verbatim: "\(count.formatted())×")
            .monospacedDigit()
            .accessibilityLabel(Text("^[\(count) time](inflect: true)"))
    }
}

/// What stands where the songs would while there are none: the read still
/// going, or what keeps it from happening and the way past that.
private struct PassportSongsMissing: View {
    @Environment(\.openURL) private var openURL
    let reading: PassportSongsReading

    var body: some View {
        Group {
            if reading.isReading {
                ProgressView()
                    .padding(.vertical, 24)
            } else if reading.access == .notDetermined {
                note("Allow Eventrail to read Apple Music, and the songs on your set lists are counted here.") {
                    Button("Allow Access") { Task { await ApplePlaylists.shared.askForAccess() } }
                        .buttonStyle(.borderedProminent)
                }
            } else if reading.access != .authorized {
                note("Eventrail isn't allowed to read Apple Music. You can allow it in Settings.") {
                    // A Mac keeps the switch in System Settings, which this can't open.
                    if !isMac {
                        Button("Open Settings") { openURL(URL(string: UIApplication.openSettingsURLString)!) }
                            .buttonStyle(.bordered)
                    }
                }
            } else if reading.unread > 0 {
                note("Your set lists couldn't be read from Apple Music. This device may be offline.") {
                    Button("Try Again", action: reading.readAgain)
                        .buttonStyle(.bordered)
                }
            } else {
                note("No songs on your set lists.") {}
            }
        }
        .tint(Color.brandTint)
        .frame(maxWidth: .infinity)
    }

    private func note(_ text: LocalizedStringKey, @ViewBuilder action: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(text)
                .font(.system(size: 13))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            action()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

// MARK: - All of them

/// Every song the reader heard, most heard first — or whose songs they heard
/// most — behind the card's See All. A row opens the events it was heard at.
struct PassportSongsView: View {
    @Environment(EventStore.self) private var store
    /// Declared to be drawn again as the day turns — see ``EnvironmentValues/today``.
    @Environment(\.today) private var today

    let link: PassportSongsLink

    /// Not remembered between visits, for the reason ``PassportScope`` is not.
    @State private var ranking = Ranking.songs
    @State private var sharing: PassportCard?

    fileprivate enum Ranking: CaseIterable, Identifiable {
        case songs, artists

        var id: Self { self }

        var label: LocalizedStringKey {
            switch self {
            case .songs: "Songs"
            case .artists: "Artists"
            }
        }
    }

    /// As many rows as a picture can hold and still be read.
    private static let pictureLimit = 10

    var body: some View {
        let events = PassportStats.events(store.library.past.filter(store.hasAttended), in: link.scope)
        PassportSongsReader(events: events) { reading in
            let rows = PassportSongsRow.Item.all(of: reading.heard, by: ranking, scope: link.scope)
            let subtitle = subtitle(of: reading.heard)
            ScrollView {
                VStack(alignment: .leading, spacing: 15) {
                    // Under the title as the design draws it, rather than in
                    // the bar: a page pushed with a subtitle of its own opens
                    // with its large title already put away (iOS 27.2). A Mac
                    // has it under the title already.
                    if !isMac {
                        subtitle
                            .scalingFont(size: 15, weight: .medium)
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    list(of: rows, reading: reading)
                        .panel()
                }
                .padding(.horizontal, 16)
                .padding(.top, isMac ? 10 : 0)
                .padding(.bottom, 10)
            }
            .washBackground()
            .navigationTitle("Songs Heard")
            .navigationBarTitleDisplayMode(isMac ? .inline : .large)
            .largeTitleOnMac(Text("Songs Heard"), subtitle: subtitle)
            .toolbar {
                if !rows.isEmpty {
                    ToolbarItemGroup(placement: .primaryAction) {
                        rankingMenu
                        Button("Share", systemImage: "square.and.arrow.up") { sharing = .songs }
                            .tint(.primary)
                    }
                }
            }
            .sheet(item: $sharing) { card in
                PassportShareSheet(card: card, scope: link.scope,
                                   drawing: Drawing(library: store.revision,
                                                    playlists: ApplePlaylists.shared.revision, ranking: ranking),
                                   map: nil) { _, _ in
                    picture(of: rows, subtitle: subtitle)
                }
                .macSheetSize(.form)
            }
        }
    }

    @ViewBuilder
    private func list(of rows: [PassportSongsRow.Item], reading: PassportSongsReading) -> some View {
        if rows.isEmpty {
            PassportSongsMissing(reading: reading)
                .padding(16)
        } else {
            LazyVStack(spacing: 0) {
                ForEach(Array(rows.enumerated()), id: \.element.id) { index, item in
                    NavigationLink(value: item.link) {
                        PassportSongsRow(item: item, rank: index + 1)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.vertical, 6)
        }
    }

    private struct Drawing: Hashable {
        let library: Int
        let playlists: Int
        let ranking: Ranking
    }

    private func subtitle(of heard: HeardSongs) -> Text {
        switch ranking {
        case .songs:
            Text("\(link.scope.chipLabel) · ^[\(heard.songs.count) song](inflect: true) · \(heard.heard) heard")
        case .artists:
            Text("\(link.scope.chipLabel) · ^[\(heard.artists.count) artist](inflect: true) · \(heard.heard) heard")
        }
    }

    private var rankingMenu: some View {
        Menu {
            Picker("Rank By", selection: $ranking) {
                ForEach(Ranking.allCases) { Text($0.label).tag($0) }
            }
        } label: {
            HStack(spacing: 6) {
                Text(ranking.label)
                    .font(.system(size: 15, weight: .semibold))
                Image(systemName: "chevron.up.chevron.down")
                    .font(.system(size: 10, weight: .bold))
            }
            .foregroundStyle(Color.brandTint)
            .padding(.horizontal, 4)
        }
        .accessibilityLabel(Text("Rank By"))
        .accessibilityValue(Text(ranking.label))
        .sensoryFeedback(.selection, trigger: ranking)
    }

    /// The head of the list as one card, to share.
    private func picture(of rows: [PassportSongsRow.Item], subtitle: Text) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            VStack(alignment: .leading, spacing: 3) {
                Text("Songs Heard")
                    .font(.system(size: 17, weight: .bold))
                subtitle
                    .font(.system(size: 12, weight: .medium))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 16)
            VStack(spacing: 0) {
                ForEach(Array(rows.prefix(Self.pictureLimit).enumerated()), id: \.element.id) { index, item in
                    PassportSongsRow(item: item, rank: index + 1)
                }
            }
        }
        .padding(.top, 16)
        .padding(.bottom, 8)
        .panel(cornerRadius: 28)
    }
}

/// One song, or one artist, of the whole ranking.
private struct PassportSongsRow: View {
    struct Item: Identifiable {
        let id: String
        let name: String
        let artwork: Artwork?
        /// Who a song is by; nil for an artist.
        var artist: String?
        /// How many songs of an artist's; nil for a song.
        var songs: Int?
        let count: Int
        let link: AttendedLink

        static func all(of heard: HeardSongs, by ranking: PassportSongsView.Ranking,
                        scope: PassportScope) -> [Item] {
            switch ranking {
            case .songs:
                heard.songs.map {
                    Item(id: $0.id, name: $0.title, artwork: $0.artwork, artist: $0.artist, count: $0.count,
                         link: AttendedLink($0, scope: scope))
                }
            case .artists:
                heard.artists.map {
                    Item(id: $0.id, name: $0.name, artwork: $0.artwork, songs: $0.songs, count: $0.count,
                         link: AttendedLink($0, scope: scope))
                }
            }
        }
    }

    @Environment(\.drawsPassportImage) private var isImage

    let item: Item
    let rank: Int

    var body: some View {
        HStack(spacing: 11) {
            PassportSongRank(rank: rank, width: 20)
            if !isImage { PassportSongCover(artwork: item.artwork) }
            VStack(alignment: .leading, spacing: 3) {
                Text(verbatim: item.name)
                    .scalingFont(size: 14, weight: .semibold)
                    .lineLimit(1)
                line
                    .scalingFont(size: 11.5)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            PassportSongCount(count: item.count)
                .scalingFont(size: 14, weight: .bold)
            if !isImage { RowChevron() }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 9)
        .contentShape(.rect)
        .overlay(alignment: .top) {
            if rank > 1 { Divider() }
        }
        .accessibilityElement(children: .combine)
    }

    private var line: Text {
        if let artist = item.artist {
            Text(verbatim: artist)
        } else {
            Text("^[\(item.songs ?? 0) song](inflect: true)")
        }
    }
}
