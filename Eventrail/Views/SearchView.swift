import SwiftUI

/// Searches publicly accessible Eventernote pages — its events, its
/// performers and its halls — and opens the lists the site keeps of its own,
/// and the page a link pasted into the field points at. Nothing tagged here is
/// written back to Eventernote.
///
/// Event results can be narrowed — ahead or past, the days, an area — and run
/// either way round by date, from the filter sheet the bar's filter opens; see
/// ``SearchFilter`` for which of that the site answers and which is held here.
struct SearchView: View {
    @Environment(EventStore.self) private var store
    /// Where each row's hall stands, for an area held here — see
    /// ``SearchFilter/holdsArea``.
    @Environment(VenueRegions.self) private var regions
    @PlaceNaming private var places

    /// A term handed in from outside the app — Spotlight's Search in App, or
    /// Siri — typed into the field and searched for as if submitted, then let
    /// go of.
    var request: Binding<String?> = .constant(nil)

    @State private var query = ""
    @State private var scope: SearchScope = .events
    @State private var events = Feed<Event>()
    @State private var performers = Feed<PerformerProfile>()
    @State private var venues = Feed<PlaceListing>()
    @State private var openEvent: Event?
    /// What is pushed over the results — one of the site's lists, a
    /// performer, a hall — so a search handed in from outside the app can go
    /// back to them (``takeRequest()``).
    @State private var path = NavigationPath()
    /// What event results are narrowed to. Kept across searches, as a search
    /// form keeps its fields, until the reader clears it.
    @State private var filter = SearchFilter()
    /// Whether the filter sheet is open — see ``FilterSheet``.
    @State private var isFiltering = false
    /// Which way round the event results run. Kept across searches with the
    /// filter.
    @State private var order = SearchOrder.newestFirst
    /// Pages read in a row without one more row surviving the filter — see
    /// ``readOn()``.
    @State private var fruitlessPages = 0
    /// The reading on going now — see ``readOn()``. A task of its own rather
    /// than the asking row's: while an area is held here it waits on the
    /// halls of what it read, and the row that asked can be redrawn, or give
    /// way to a spinner, meanwhile.
    @State private var readingOn: Task<Void, Never>?
    /// Counts each reading on, finished or let go, so the rows at the foot
    /// ask again for the next.
    @State private var readOnTurn = 0
    /// Whether the search is still finding the first page worth reading — see
    /// ``firstPage(of:pages:reading:filter:)``.
    @State private var isSkipping = false
    /// What each of the site's own lists is narrowed to, kept here rather than
    /// by the screen so it lasts from one visit to the next, as the search's
    /// own filter lasts from one search to the next — see ``SiteListingView``.
    @State private var todayFilter = SearchFilter()
    @State private var justAddedFilter = SearchFilter()
    /// What the link in the field was read as — see ``readLink(_:)``.
    @State private var linkRead: LinkRead?

    /// What a link pasted into the field points at, read off the site.
    private enum LinkTarget {
        case event(Event)
        case performer(PerformerProfile)
        case venue(PlaceListing)
    }

    /// One link's read, kept with the link it was of, so a read of the last
    /// link is never shown under the next.
    private struct LinkRead {
        enum Outcome {
            case found(LinkTarget)
            case failed(String)
        }

        let link: EventernoteLink
        let outcome: Outcome
    }

    /// Everything a search is made of: any of it changing starts a new one.
    /// Not only what the site is asked: what is held here by date decides
    /// which page the reading starts on. Prefectures held here are not in it
    /// — they narrow what has been read without reading it again.
    private struct Request: Hashable {
        let term: String
        let scope: SearchScope
        let reading: SearchFilter.Reading
        let order: SearchOrder
    }

    private var asked: Request {
        Request(term: term, scope: scope, reading: filter.reading, order: order)
    }

    /// The search the results on screen answer, and when they came: a page
    /// popped back off them, or the tab come back to, starts the task again,
    /// and asked again it put the spinner back over everything read and the
    /// place scrolled to. Nil once another is asked, or where it failed.
    @State private var answered: (request: Request, at: Date)?

