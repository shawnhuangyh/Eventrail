import SwiftUI

/// One of the lists Eventernote keeps of its own rather than of anybody's —
/// the tabs over its event search. The third of them, the events of the
/// performers a member follows, is the Following tab; the fourth, the past,
/// is what Search's own Date filter reads.
nonisolated enum SiteListing: Hashable, CaseIterable {
    /// Everything on one date, on the site's calendar — today's, unless the
    /// reader picks another.
    case today
    /// The hundred events most recently added to the site.
    case justAdded
}

extension SiteListing {
    var title: LocalizedStringKey {
        switch self {
        case .today: "Today"
        case .justAdded: "Just Added"
        }
    }

    var symbol: String {
        switch self {
        case .today: "sun.max"
        case .justAdded: "sparkles"
        }
    }

    /// The line under the title, on the Search tab and on the screen alike:
    /// which day today is — the site's, which in the Americas is already
    /// tomorrow by the evening — or how much the newest list holds.
    func detail(on day: Date) -> Text {
        switch self {
        case .today:
            var style = Date.FormatStyle.dateTime.weekday(.wide).month(.wide).day()
            style.timeZone = Event.publishedZone
            return Text(day.formatted(style))
        case .justAdded:
            return Text("The latest \(EventernoteClient.newestCount) on Eventernote")
        }
    }

    /// What the small print says the list is, after when it was read.
    var footnote: Text {
        switch self {
        case .today:
            Text("Everything Eventernote lists for this date in Japan, earliest start first, from its public pages — nothing is written back.")
        case .justAdded:
            Text("The events most recently added to Eventernote, newest first, from its public pages — some already past, added late. Nothing is written back.")
        }
    }
}

/// One of the site's own lists in full, opened from the Search tab before
/// anything is typed: what is on today, or what was added last.
///
/// Read the way a performer's or a hall's page is read (see
/// ``ListingCache``): shown at once from what this device last read, and read
/// again by itself only once that has gone stale — or, for today's, once the
/// site's calendar has moved on to another day — and always from Refresh in
/// the ⋯ menu. Only the first page is read on the reader's behalf; the rest of
/// today's pages as the reader scrolls to them, and kept with it.
///
/// Each list keeps the half of ``SearchFilter`` the site leaves to it: today's
/// an area, which the site's search answers; the newest whether a date is
/// still ahead, held here over the hundred rows, since that list takes no
/// area and has a past in it.
struct SiteListingView: View {
    @Environment(EventStore.self) private var store
    /// Where each row's hall stands, for an area held here — see
    /// ``SearchFilter/holdsArea``.
    @Environment(VenueRegions.self) private var regions
    @PlaceNaming private var places
    @Environment(RefreshNotices.self) private var notices: RefreshNotices?
    @Environment(\.scenePhase) private var scenePhase

    let listing: SiteListing
    /// Kept by the Search tab, so it lasts from one visit to the next.
    @Binding var filter: SearchFilter

    /// The site's day the list is of. Moved on as the app comes back to the
    /// foreground on another one, unless the reader picked it.
    @State private var day = Event.siteDay(of: .now)
    /// Whether the reader picked the day rather than leaving it at today's —
    /// a day picked stays put as the site's midnight passes. Not remembered:
    /// the list opens on today's.
    @State private var isPickedDay = false
    /// Whether the calendar is open over the list, and the day it shows.
    @State private var isPickingDay = false
    @State private var shownInPicker = Date.now
    @State private var feed = Feed<Event>()
    /// Whether anything — a kept copy or a read — is on screen yet.
    @State private var hasRead = false
    /// Why the first read failed, with nothing on screen to fall back on.
    @State private var failure: String?
    /// Why the last read did not replace what is on screen, if it did not.
    @State private var refreshFailure: String?
    /// The read going on now and the list and day it is for, so a Refresh can
    /// wait for it — see ``refresh(byHand:)``. The day as well as the list:
    /// today's is one key whatever day it is, and a read of yesterday's that
    /// lands after the site's midnight is not put on screen.
    @State private var running: Task<RefreshNotice, Never>?
    @State private var runningFor: Shown?
    /// When what is on screen was read, so coming back to the app can tell
    /// whether it has gone stale meanwhile.
    @State private var readAt: Date?
    /// When the list was last refreshed by hand, so the flyers on it are asked
    /// about again with the rows — see ``EnvironmentValues/imagesCheckedSince``.
    @State private var imagesCheckedSince: Date?
    @State private var openEvent: Event?
    /// Whether the filter sheet is open — see ``FilterSheet``.
    @State private var isFiltering = false
    /// How many of the day's pages are read through by themselves while an
    /// area is held here — see ``isReadingThrough`` — moved on a run at a
    /// time by Keep Looking.
    @State private var readThrough = ListingCache.pageLimit

