import SwiftUI

/// The way into the site's directory of performers, from the Search tab
/// before anything is typed.
nonisolated enum PerformerDirectory: Hashable {
    /// Its three lists: the most followed, the newest, and the kana.
    case browse
    /// Every performer whose reading starts with one kana.
    case initial(KanaInitial)
}

/// The site's directory of performers: the hundred with the most fans, the
/// ones added last, and every kana a reading starts with, each opening the
/// performers filed under it — the site's own `/actors` pages, read as Search
/// reads any of the site's lists. Nothing is written back.
struct PerformerDirectoryView: View {
    enum DirectoryList: CaseIterable, Hashable {
        case popular, newest, kana

        var label: LocalizedStringKey {
            switch self {
            case .popular: "Popular"
            case .newest: "New"
            case .kana: "By Kana"
            }
        }
    }

    /// Opens on the most followed: the list worth browsing without a name in
    /// mind. Not remembered between visits.
    @State private var list: DirectoryList = .popular
    @State private var popular = DirectoryPage(key: "directory/popular", read: Self.readPopular)
    /// The directory's own page, which holds both the newest and the kana.
    @State private var index = DirectoryPage(key: "directory/index", read: Self.readIndex)

    nonisolated private static func readPopular() async throws -> CachedDirectory {
        CachedDirectory(performers: try await EventernoteClient.shared.popularPerformers())
    }

    nonisolated private static func readIndex() async throws -> CachedDirectory {
        let index = try await EventernoteClient.shared.performerIndex()
        return CachedDirectory(performers: index.newest, initials: index.initials)
    }

    private var page: DirectoryPage { list == .popular ? popular : index }

    var body: some View {
        let page = self.page
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 9) {
                Picker("List", selection: $list) {
                    ForEach(DirectoryList.allCases, id: \.self) { Text($0.label).tag($0) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .padding(.bottom, 6)

                DirectoryContent(page: page) { content in
                    switch list {
                    case .popular:
                        SectionLabel(label: "The \(content.performers.count) with the most fans")
                        ForEach(Array(content.performers.enumerated()), id: \.element.id) { rank, performer in
                            PerformerRow(performer: performer, rank: rank + 1)
                        }
                    case .newest:
                        SectionLabel(label: "Added to Eventernote last")
                        ForEach(content.performers) { PerformerRow(performer: $0) }
                    case .kana:
                        KanaGrid(initials: content.initials)
                    }
                    Footnote(updated: content.readAt)
                        .padding(.horizontal, 10)
                        .padding(.top, 6)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
        }
        .washBackground()
        .navigationTitle("Performers")
        .navigationBarTitleDisplayMode(.inline)
        .directoryScreen(page, at: pageURL, opening: list)
    }

    private var pageURL: URL? {
        list == .popular ? EventernoteClient.popularPerformersURL : EventernoteClient.performerDirectoryURL
    }
}

/// Every performer whose reading starts with one kana, in the order of their
/// readings — the whole of it on one page, as the site prints it, and searched
/// by name or reading as a prefecture's halls are.
struct PerformerInitialView: View {
    let initial: KanaInitial
    @State private var page: DirectoryPage
    @State private var filed: Filed?
    @State private var query = ""

    /// Each performer's name and reading, folded as a search folds them, in
    /// the page's order — once for each read of the page: a kana holds
    /// thousands, and each keystroke searches them all.
    private struct Filed {
        let readAt: Date
        let searched: [String]
    }

    init(initial: KanaInitial) {
        self.initial = initial
        _page = State(initialValue: DirectoryPage(key: "directory/initial/\(initial.kana)",
                                                  read: Self.reader(of: initial.kana)))
    }

    nonisolated private static func reader(of kana: String) -> @Sendable () async throws -> CachedDirectory {
        { CachedDirectory(performers: try await EventernoteClient.shared.performers(underInitial: kana)) }
    }

    @concurrent private nonisolated static func file(_ performers: [PerformerProfile]) async -> [String] {
        // A line apart, so no word is found straddling the two.
        performers.map { LibrarySearch.folded($0.name + "\n" + ($0.reading ?? "")) }
    }

    /// Those of the page `search` finds — all of them until they are filed.
    private func found(in content: CachedDirectory, by search: LibrarySearch) -> [PerformerProfile] {
        guard !search.isEmpty, let filed, filed.readAt == content.readAt else { return content.performers }
        return zip(content.performers, filed.searched).filter { search.matches(folded: $0.1) }.map(\.0)
    }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 9) {
                DirectoryContent(page: page) { content in
                    let search = LibrarySearch(query)
                    let performers = found(in: content, by: search)
                    if performers.isEmpty, !search.isEmpty {
                        ContentUnavailableView.search(text: query.trimmingCharacters(in: .whitespacesAndNewlines))
                            .padding(.top, 40)
                    } else {
                        SectionLabel(label: "^[\(performers.count) performer](inflect: true)")
                    }
                    ForEach(performers) { PerformerRow(performer: $0) }
                    if search.isEmpty {
                        Footnote(updated: content.readAt)
                            .padding(.horizontal, 10)
                            .padding(.top, 6)
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
        }
        .washBackground()
        .navigationTitle(Text(verbatim: "「\(initial.kana)」"))
        .navigationBarTitleDisplayMode(.inline)
        // Under the title, as over a prefecture's halls: the field at the foot
        // is the Search tab's own, which asks Eventernote.
        .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always),
                    prompt: Text("Performer name"))
        .directoryScreen(page, at: EventernoteClient.performersURL(underInitial: initial.kana))
        .task(id: page.content?.readAt) {
            guard let content = page.content, filed?.readAt != content.readAt else { return }
            let searched = await Self.file(content.performers)
            // Kept only for the read still on screen.
            guard page.content?.readAt == content.readAt else { return }
            filed = Filed(readAt: content.readAt, searched: searched)
        }
    }
}