    private var isAnswered: Bool {
        guard let answered, answered.request == asked else { return false }
        return Freshness.holds(answered.at)
    }

    /// How many pages are read for a filter that turns up nothing new in them
    /// before the reading waits on the reader — see ``readOn()``.
    private static let fruitlessLimit = 5

    private var term: String {
        query.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// The Eventernote page the field holds a link to, if it does — opened
    /// rather than searched for (``EventernoteLink``).
    private var link: EventernoteLink? { EventernoteLink(in: term) }

    var body: some View {
        NavigationStack(path: $path) {
            ScrollView {
                if term.isEmpty {
                    startingPoints
                } else if let link {
                    linkResult(link)
                } else {
                    results
                }
            }
            // Event results are narrowed and ordered from the bar.
            .toolbar {
                if scope == .events, !term.isEmpty, link == nil {
                    ToolbarItem(placement: .primaryAction) {
                        FilterButton(title: "Filter & Sort", active: tokens.count) { isFiltering = true }
                    }
                }
            }
            // Beside an open iPhone Duo's fold, events, performers or venues
            // is chosen here rather than in the system's bar — see
            // ``SearchScopes``. Inside the search field's reach, so it hears
            // whether the search is up.
            .safeAreaBar(edge: .top) { BesideFoldScopes(scope: $scope) }
            .washBackground()
            .navigationTitle("Search")
            .largeTitleOnMac(Text("Search"))
            .searchable(text: $query, prompt: Text(scope.prompt))
            .searchPresentationToolbarBehavior(searchToolbarBehavior)
            .modifier(SearchScopes(scope: $scope))
            .onSubmit(of: .search) { if link == nil { store.remember(search: term) } }
            .navigationDestination(for: SiteListing.self) { listing in
                switch listing {
                case .today: SiteListingView(listing: listing, filter: $todayFilter)
                case .justAdded: SiteListingView(listing: listing, filter: $justAddedFilter)
                }
            }
            .navigationDestination(for: PerformerDirectory.self) { directory in
                switch directory {
                case .browse: PerformerDirectoryView()
                case .initial(let initial): PerformerInitialView(initial: initial)
                }
            }
            .navigationDestination(for: VenueDirectory.self) { directory in
                switch directory {
                case .browse: VenueDirectoryView()
                case .prefecture(let prefecture):
                    VenuePrefectureView(prefecture: prefecture) { path.append(VenueLink.place($0)) }
                }
            }
            .venueDestination()
            // Beside the results on an open iPhone Duo.
            .eventPane($openEvent)
            .task(id: asked) { if !isAnswered { await search() } }
            .sheet(isPresented: $isFiltering) { filterSheet.macSheetSize(.form) }
            // A row is shown only once its hall is placed, while the area is
            // held here, so the halls of what has been read go on being placed.
            .placingHalls(while: scope == .events && filter.holdsArea) { events.items }
            // Prefectures changed here read nothing again, so the count of
            // fruitless pages starts over for what they now leave.
            .onChange(of: filter.area) { fruitlessPages = 0 }
            .task(id: link) { await readLink(link) }
            .onChange(of: request.wrappedValue, initial: true) { takeRequest() }
        }
    }

    /// Searches events for the term handed in, and remembers it as a search
    /// submitted here is remembered.
    private func takeRequest() {
        guard let handed = request.wrappedValue else { return }
        request.wrappedValue = nil
        // Back to the results: a page left pushed over them stood in front of
        // the search it was handed, which showed only once it was backed out of.
        path = NavigationPath()
        scope = .events
        query = handed
        if link == nil { store.remember(search: term) }
    }

    /// The bar keeps its title, and its filter, while a search is up. Left to
    /// hide it, an iPhone took the filter away for as long as the results
    /// were on screen — the bar is the only way to it but the tokens — and
    /// an iPad took the large title's leading margin away and left the title
    /// standing on the edge of the screen, half off it, whether or not the
    /// screen was parted beside the results (iPadOS 27.1).
    private var searchToolbarBehavior: SearchPresentationToolbarBehavior { .avoidHidingContent }

    /// Runs the search the field currently describes.
    ///
    /// `task(id:)` cancels this when the reader types again, so the pause at the
    /// top is what keeps a request from going out per keystroke.
    private func search() async {
        let asked = asked
        let term = term
        let filter = filter
        let order = order
        answered = nil
        fruitlessPages = 0
        isSkipping = false
        // A reading on of the last search's results has nothing to say here.
        readingOn?.cancel()
        readingOn = nil
        readOnTurn += 1
        // A link is opened rather than searched for — see ``readLink(_:)``.
        guard !term.isEmpty, EventernoteLink(in: term) == nil else {
            events.clear()
            performers.clear()
            venues.clear()
            return
        }
        try? await Task.sleep(for: .milliseconds(350))
        guard !Task.isCancelled else { return }

        let failure: String?
        switch asked.scope {
        case .events:
            let areaID = filter.siteAreaID
            let source: Feed<Event>.Source = { page in
                try await EventernoteClient.shared.searchEvents(keyword: term, areaID: areaID,
                                                                order: order, page: page)
            }
            await events.load(from: source)
            // Where the rows the filter wants begin pages in, the pages in
            // front are skipped rather than read (``Feed/skip(to:)``).
            if let last = events.items.last, events.hasMore,
               filter.comesBeforeMatches(last, reading: order) {
                isSkipping = true
                defer { isSkipping = false }
                let pages = (events.total + EventernoteClient.pageSize - 1) / EventernoteClient.pageSize
                await events.skip {
                    try await Self.firstPage(of: source, pages: pages, reading: order, filter: filter)
                }
            }
            store.remember(events.items)
            failure = events.failure
        case .performers:
            await performers.load { page in
                try await EventernoteClient.shared.searchPerformers(keyword: term, page: page)
            }
            failure = performers.failure
        case .venues:
            await venues.load { page in
                try await EventernoteClient.shared.searchVenues(keyword: term, page: page)
            }
            failure = venues.failure
        }
        guard !Task.isCancelled, failure == nil else { return }
        answered = (asked, .now)
    }

    // MARK: - A link

    /// Reads what a link in the field points at — the event's page, the
    /// performer's, the hall's — for a row to open it by. An event already
    /// held is shown as held; anything else is asked for, after the pause a
    /// search takes, since `task(id:)` cancels this as the field changes.
    private func readLink(_ link: EventernoteLink?) async {
        guard let link else { return }
        // Found already, and only come back to.
        if let linkRead, linkRead.link == link, case .found = linkRead.outcome { return }
        try? await Task.sleep(for: .milliseconds(350))
        guard !Task.isCancelled else { return }
        do {
            let target = try await target(of: link)
            guard !Task.isCancelled else { return }
            linkRead = LinkRead(link: link, outcome: .found(target))
        } catch {
            guard !Task.isCancelled else { return }
            linkRead = LinkRead(link: link, outcome: .failed(error.localizedDescription))
        }
    }

    private func target(of link: EventernoteLink) async throws -> LinkTarget {
        switch link {
        case .event(let id):
            if let held = store.event(id: id) { return .event(held) }
            return .event(try await store.readEvent(id: id))
        case .performer(let slug, let id):
            return .performer(try await EventernoteClient.shared.performer(slug: slug, id: id))
        case .venue(let id):
            let venue = try await EventernoteClient.shared.venue(id: id)
            return .venue(PlaceListing(id: venue.id, name: venue.name))
        }
    }

    /// The one row a link comes to, as a search would have listed it.
    @ViewBuilder
    private func linkResult(_ link: EventernoteLink) -> some View {
        if let read = linkRead, read.link == link {
            switch read.outcome {
            case .failed(let failure):
                SearchFailure(message: failure) {
                    linkRead = nil
                    await readLink(link)
                }
            case .found(let target):
                LazyVStack(alignment: .leading, spacing: 9) {
                    SectionLabel(label: "From an Eventernote link")
                    switch target {
                    case .event(let event): SearchResultRow(event: event) { openEvent = event }
                    case .performer(let performer): PerformerRow(performer: performer)
                    case .venue(let place): VenueRow(place: place)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
            }
        } else {
            SearchProgress()
        }
    }

    // MARK: - Results

    @ViewBuilder
    private var results: some View {
        switch scope {
        case .events: eventResults
        case .performers: performerResults
        case .venues: venueResults
        }
    }

    @ViewBuilder
    private var eventResults: some View {
        if events.isLoading || isSkipping || isPlacingFirstHalls {
            SearchProgress()
        } else if let failure = events.failure {
            SearchFailure(message: failure) { await search() }
        } else if events.isEmptyResult, !filter.isNarrowing {
            ContentUnavailableView.search(text: term)
                .padding(.top, 48)
        } else if events.page > 0, shownEvents.isEmpty, hasEveryMatch {
            VStack(spacing: 14) {
                tokenRow
                nothingMatches
            }
            .padding(.vertical, 8)
        } else if shownEvents.isEmpty, !isWaitingOnReader, events.moreFailure == nil {
            // Reading on towards the first row the filter wants. With nothing
            // on screen there is no row to read on from, so it is done here.
            SearchProgress()
                .task(id: [events.items.count, readOnTurn]) { readOn() }
        } else {
            LazyVStack(alignment: .leading, spacing: 9) {
                tokenRow
                    .padding(.horizontal, -16)
                    .padding(.bottom, 4)
                SectionLabel(label: resultsLabel)

                ForEach(shownEvents) { event in
                    SearchResultRow(event: event) { openEvent = event }
                        // Held back here, the rows on screen are not the rows
                        // read, so the last few of them read on — and again
                        // with each reading on, for as long as they are in
                        // view and a page adds nothing to them.
                        .task(id: [events.items.count, readOnTurn]) {
                            if filter.holdsRows {
                                if shownEvents.suffix(4).contains(where: { $0.id == event.id }) { readOn() }
                            } else {
                                await store.pageOn(events, after: event)
                            }
                        }
                }

                FeedFooter(feed: events) { store.remember(events.items) }
                // Waiting on the halls of the page just read, which are
                // placed before it is judged.
                if readingOn != nil, !events.isLoadingMore, events.moreFailure == nil {
                    SearchProgress(compact: true)
                }
                if isWaitingOnReader { keepLooking }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
        }
    }

    // MARK: - Narrowing

    /// The rows the filter leaves, in the site's order. Only what is held here
    /// is applied: what the site was asked it already applied.
    private var shownEvents: [Event] {
        guard filter.holdsRows else { return events.items }
        return events.items.filter { filter.matches($0, in: regions.prefecture(of: $0)) }
    }

    /// Whether nothing is on screen only because the halls of what has been
    /// read are still being placed — not yet a search that found nothing.
    private var isPlacingFirstHalls: Bool {
        filter.holdsArea && regions.isPlacing && shownEvents.isEmpty
    }

    /// Whether every row that could survive the filter has been read: the site
    /// has no page left, or the last row read is past anything the filter could
    /// want — see ``SearchFilter/comesAfterMatches(_:reading:)``.
    private var hasEveryMatch: Bool {
        guard events.hasMore, let last = events.items.last else { return true }
        return filter.comesAfterMatches(last, reading: order)
    }

    /// Whether the reading has stopped on its own, short of the end, for the
    /// reader to say whether to go on.
    private var isWaitingOnReader: Bool {
        filter.holdsRows && !hasEveryMatch && fruitlessPages >= Self.fruitlessLimit
            && events.moreFailure == nil && !events.isLoadingMore && readingOn == nil
    }

    /// The site's count, or — while rows are held back here — how many of them
    /// are on screen out of it, and whether more may yet turn up.
    private var resultsLabel: LocalizedStringKey {
        let results = Text("^[\(events.total) result](inflect: true)")
        guard filter.holdsRows else {
            return "^[\(events.total) result](inflect: true) on Eventernote"
        }
        return hasEveryMatch
            ? "\(shownEvents.count) of \(results)"
            : "\(shownEvents.count) of \(results) so far"
    }

    /// Reads the next page for a filter held here.
    ///
    /// The site cannot be asked for "upcoming", so the rows the filter wants
    /// are read for. The pages wholly in front of them are skipped
    /// as the search starts — see ``firstPage(of:pages:reading:filter:)`` — so
    /// from there on nearly every page adds to the screen. Should one run of
    /// pages not, the reading stops after ``fruitlessLimit`` of them and waits
    /// on Keep Looking: a site asked too fast stops answering the app
    /// altogether.
    ///
    /// While the area is held here a page is judged only once the halls on it
    /// are placed (``placedHalls()``), since a row is shown only once its hall
    /// is: judged as it landed, every page looked fruitless, and the reading
    /// raced five pages ahead of the placing and stopped on Keep Looking.
    ///
    /// One at a time, in a task of its own (``readingOn``); a reading on
    /// finished moves ``readOnTurn`` on, and the rows at the foot ask again.
    private func readOn() {
        guard readingOn == nil, filter.holdsRows, !isSkipping, !hasEveryMatch,
              fruitlessPages < Self.fruitlessLimit,
              events.moreFailure == nil, !events.isLoading, !events.isLoadingMore
        else { return }
        let turn = readOnTurn
        readingOn = Task {
            let shown = shownEvents.count
            await events.loadMore()
            store.remember(events.items)
            await placedHalls()
            // A new search has taken over, and owns what is said of it.
            guard turn == readOnTurn else { return }
            fruitlessPages = shownEvents.count > shown ? 0 : fruitlessPages + 1
            readingOn = nil
            readOnTurn += 1
        }
    }

    /// While the area is held here, waits for the halls of the rows read to
    /// be placed (``SwiftUI/View/placingHalls(while:of:)``) — for as long as
    /// the placing gets somewhere. A second with none placed and nothing
    /// placing means it has stopped: the site has stopped answering, or the
    /// rest can't be placed.
    private func placedHalls() async {
        guard filter.holdsArea else { return }
        var pending = regions.pendingCount(events.items)
        var stillFor = 0
        while pending > 0, stillFor < 2 {
            try? await Task.sleep(for: .milliseconds(500))
            guard !Task.isCancelled else { return }
            let now = regions.pendingCount(events.items)
            stillFor = now < pending || regions.isPlacing ? 0 : stillFor + 1
            pending = now
        }
    }

    /// The first page of a listing in date order that can hold a row the
    /// filter wants — found by halving, a page asked at a time, rather than by
    /// reading every page in front of it. A listing of 349 results takes four
    /// pages to search this way, and a listing of thousands a dozen.
    ///
    /// A page whose last row is still in front of the rows wanted is wholly in
    /// front of them, since the listing is in order; the first page whose last
    /// row is not is where they begin. Page 1 has already been read and is in
    /// front, or this would not be asked.
    ///
    /// Paced as every other read of several pages is (``ListingCache/pace``):
    /// a dozen pages asked back to back, the first of them straight after
    /// page 1, is the shape of traffic the site stops answering. The pause
    /// also ends the search as soon as the field moves on, before the next
    /// page is asked.
    nonisolated private static func firstPage(
        of source: Feed<Event>.Source, pages: Int, reading order: SearchOrder, filter: SearchFilter
    ) async throws -> Int {
        var low = 2
        var high = max(pages, 2)
        while low < high {
            let middle = (low + high) / 2
            try await Task.sleep(for: ListingCache.pace)
            let page = try await source(middle)
            guard let last = page.items.last else {
                // Past the end the site actually holds: look nearer.
                high = middle
                continue
            }
            if await filter.comesBeforeMatches(last, reading: order) {
                low = middle + 1
            } else {
                high = middle
            }
        }
        return low
    }

    /// Ahead or past, the days, the location, and the order — no counts, since only
    /// the pages read are known here.
    private var filterSheet: some View {
        FilterSheet(scope: Text("\(Text("Search")) · \(Text(verbatim: term))"),
                    isPristine: !filter.isNarrowing, reset: { filter = SearchFilter() }) {
            UpcomingPastSection(when: $filter.when)
            // The site's listing reaches back, so the days do too.
            DateFilterSection(filter: $filter.date, events: nil)
            AreaFilterSection(filter: $filter.area, events: nil, overseas: .askedOfSite)
            SortSection(selection: $order, options: SearchOrder.allCases, label: \.label)
        }
    }

    /// What the results are held to, under the field's scopes, while they are
    /// held to anything.
    @ViewBuilder
    private var tokenRow: some View {
        if filter.isNarrowing {
            FilterTokens(tokens: tokens,
                         note: order == .newestFirst ? nil : Text(order.label),
                         open: { isFiltering = true }) {
                filter = SearchFilter()
            }
        }
    }

    private var tokens: [FilterToken] { filter.tokens(in: places, editing: $filter) }

    /// Nothing the site sent survives the filter: a way back for each part of
    /// it, then all of it.
    private var nothingMatches: some View {
        FilterNoMatches(active: tokens.count, ways: filter.loosenings(in: places, editing: $filter))
            .padding(.horizontal, 16)
    }

    /// Where the reading stopped short of the end, and the way on.
    private var keepLooking: some View {
        HStack(spacing: 10) {
            Text("^[\(events.items.count) result](inflect: true) read so far. The rest may hold more.")
                .scalingFont(size: 12.5, weight: .semibold)
                .frame(maxWidth: .infinity, alignment: .leading)
                .fixedSize(horizontal: false, vertical: true)
            Button("Keep Looking") {
                fruitlessPages = 0
                readOn()
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 11)
        .panel()
    }

    @ViewBuilder
    private var performerResults: some View {
        // No page yet is a search still to be sent, not one that found none.
        if performers.isLoading || performers.page == 0 {
            SearchProgress()
        } else if let failure = performers.failure {
            SearchFailure(message: failure) { await search() }
        } else if performers.isEmptyResult {
            ContentUnavailableView.search(text: term)
                .padding(.top, 48)
        } else {
            LazyVStack(alignment: .leading, spacing: 9) {
                SectionLabel(label: "^[\(performers.total) performer](inflect: true) on Eventernote")

                ForEach(performers.items) { performer in
                    PerformerRow(performer: performer)
                        .task {
                            guard performers.isNearEnd(performer) else { return }
                            await performers.loadMore()
                        }
                }

                FeedFooter(feed: performers)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
        }
    }

    /// The halls the site files under the term, a page at a time — each one's
    /// own page a tap away, where its address, its map and what is on there
    /// are read.
    @ViewBuilder
    private var venueResults: some View {
        // No page yet is a search still to be sent, not one that found none.
        if venues.isLoading || venues.page == 0 {
            SearchProgress()
        } else if let failure = venues.failure {
            SearchFailure(message: failure) { await search() }
        } else if venues.isEmptyResult {
            ContentUnavailableView.search(text: term)
                .padding(.top, 48)
        } else {
            LazyVStack(alignment: .leading, spacing: 9) {
                SectionLabel(label: "^[\(venues.total) venue](inflect: true) on Eventernote")

                ForEach(venues.items) { place in
                    VenueRow(place: place)
                        .task {
                            guard venues.isNearEnd(place) else { return }
                            await venues.loadMore()
                        }
                }

                FeedFooter(feed: venues)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
        }
    }

    // MARK: - Before a search

    private var recentSearches: [String] { store.recentSearches }

    private var startingPoints: some View {
        VStack(alignment: .leading, spacing: 12) {
            siteListings

            if !recentSearches.isEmpty {
                HStack(alignment: .firstTextBaseline) {
                    // Not a ``SectionLabel``: that carries its own inset, and
                    // this one is set by the row it shares with Clear.
                    Text("Recent")
                        .scalingFont(size: 11.5, weight: .semibold)
                        .kerning(0.35)
                        .textCase(.uppercase)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button { store.clearRecentSearches() } label: {
                        Text("Clear")
                            .scalingFont(size: 12, weight: .medium)
                            .foregroundStyle(Color.brandTint)
                            .widerTapArea()
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 4)

                FlowLayout(spacing: 8) {
                    ForEach(recentSearches, id: \.self) { recent in
                        // Padded inside the button: outside it, only the
                        // word took a tap, and the pill round it none.
                        Button { query = recent } label: {
                            Text(verbatim: recent)
                                .font(.system(size: 13, weight: .medium))
                                .lineLimit(1)
                                .padding(.horizontal, 14)
                                .padding(.vertical, 9)
                                .contentShape(.capsule)
                        }
                        .buttonStyle(.plain)
                        .capsulePanel()
                    }
                }
            }
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 10)
    }

    /// The lists the site keeps of its own — what is on today, what was added
    /// last, and its directories of performers and of halls. Above the recent
    /// searches, so they stay where they are however many of those there are.
    /// Nothing is read until one is opened.
    private var siteListings: some View {
        VStack(spacing: 9) {
            ForEach(SiteListing.allCases, id: \.self) { listing in
                NavigationLink(value: listing) {
                    StartingPointRow(symbol: listing.symbol, title: Text(listing.title),
                                     detail: listing.detail(on: Event.siteDay(of: .now)))
                }
                .buttonStyle(.plain)
                .panel()
            }
            NavigationLink(value: PerformerDirectory.browse) {
                StartingPointRow(symbol: "music.mic", title: Text("Performers"),
                                 detail: Text("Popular, new and by kana"))
            }
            .buttonStyle(.plain)
            .panel()
            NavigationLink(value: VenueDirectory.browse) {
                StartingPointRow(symbol: "building.2", title: Text("Venues"),
                                 detail: Text("By prefecture"))
            }
            .buttonStyle(.plain)
            .panel()
        }
    }
}

/// The way into one of the site's own lists, from the Search tab before
/// anything is typed: what it is, and a line about it — for today's, which
/// day that is on the site's calendar, which is not the reader's own
/// everywhere.
private struct StartingPointRow: View {
    let symbol: String
    let title: Text
    let detail: Text

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: symbol)
                .scalingFont(size: 14, weight: .semibold)
                .foregroundStyle(Color.brandTint)
                .frame(width: 20)
            VStack(alignment: .leading, spacing: 3) {
                title
                    .scalingFont(size: 14.5, weight: .semibold)
                detail
                    .scalingFont(size: 12)
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            RowChevron()
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .contentShape(.rect)
    }
}

/// A search result. The circular control adds the event to the library, and
/// gives way to where it stands once it is there (``LibraryToggle``). A press
/// held on the row takes it out again, asking first.
struct SearchResultRow: View {
    @Environment(EventStore.self) private var store
    /// Which clock the day and times are printed on — see ``TimeDisplay``.
    @AppStorage(TimeDisplay.storageKey) private var timeDisplay = TimeDisplay.venue
    let event: Event
    let open: () -> Void

    @State private var isConfirmingRemoval = false

    /// A search row carries no head count, so it shows what the row does know
    /// — the listed head count where there is one, and otherwise whatever the
    /// row would have said about the time anyway.
    private var detail: Text {
        guard let listed = event.listedAttendees else { return event.shown(on: timeDisplay).timeDetail }
        return Text("\(listed.formatted()) going")
    }

    var body: some View {
        let status = store.status(for: event)
        EventRowContent(event: event, detail: detail,
                        marks: status == .untracked ? nil : status.rowText, opens: open, trailing: {
            LibraryToggle(event: event)
        })
        .contentShape(.rect)
        .onTapGesture(perform: open)
        .marksEventBeside(event.id)
        .panel()
        .contentShape(.contextMenuPreview, .rect(cornerRadius: 26, style: .continuous))
        .contextMenu {
            if store.isInLibrary(event) {
                Button("Remove Event…", systemImage: "trash", role: .destructive) { isConfirmingRemoval = true }
            } else {
                Button("Add Event", systemImage: "plus") {
                    withAnimation(.snappy) { store.toggleLibraryMembership(event) }
                }
            }
        }
        .confirmingRemoval(isPresented: $isConfirmingRemoval) {
            withAnimation(.snappy) { store.remove(CollectionOfOne(event)) }
        }
    }
}

/// The wait while Eventernote answers.
struct SearchProgress: View {
    var compact = false

    var body: some View {
        ProgressView()
            .controlSize(.regular)
            .frame(maxWidth: .infinity)
            .padding(.top, compact ? 12 : 60)
            .padding(.bottom, compact ? 12 : 0)
    }
}

/// What sits under a paged listing: a spinner while the next page is on its
/// way, or why it did not arrive and a Try Again. Without the second a failed
/// page looked exactly like the end of the listing.
struct FeedFooter<Item: Identifiable & Sendable>: View {
    let feed: Feed<Item>
    /// What the screen does with the rows once a retried page lands.
    var landed: () -> Void = {}

    var body: some View {
        if let failure = feed.moreFailure {
            HStack(spacing: 10) {
                Image(systemName: "wifi.exclamationmark")
                    .scalingFont(size: 13, weight: .semibold)
                    .foregroundStyle(Color.favorite)
                    .frame(width: 18)
                Text(verbatim: failure)
                    .scalingFont(size: 12.5, weight: .semibold)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .fixedSize(horizontal: false, vertical: true)
                Button("Try Again") {
                    Task {
                        await feed.retryMore()
                        landed()
                    }
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 11)
            .panel()
        } else if feed.isLoadingMore {
            SearchProgress(compact: true)
        }
    }
}

/// Eventernote could not be reached. The reader is told which, and can retry.
struct SearchFailure: View {
    let message: String
    let retry: () async -> Void

    var body: some View {
        ContentUnavailableView {
            Label("Search Unavailable", systemImage: "wifi.exclamationmark")
        } description: {
            Text(verbatim: message)
        } actions: {
            Button("Try Again") { Task { await retry() } }
                .buttonStyle(.bordered)
        }
        .padding(.top, 40)
    }
}

#Preview {
    SearchView()
        .library(EventStore.preview)
}

/// Events, performers or venues: the system's scope bar under the search
/// field — or, beside an open iPhone Duo's fold, the same choice over the
/// results (``BesideFoldScopes``).
///
/// The system centres its scope bar across the whole screen, where it ran
/// over the event open beside the results, and nothing moves it. So there
/// the system is handed no scopes and the results carry their own, in the
/// half they choose between. The system's scopes are emptied rather than
/// taken off, so nothing under them is rebuilt as the Duo opens and folds.
private struct SearchScopes: ViewModifier {
    @Environment(\.opensEventsBeside) private var besideFold
    @Binding var scope: SearchScope

    func body(content: Content) -> some View {
        content
            .searchScopes($scope) {
                if !besideFold {
                    ForEach(SearchScope.allCases) { option in
                        Text(option.label).tag(option)
                    }
                }
            }
    }
}

private extension SearchScope {
    /// What the empty field says it searches.
    var prompt: LocalizedStringKey {
        switch self {
        case .events: "Search Eventernote events"
        case .performers: "Search Eventernote performers"
        case .venues: "Search Eventernote venues"
        }
    }
}

/// Events, performers or venues over the results beside an open iPhone Duo's
/// fold, shown while the search is up, as the system's scope bar would be. A view
/// of its own so it can ask whether it is: only what the search field is
/// attached to is told.
private struct BesideFoldScopes: View {
    @Environment(\.opensEventsBeside) private var besideFold
    @Environment(\.isSearching) private var isSearching
    @Binding var scope: SearchScope

    var body: some View {
        if besideFold, isSearching {
            Picker("Search", selection: $scope) {
                ForEach(SearchScope.allCases) { option in
                    Text(option.label).tag(option)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
        }
    }
}