    /// Which list is on screen: changing any of it shows another.
    private struct Shown: Hashable {
        let key: String
        let day: Date
    }

    /// What the copy on screen is filed under in ``ListingCache``: one per
    /// area for today's, carrying the day it was read for — see ``show(_:)``
    /// — and one beside it for a day the reader picked, so looking at another
    /// day does not push today's out.
    private var cacheKey: String {
        switch listing {
        case .today: "site/\(isPickedDay ? "day" : "today")/\(filter.siteAreaID ?? 0)"
        case .justAdded: "site/new"
        }
    }

    /// What the list reads, a page at a time, for the day and area on screen.
    private var source: Feed<Event>.Source {
        switch listing {
        case .today:
            let day = day
            let areaID = filter.siteAreaID
            return { page in try await EventernoteClient.shared.events(on: day, areaID: areaID, page: page) }
        case .justAdded:
            // One page, and nothing behind it: never asked for a second.
            return { _ in try await EventernoteClient.shared.newestEvents() }
        }
    }

    private var pageURL: URL? {
        switch listing {
        case .today: EventernoteClient.pageURL(forEventsOn: day, areaID: filter.siteAreaID)
        case .justAdded: EventernoteClient.newestEventsURL
        }
    }

    /// The rows the filter leaves, in the site's order. Only what is held here
    /// is applied: what the site was asked it already applied.
    private var shownEvents: [Event] {
        guard filter.holdsRows else { return feed.items }
        return feed.items.filter { filter.matches($0, in: regions.prefecture(of: $0)) }
    }

    /// Whether nothing is on screen only because the halls of what has been
    /// read are still being placed, or the day's pages still read through —
    /// not yet a list with nothing in the area.
    private var isPlacingFirstHalls: Bool {
        filter.holdsArea && shownEvents.isEmpty && (regions.isPlacing || isReadingThrough || feed.isLoadingMore)
    }

