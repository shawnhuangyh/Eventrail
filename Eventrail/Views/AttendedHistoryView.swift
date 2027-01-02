import SwiftUI

/// The way onto the reader's own history with a performer or a hall — from
/// the Passport's rankings, in the slice the Passport was showing, and from
/// the "You attended" count on the performer's or the hall's page — or in a
/// prefecture, from the Passport's list of the 47, or with a song heard live,
/// from the Passport's count of those and from a set list it is on.
nonisolated struct AttendedLink: Hashable {
    nonisolated enum Subject: Hashable {
        case listing(ListingSubject)
        /// A prefecture, spelled as the site spells it, by the halls there the
        /// Passport counted (``PassportStats/visitedPrefectures``): one event's
        /// address places its hall, and so every event at it.
        case prefecture(String, venues: Set<String>)
        /// A song, or an artist by their songs, heard at these events: their
        /// set lists say so, which the page it was opened from had read
        /// (``HeardSongs``). `page` is the song's own in Apple Music.
        case heard(String, at: Set<Event.ID>, page: URL?)

        var name: String {
            switch self {
            case .listing(let subject): subject.name
            case .prefecture(let name, _): name
            case .heard(let name, _, _): name
            }
        }
    }

    let subject: Subject
    /// The Passport's slice the history was opened from: a year there is a
    /// year here, for the reason ``PassportRanking`` carries one.
    var scope: PassportScope = .allTime
    /// Whether the page offers the performer's or the hall's own page — not
    /// where it was opened from that page, which is underneath it already.
    var offersPage = true
    /// How a group and its members are counted, where the Passport's ranking
    /// counted them so: the history is the events the row counted. Nil from
    /// the performer's own page, which counts every event they were at
    /// (``PerformerGroups/isBilled(_:on:)``).
    var counting: PerformerCounting?

    init(subject: ListingSubject, scope: PassportScope = .allTime, offersPage: Bool = true,
         counting: PerformerCounting? = nil) {
        self.subject = .listing(subject)
        self.scope = scope
        self.offersPage = offersPage
        self.counting = counting
    }

    init(_ prefecture: PassportStats.VisitedPrefecture, scope: PassportScope) {
        subject = .prefecture(prefecture.name, venues: prefecture.venues)
        self.scope = scope
    }

    init(_ song: HeardSongs.Song, scope: PassportScope) {
        subject = .heard(song.title, at: Set(song.events.map(\.id)), page: song.page)
        self.scope = scope
    }

    init(_ artist: HeardSongs.Artist, scope: PassportScope) {
        subject = .heard(artist.name, at: Set(artist.events.map(\.id)), page: nil)
        self.scope = scope
    }

    func counts(_ event: Event, groups: PerformerGroups) -> Bool {
        switch subject {
        case .listing(let subject): subject.counts(event, groups: groups, counting: counting)
        case .prefecture(_, let venues): venues.contains(event.venue)
        case .heard(_, let events, _): events.contains(event.id)
        }
    }
}

/// What the reader went to with a performer, at a hall or in a prefecture, or
/// heard a song at: how many, the first and the latest, and each of them,
/// latest first.
///
/// Read off the library alone, as the Passport is — attended is a ticket held
/// once the day is over (``EventStore/hasAttended(_:)``), and a performer or
/// a hall is matched by the name printed on the event, a performer through
/// the reader's groups (``ListingSubject/counts(_:groups:counting:)``), the
/// names the Passport ranks by — so
/// nothing here asks Eventernote anything. The page Eventernote keeps for
/// them is a row away.
struct AttendedHistoryView: View {
    @Environment(EventStore.self) private var store
    /// Declared to be drawn again as the day turns — see ``EnvironmentValues/today``.
    @Environment(\.today) private var today
    /// Which clock the days are printed on — see ``TimeDisplay``.
    @AppStorage(TimeDisplay.storageKey) private var timeDisplay = TimeDisplay.venue
    @PlaceNaming private var places

    let link: AttendedLink

    @State private var openEvent: Event?

    private var events: [Event] {
        let groups = store.performerGroups
        return store.library.past
            .filter {
                link.scope.contains($0) && link.counts($0, groups: groups)
                    && store.hasAttended($0)
            }
            .sortedIndirectly { $0.sortDate > $1.sortDate }
    }

    /// What the count leaves out or takes in for someone in a group, said
    /// under the tiles — so a member's three by group is not read as all
    /// the times the reader saw them.
    private var groupNote: Text? {
        guard case .listing(.performer(let name)) = link.subject else { return nil }
        let groups = store.performerGroups.groups(of: name)
        guard !groups.isEmpty else { return nil }
        let list = groups.formatted(.list(type: .and))
        switch link.counting {
        case .groups:
            return Text("Events billed with \(list) are counted under the group.")
        case .members, nil:
            return Text("Events billed as \(list) without naming who came count for every member.")
        }
    }