/// The kana, laid out as the syllabary is — a row for each consonant, its
/// five vowels across — each with how many readings start with it.
private struct KanaGrid: View {
    let initials: [KanaInitial]

    /// The rows of the syllabary, a gap where a row has no kana for a vowel.
    private static let rows: [[String?]] = [
        ["あ", "い", "う", "え", "お"], ["か", "き", "く", "け", "こ"], ["さ", "し", "す", "せ", "そ"],
        ["た", "ち", "つ", "て", "と"], ["な", "に", "ぬ", "ね", "の"], ["は", "ひ", "ふ", "へ", "ほ"],
        ["ま", "み", "む", "め", "も"], ["や", nil, "ゆ", nil, "よ"], ["ら", "り", "る", "れ", "ろ"],
        ["わ", nil, "を", nil, "ん"],
    ]

    var body: some View {
        let byKana = Dictionary(initials.map { ($0.kana, $0) }) { first, _ in first }
        // Any kana the site lists that the syllabary above has no place for,
        // after it — so nothing the site files is out of reach.
        let placed = Set(Self.rows.joined().compactMap { $0 })
        let others = initials.filter { !placed.contains($0.kana) }
        Grid(horizontalSpacing: 8, verticalSpacing: 8) {
            ForEach(Self.rows.indices, id: \.self) { row in
                GridRow {
                    ForEach(Self.rows[row].indices, id: \.self) { column in
                        if let kana = Self.rows[row][column], let initial = byKana[kana] {
                            tile(initial)
                        } else {
                            Color.clear.gridCellUnsizedAxes([.horizontal, .vertical])
                        }
                    }
                }
            }
            ForEach(others.chunked(into: 5).indices, id: \.self) { row in
                GridRow {
                    ForEach(others.chunked(into: 5)[row], id: \.kana) { tile($0) }
                }
            }
        }
    }

    private func tile(_ initial: KanaInitial) -> some View {
        NavigationLink(value: PerformerDirectory.initial(initial)) {
            VStack(spacing: 3) {
                Text(verbatim: initial.kana)
                    .font(.system(size: 20, weight: .semibold))
                Text(initial.count, format: .number)
                    .font(.system(size: 10.5, weight: .medium))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 10)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .panel(cornerRadius: 16)
        .accessibilityLabel(Text("\(initial.kana), ^[\(initial.count) performer](inflect: true)"))
    }
}

private extension Array {
    /// The elements `size` at a time, the last run shorter where they do not
    /// divide evenly.
    func chunked(into size: Int) -> [[Element]] {
        stride(from: 0, to: count, by: size).map { Array(self[$0 ..< Swift.min($0 + size, count)]) }
    }
}

#Preview {
    NavigationStack {
        PerformerDirectoryView()
    }
    .library(EventStore.preview)
}