    /// Whether the day's pages are still being read through by themselves,
    /// for an area held here: rows held back may never reach the foot that
    /// reads the next page. A run at a time, as a listing is read
    /// (``ListingCache/pageLimit``) — a day in one area is a few pages, the
    /// whole country's many more — then Keep Looking.
    private var isReadingThrough: Bool {
        filter.holdsArea && hasRead && feed.hasMore && feed.page < readThrough && feed.moreFailure == nil
    }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 9) {
                content
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
        }
        // So a notice stands above the tab bar — see
        // ``refreshNotices(aboveBar:showing:)``.
        .refreshNotices(aboveBar: true)
        .washBackground()
        .navigationTitle(title)
        .navigationSubtitle(subtitle)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { menu }
        .eventPane($openEvent)
        .sheet(isPresented: $isFiltering) { filterSheet.macSheetSize(.form) }
        // A row is shown only once its hall is placed, while the area is held
        // here, so the halls on the list go on being placed — and the day's
        // pages are read through (``isReadingThrough``), paced as a listing's
        // pages are.
        .placingHalls(while: filter.holdsArea) { feed.items }
        .task(id: filter.holdsArea ? [feed.page, readThrough] : []) {
            guard isReadingThrough, !feed.isLoadingMore else { return }
            try? await Task.sleep(for: ListingCache.pace)
            guard !Task.isCancelled, isReadingThrough, !feed.isLoadingMore else { return }
            await feed.loadMore()
            store.remember(feed.items)
        }
        .task(id: Shown(key: cacheKey, day: day)) { await open() }
        // A list left open while the reader was away is owed the check it
        // made as it opened — and today's is owed the day it now is.
        .onChange(of: scenePhase) { _, phase in
            guard phase == .active else { return }
            let today = Event.siteDay(of: .now)
            if listing == .today, !isPickedDay, today != day {
                day = today
            } else if let readAt, readAt.timeIntervalSinceNow < -Freshness.window {
                Task { await refresh(byHand: false) }
            }
        }
        // Pages the reader scrolls on to are kept too, so the next visit opens
        // on them rather than on the first alone.
        .onChange(of: feed.page) {
            ListingCache.shared.extend(cacheKey, as: Date.self, with: feed)
        }
        .environment(\.imagesCheckedSince, imagesCheckedSince)
    }

    /// "Today" while the list is today's, and the date the reader picked
    /// otherwise, its weekday under it — both on the site's calendar.
    private var title: Text {
        guard isPickedDay else { return Text(listing.title) }
        return Text(day.formatted(Self.onSiteClock(.dateTime.year().month(.abbreviated).day())))
    }

    private var subtitle: Text {
        guard isPickedDay else { return listing.detail(on: day) }
        return Text(day.formatted(Self.onSiteClock(.dateTime.weekday(.wide))))
    }

    private static func onSiteClock(_ style: Date.FormatStyle) -> Date.FormatStyle {
        var style = style
        style.timeZone = Event.publishedZone
        return style
    }

    // MARK: - Loading

    /// Shows what this device last read of the list, and reads it again only
    /// when that is stale, of another day, or not there at all.
    private func open() async {
        refreshFailure = nil
        // Another day or area is read through from its own first run.
        readThrough = ListingCache.pageLimit
        if let cached = ListingCache.shared.entry(for: cacheKey, as: Date.self),
           listing != .today || cached.subject == day {
            show(cached)
            guard !cached.isFresh else { return }
        } else {
            feed.clear()
            hasRead = false
            failure = nil
            readAt = nil
        }
        // A first visit or a stale copy: the app's own doing, so only a
        // failure is said.
        await refresh(byHand: false)
    }

    /// Reads the list again, whatever is held — what Refresh in the menu asks
    /// for, and what opening a stale one does by itself.
    ///
    /// A Refresh chosen while a read of the same list is already going waits
    /// for that one and ends with it, and says it as a Refresh would.
    private func refresh(byHand: Bool) async {
        let key = cacheKey
        let shown = Shown(key: key, day: day)
        let task: Task<RefreshNotice, Never>
        if let running, runningFor == shown {
            task = running
        } else {
            task = Task { await read(key) }
            running = task
            runningFor = shown
        }
        let notice = await task.value
        if running == task {
            running = nil
            runningFor = nil
        }
        notices?.report(notice, byHand: byHand)
    }

    /// Reads the first page and puts it on screen, if the list on screen is
    /// still the one it was read for. Lands in the cache either way.
    ///
    /// Run as a task of its own (see ``refresh(byHand:)``), so a filter
    /// changed or a screen left mid-read does not cancel it.
    private func read(_ key: String) async -> RefreshNotice {
        let started = Date.now
        let day = day
        let source = source
        do {
            let page = try await source(1)
            let entry = CachedListing(subject: day, items: page.items, total: page.total,
                                      pagesRead: 1, hasMore: page.hasMore, readAt: started)
            ListingCache.shared.store(entry, for: key)
            if key == cacheKey, day == self.day {
                show(entry)
                refreshFailure = nil
            }
            return .updated
        } catch {
            let reason = error.localizedDescription
            if key == cacheKey, day == self.day {
                // What was on screen stays, with the reason under it; only a
                // list with nothing to fall back on gives the whole screen to
                // the failure.
                if hasRead { refreshFailure = reason } else { failure = reason }
            }
            return .failed(reason)
        }
    }

    private func retry() async {
        failure = nil
        await refresh(byHand: true)
    }

    /// Puts a read — kept or just now — on screen, pointed at the listing it
    /// came from so scrolling pages on from where it stopped.
    ///
    /// The subject is the site's day the list was read for: a copy of
    /// today's from yesterday is not shown at all, rather than shown stale.
    private func show(_ entry: CachedListing<Date>) {
        feed.restore(entry.items, total: entry.total, pagesRead: entry.pagesRead,
                     hasMore: entry.hasMore, from: source)
        hasRead = true
        failure = nil
        readAt = entry.readAt
        store.remember(feed.items)
    }

    // MARK: - The list

    @ViewBuilder
    private var content: some View {
        if !hasRead {
            if let failure {
                SearchFailure(message: failure) { await retry() }
            } else {
                SearchProgress()
            }
        } else if isPlacingFirstHalls {
            SearchProgress()
        } else if shownEvents.isEmpty, filter.isNarrowing {
            tokenRow
            nothingMatches
            keepLooking
        } else if feed.items.isEmpty {
            ContentUnavailableView {
                Label("No Events", systemImage: listing.symbol)
            } description: {
                Text("Eventernote lists nothing here yet.")
            }
            .padding(.top, 48)
            failureNote
        } else {
            tokenRow
            SectionLabel(label: countLabel)

            ForEach(shownEvents) { event in
                SearchResultRow(event: event) { openEvent = event }
                    .task { await store.pageOn(feed, after: event) }
            }

            FeedFooter(feed: feed) { store.remember(feed.items) }
            keepLooking
            failureNote
            Footnote(listing.footnote, updated: readAt)
                .padding(.horizontal, 10)
                .padding(.top, 6)
        }
    }

    /// The site's count, or — while rows are held back here — how many of
    /// them are on screen out of it.
    private var countLabel: LocalizedStringKey {
        guard filter.holdsRows else { return "^[\(feed.total) event](inflect: true)" }
        return "\(shownEvents.count) of \(Text("^[\(feed.total) event](inflect: true)"))"
    }

    @ViewBuilder
    private var failureNote: some View {
        if let refreshFailure {
            RefreshFailureNote(message: refreshFailure)
        }
    }

    /// Where reading the day through stopped of itself short of its end, and
    /// the way on: another run of pages.
    @ViewBuilder
    private var keepLooking: some View {
        if filter.holdsArea, hasRead, feed.hasMore, feed.page >= readThrough, feed.moreFailure == nil,
           !feed.isLoadingMore {
            HStack(spacing: 10) {
                Text("^[\(feed.items.count) result](inflect: true) read so far. The rest may hold more.")
                    .scalingFont(size: 12.5, weight: .semibold)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .fixedSize(horizontal: false, vertical: true)
                Button("Keep Looking") {
                    readThrough = feed.page + ListingCache.pageLimit
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 11)
            .panel()
        }
    }

    /// What the list is held to, at its head, while it is held to anything.
    @ViewBuilder
    private var tokenRow: some View {
        if filter.isNarrowing {
            FilterTokens(tokens: filter.tokens(in: places, editing: $filter), open: { isFiltering = true }) {
                filter = SearchFilter()
            }
            .padding(.horizontal, -16)
            .padding(.bottom, 4)
        }
    }

    /// Nothing on the list falls within the filter.
    private var nothingMatches: some View {
        FilterNoMatches(active: filter.tokens(in: places, editing: $filter).count,
                        ways: filter.loosenings(in: places, editing: $filter))
    }

    // MARK: - Controls

    /// The one half of the filter this list can be narrowed by: today's the
    /// area, which the site's search answers; the newest whether a date is
    /// still ahead, held here over its hundred rows.
    private var filterSheet: some View {
        FilterSheet(scope: title, isPristine: !filter.isNarrowing,
                    reset: { filter = SearchFilter() }) {
            switch listing {
            case .today: AreaFilterSection(filter: $filter.area, events: nil, overseas: .askedOfSite)
            case .justAdded: UpcomingPastSection(when: $filter.when)
            }
        }
    }

    /// The filter, then — on the dated list — the calendar that picks its
    /// day, then the page this list was read from and reading it again, the
    /// group a performer's or a hall's ⋯ menu ends on.
    @ToolbarContentBuilder
    private var menu: some ToolbarContent {
        // No order: today's runs by the start, and the newest by when each
        // was added.
        ToolbarItem(placement: .primaryAction) {
            FilterButton(active: filter.tokens(in: places, editing: $filter).count) { isFiltering = true }
        }
        if listing == .today {
            ToolbarItem(placement: .primaryAction) {
                Button("Choose Date", systemImage: "calendar") {
                    shownInPicker = day
                    isPickingDay = true
                }
                .popover(isPresented: $isPickingDay) { dayPicker }
            }
        }
        ToolbarItem(placement: .primaryAction) {
            Menu {
                EventernotePageItems(page: pageURL, isRefreshing: running != nil) {
                    imagesCheckedSince = .now
                    Task { await refresh(byHand: true) }
                }
            } label: {
                Label("More", systemImage: "ellipsis")
            }
            .menuOrder(.fixed)
        }
    }
}