    var body: some View {
        // Worked out once a drawing, as My Events works its own out.
        let events = self.events
        let subtitle = Text("\(link.scope.chipLabel) · ^[\(events.count) event](inflect: true) you went to")
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                tiles(events)
                if let groupNote {
                    groupNote
                        .scalingFont(size: 12)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 6)
                }
                if link.offersPage { pageLink.buttonStyle(.plain).panel() }
                if events.isEmpty {
                    // Reachable by taking the ticket off the last of them, or
                    // the event out of the library, from its sheet.
                    Text("No events you went to.")
                        .scalingFont(size: 12)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(16)
                        .panel()
                } else {
                    ForEach(byYear(events), id: \.year) { year in
                        VStack(alignment: .leading, spacing: 8) {
                            GroupHeader(label: Text(verbatim: String(year.year)), count: year.events.count)
                                .padding(.leading, 4)
                            ForEach(year.events) { event in
                                LibraryRow(event: event, showsStatus: false, showsYear: false) { openEvent = event }
                            }
                        }
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
        }
        .washBackground()
        // Inline, as the performer's and the hall's own pages are: a name is
        // as long as the site printed it.
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .navigationSubtitle(subtitle)
        .eventPane($openEvent)
    }

    /// As the site printed it, but for a prefecture, which goes by the
    /// reader's choice of spelling.
    private var title: Text {
        switch link.subject {
        case .prefecture(let name, _): places.name(ofPrefecture: name)
        case .listing, .heard: Text(verbatim: link.subject.name)
        }
    }

    // MARK: - The counts

    /// How many, over how many years, the first and the latest — each of the
    /// two a year over the day, as the Passport names a slice by its year.
    /// Every tile two lines high, so the three stand level.
    private func tiles(_ events: [Event]) -> some View {
        let years = Set(events.map(PassportStats.year(of:))).count
        return HStack(spacing: 11) {
            StatTile(tint: .trackAttended, value: events.count.formatted(),
                     sub: years > 0 ? Text("across ^[\(years) year](inflect: true)") : nil,
                     label: "Attended")
            dayTile(events.last, label: "First Time", tint: .brandTint)
            dayTile(events.first, label: "Most Recent", tint: .trackTicket)
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private func dayTile(_ event: Event?, label: LocalizedStringKey, tint: Color) -> some View {
        StatTile(tint: tint,
                 value: event.map { String(PassportStats.year(of: $0)) } ?? "—",
                 sub: event.map { Text(verbatim: monthAndDay(of: $0)) },
                 label: label)
    }

    /// The month and day an event was on, where it was held — a part of a
    /// date printed beside a Gregorian year, so named on that calendar.
    private func monthAndDay(of event: Event) -> String {
        let zone = event.shown(on: timeDisplay).timeZone
        return event.date.formatted(.gregorian(in: zone).month(.abbreviated).day())
    }

    // MARK: - The page on Eventernote, or in Apple Music

    @ViewBuilder
    private var pageLink: some View {
        switch link.subject {
        case .listing(.performer(let name)):
            NavigationLink(value: PerformerLink.billed(name: name)) {
                pageRow(Text("Open Performer")) { RowChevron() }
            }
        case .listing(.venue(let name)):
            NavigationLink(value: VenueLink.named(name)) {
                pageRow(Text("Open Venue")) { RowChevron() }
            }
        case .heard(_, _, let page?):
            Link(destination: page) {
                pageRow(Text("Open in Apple Music")) {
                    Image(systemName: "arrow.up.right")
                        .scalingFont(size: 11, weight: .semibold)
                        .foregroundStyle(.tertiary)
                }
            }
        case .prefecture, .heard:
            EmptyView()
        }
    }

    private func pageRow(_ label: Text, @ViewBuilder accessory: () -> some View) -> some View {
        HStack(spacing: 12) {
            label
                .scalingFont(size: 14, weight: .medium)
                .frame(maxWidth: .infinity, alignment: .leading)
            accessory()
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 13)
        .contentShape(.rect)
    }

    // MARK: - The years

    private struct Year {
        let year: Int
        let events: [Event]
    }

    /// The events a year at a time, latest first — the year each was held in,
    /// as the Passport files it.
    private func byYear(_ events: [Event]) -> [Year] {
        var order: [Int] = []
        var buckets: [Int: [Event]] = [:]
        for event in events {
            let year = PassportStats.year(of: event)
            if buckets[year] == nil { order.append(year) }
            buckets[year, default: []].append(event)
        }
        return order.map { Year(year: $0, events: buckets[$0] ?? []) }
    }
}

#Preview {
    NavigationStack {
        AttendedHistoryView(link: AttendedLink(subject: .performer(PreviewData.events[0].performers.first?.name ?? "")))
    }
    .library(EventStore.preview)
}
