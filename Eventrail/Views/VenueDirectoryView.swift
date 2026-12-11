import SwiftUI

/// The way into the site's directory of venues, from the Search tab before
/// anything is typed.
nonisolated enum VenueDirectory: Hashable {
    /// Every prefecture, by area.
    case browse
    /// Every hall filed under one prefecture.
    case prefecture(PrefectureListing)
}

/// The site's directory of venues: every prefecture, with how many halls it
/// files there, grouped as Search's Area filter groups them and 海外 last —
/// each opening the halls filed under it. The site's own `/places` pages,
/// read as the performers' directory is. Nothing is written back.
struct VenueDirectoryView: View {
    @Environment(RefreshNotices.self) private var notices: RefreshNotices?
    @PlaceNaming private var places

    @State private var page = DirectoryPage(key: "directory/places", read: Self.read)

    nonisolated private static func read() async throws -> CachedDirectory {
        CachedDirectory(prefectures: try await EventernoteClient.shared.prefectures())
    }

    /// One of the site's areas and the prefectures in it, in the site's
    /// order — or, last, whatever the site files outside them: 海外.
    private struct Area: Identifiable {
        let id: String
        /// Named as ``PlaceNames`` names it.
        let label: Text
        let prefectures: [PrefectureListing]

        static func areas(of prefectures: [PrefectureListing], named places: PlaceNames) -> [Area] {
            let placed = Set(Region.allCases.flatMap(\.prefectures))
            let areas = Region.allCases.map { region in
                Area(id: region.rawValue, label: places.name(of: region),
                     prefectures: prefectures.filter { region.prefectures.contains($0.name) })
            } + [Area(id: "overseas", label: places.overseas,
                      prefectures: prefectures.filter { !placed.contains($0.name) })]
            return areas.filter { !$0.prefectures.isEmpty }
        }
    }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 9) {
                DirectoryContent(page: page) { content in
                    ForEach(Area.areas(of: content.prefectures, named: places)) { area in
                        SectionLabel(text: area.label)
                            .padding(.top, area.id == Region.allCases.first?.rawValue ? 0 : 8)
                        PrefectureGrid(prefectures: area.prefectures)
                    }
                    Footnote(Text("Every venue on Eventernote, filed by the prefecture it is in."),
                             updated: content.readAt)
                        .padding(.horizontal, 10)
                        .padding(.top, 6)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
        }
        .washBackground()
        .navigationTitle("Venues")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Menu {
                    EventernotePageItems(page: EventernoteClient.venueDirectoryURL, isRefreshing: page.isReading) {
                        Task { notices?.report(await page.refresh(), byHand: true) }
                    }
                } label: {
                    Label("More", systemImage: "ellipsis")
                }
                .menuOrder(.fixed)
            }
        }
        .task {
            if let notice = await page.open() { notices?.report(notice, byHand: false) }
        }
    }
}

/// Every hall the site files under one prefecture — the whole of it on one
/// page, as the site prints it — filed as Contacts files names: by the kana
/// each is read with, then the letter, then #, with the system's index down
/// the trailing edge (``VenueIndex``).
///
/// A field under the title narrows it to the halls whose name, or the reading
/// they are filed by, holds every word typed, folded as My Events' search
/// folds (``LibrarySearch``). Only what was read is searched; nothing is asked
/// of the site, and the words aren't remembered.
struct VenuePrefectureView: View {
    @Environment(RefreshNotices.self) private var notices: RefreshNotices?
    @PlaceNaming private var places

    let prefecture: PrefectureListing
    /// Pushes a hall onto the stack this page is on — see ``VenueRow/open``.
    let open: (PlaceListing) -> Void
    @State private var page: DirectoryPage
    /// The copy on screen filed, worked out off the main actor whenever a
    /// read lands — 東京都's six thousand halls are read name by name.
    @State private var filed: Filed?
    @State private var query = ""

    private struct Filed {
        let readAt: Date
        let index: VenueIndex
    }

    init(prefecture: PrefectureListing, open: @escaping (PlaceListing) -> Void) {
        self.prefecture = prefecture
        self.open = open
        _page = State(initialValue: DirectoryPage(key: "directory/prefecture/\(prefecture.id)",
                                                  read: Self.reader(of: prefecture.id)))
    }