extension SiteListingView {
    /// A calendar on the site's clock — a day tapped is that day in Japan,
    /// wherever the reader is — and Today to go back. A day tapped is taken
    /// at once, as the results day's calendar takes one.
    private var dayPicker: some View {
        VStack(spacing: 0) {
            DatePicker("Date", selection: Binding(
                get: { shownInPicker },
                set: { picked in
                    shownInPicker = picked
                    choose(picked)
                }
            ), displayedComponents: .date)
            .datePickerStyle(.graphical)
            .labelsHidden()
            .tint(.brandTint)
            .environment(\.timeZone, Event.publishedZone)

            HStack {
                Button("Today") {
                    choose(.now)
                    isPickingDay = false
                }
                .disabled(!isPickedDay)
                Spacer()
                Button("Done", systemImage: "checkmark") { isPickingDay = false }
                    .labelStyle(.iconOnly)
                    .fontWeight(.semibold)
            }
            .padding(.horizontal, 8)
            .padding(.bottom, 4)
        }
        .padding(12)
        .frame(width: 340)
        .presentationCompactAdaptation(.popover)
    }

    /// The list moved to the site's day `date` falls on — today's own slot
    /// again where that is today.
    private func choose(_ date: Date) {
        let picked = Event.siteDay(of: date)
        isPickedDay = picked != Event.siteDay(of: .now)
        day = picked
    }
}

#Preview {
    @Previewable @State var filter = SearchFilter()
    NavigationStack {
        SiteListingView(listing: .today, filter: $filter)
    }
    .library(EventStore.preview)
}