    nonisolated private static func reader(of id: Int) -> @Sendable () async throws -> CachedDirectory {
        { CachedDirectory(places: try await EventernoteClient.shared.venues(inPrefecture: id)) }
    }

    @concurrent private nonisolated static func file(_ places: [PlaceListing]) async -> VenueIndex {
        VenueIndex(places: places)
    }

    var body: some View {
        List {
            DirectoryContent(page: page) { content in
                if let filed, filed.readAt == content.readAt {
                    let search = LibrarySearch(query)
                    let sections = filed.index.sections(matching: search)
                    let count = search.isEmpty ? content.places.count : sections.reduce(0) { $0 + $1.places.count }
                    if count > 0 {
                        SectionLabel(label: "^[\(count) venue](inflect: true)")
                            .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 2, trailing: 16))
                    } else if !search.isEmpty {
                        ContentUnavailableView.search(text: query.trimmingCharacters(in: .whitespacesAndNewlines))
                            .padding(.top, 40)
                    }
                    ForEach(sections) { section in
                        Section {
                            ForEach(section.places) { place in
                                VenueRow(place: place) { open(place) }
                                    .listRowInsets(GroupHeader.rowInsets)
                            }
                        } header: {
                            GroupHeader(label: Text(verbatim: section.label),
                                        count: Text("^[\(section.places.count) venue](inflect: true)"))
                                .listRowInsets(GroupHeader.insets)
                        }
                        .sectionIndexLabel(section.label)
                    }
                    if search.isEmpty {
                        Footnote(Text("Every venue on Eventernote in \(places.spelling(ofPrefecture: prefecture.name)), from its public pages."),
                                 updated: content.readAt)
                            .listRowInsets(EdgeInsets(top: 12, leading: 26, bottom: 8, trailing: 26))
                    }
                } else {
                    SearchProgress()
                }
            }
            .listRowBackground(Color.clear)
            .listRowSeparator(.hidden)
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .listSectionIndexVisibility(.visible)
        .monthSections()
        .washBackground()
        .navigationTitle(places.name(ofPrefecture: prefecture.name))
        .navigationBarTitleDisplayMode(.inline)
        // Under the title, where the page is: the field at the foot is the
        // Search tab's own, which asks Eventernote.
        .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always),
                    prompt: Text("Venue name"))
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Menu {
                    EventernotePageItems(page: EventernoteClient.venuesURL(inPrefecture: prefecture.id),
                                         isRefreshing: page.isReading) {
                        Task { notices?.report(await page.refresh(), byHand: true) }
                    }
                } label: {
                    Label("More", systemImage: "ellipsis")
                }
                .menuOrder(.fixed)
            }
        }
        .task {
            if let notice = await page.open() { notices?.report(notice, byHand: false) }
        }
        // Run again each time the page comes back into view — from a hall
        // pushed over it, say — so a read already filed is left as it is.
        .task(id: page.content?.readAt) {
            guard let content = page.content, filed?.readAt != content.readAt else { return }
            let index = await Self.file(content.places)
            // Kept only for the read still on screen: a refresh landing
            // meanwhile files its own copy, and this one, done after it, left
            // the list waiting for a filing that had already come.
            guard page.content?.readAt == content.readAt else { return }
            filed = Filed(readAt: content.readAt, index: index)
        }
    }
}

/// An area's prefectures as tiles, each with how many halls it holds.
private struct PrefectureGrid: View {
    @PlaceNaming private var places
    let prefectures: [PrefectureListing]

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 100), spacing: 8)], spacing: 8) {
            ForEach(prefectures) { prefecture in
                NavigationLink(value: VenueDirectory.prefecture(prefecture)) {
                    VStack(spacing: 3) {
                        places.name(ofPrefecture: prefecture.name)
                            .font(.system(size: 15, weight: .semibold))
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                        Text(prefecture.count, format: .number)
                            .font(.system(size: 10.5, weight: .medium))
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 10)
                    .padding(.horizontal, 6)
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .panel(cornerRadius: 16)
                .accessibilityLabel(Text("\(places.spelling(ofPrefecture: prefecture.name)), ^[\(prefecture.count) venue](inflect: true)"))
            }
        }
    }
}

#Preview {
    NavigationStack {
        VenueDirectoryView()
    }
    .library(EventStore.preview)
}
