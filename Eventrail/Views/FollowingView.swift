import SwiftUI

/// Every date Eventernote has published for the performers the reader follows.
///
/// The library tab is what the reader has decided about; this is what is coming
/// that they have not decided about yet. Nothing here is in the library until
/// they put it there, which is what the control on each row is for.
///
/// It is also read the way a mailbox is: a date the reader has not looked at
/// carries a dot until they open it, swipe it, or mark it with others — and a
/// date the listing has since changed carries one again. See
/// ``FollowingRead``.
struct FollowingView: View {
    @Environment(EventStore.self) private var store
    /// Declared to be drawn again as the day turns — see ``EnvironmentValues/today``.
    @Environment(\.today) private var today
    @Environment(FollowedDates.self) private var followed
    @Environment(VenueRegions.self) private var venues
    @PlaceNaming private var places
    @Environment(RefreshNotices.self) private var notices: RefreshNotices?
    @Environment(\.scenePhase) private var scenePhase

    /// How far ahead, which areas and whose dates the list is held to.
    @State private var filter = FollowingFilter()
    /// Whether the filter sheet is open — see ``FilterSheet``.
    @State private var isFiltering = false
    /// By month, or by performer — see ``FollowingOrder``.
    @State private var order = FollowingOrder.date
    /// What the search field holds — see ``LibrarySearch``. Not remembered,
    /// as My Events' is not.
    @State private var query = ""
    /// Whether the search field is up — by the magnifying glass in the bar,
    /// or by pulling the list down to it.
    @State private var isSearching = false
    @State private var openEvent: Event?
    /// When the list was last pulled down, so the flyers on it are asked about
    /// again with the rows — see ``EnvironmentValues/imagesCheckedSince``.
    @State private var imagesCheckedSince: Date?
    /// Held here rather than left to `NavigationLink`: a link inside a `List`
    /// row takes the whole row over, and the row's own tap opens the event.
    @State private var path = NavigationPath()

    /// Whether only the dates the reader has not looked at are shown.
    @State private var unreadOnly = false
    /// Dates marked read while ``unreadOnly`` is on. They stay on screen until
    /// the filter is turned off, the way Mail keeps a message it has just
    /// opened: a row vanishing under the thumb that swiped it reads as lost.
    @State private var readWhileFiltering: Set<Event.ID> = []

    /// Picking dates to mark. While this is on, a tap chooses a row rather
    /// than opening it.
    @State private var isSelecting = false
    @State private var selection: Set<Event.ID> = []

    /// Where the title's menu stands on screen, read off UIKit, for the menu
    /// laid over it — see ``titleCover(_:)``.
    @State private var titleSpot = TitleSpot()

    /// Everyone followed, by name.
    private var performers: [PerformerProfile] { store.followedProfiles }

    /// The performers `people` picks out of `performers`, or all of them
    /// where it picks nobody still followed — so unfollowing the one person
    /// picked falls back to everyone rather than to an empty list of someone
    /// no longer there.
    private func shown(picking people: Set<PerformerProfile.ID>,
                       among performers: [PerformerProfile]) -> [PerformerProfile] {
        let picked = performers.filter { people.contains($0.id) }
        return picked.isEmpty ? performers : picked
    }

    /// Everything published for whoever is on screen, before the search and
    /// the filter have their say — what the halls are placed over while the
    /// list is held to an area. A drawing reads it through its ``Listing``
    /// instead.
    private var published: [Event] { followed.events(for: shown(picking: filter.people, among: performers)) }

    private var search: LibrarySearch { LibrarySearch(query) }

    /// `events` as the search field leaves them: every word somewhere in the
    /// title, the bill, the hall or — for a date kept — the reader's note, as
    /// My Events searches. Only the dates already read; nothing is asked of
    /// Eventernote.
    private func searched(_ events: [Event]) -> [Event] {
        let search = self.search
        guard !search.isEmpty else { return events }
        return events.filter { search.matches($0, note: store.tracking(for: $0).note) }
    }

    /// Holds a list to the chosen window and areas, then to the unread ones if
    /// that is asked for. An untouched filter narrows nothing, so this is the
    /// identity until the reader asks for something.
    private func narrowed(_ events: [Event]) -> [Event] {
        let placed = filtered(events)
        guard unreadOnly else { return placed }
        return placed.filter { store.isUnread($0) || readWhileFiltering.contains($0.id) }
    }

    /// The filter alone — what tells "nothing matches" from "nothing unread"
    /// when the list comes up empty.
    private func filtered(_ events: [Event]) -> [Event] {
        filtered(events, by: filter)
    }

    private func filtered(_ events: [Event], by filter: FollowingFilter) -> [Event] {
        guard filter.date.isNarrowing || filter.area.isNarrowing else { return events }
        return events.filter { filter.matches($0, in: venues.prefecture(of: $0)) }
    }

    /// How many dates `filter` would leave on the list as the search stands,
    /// unread or not — what a way out of a filter that leaves nothing would
    /// bring back.
    private func count(with filter: FollowingFilter, among performers: [PerformerProfile]) -> Int {
        filtered(searched(followed.events(for: shown(picking: filter.people, among: performers))), by: filter).count
    }

    /// What the tab shows, worked out once a drawing and handed down: each of
    /// these was a property of its own, read ten times a redraw, and every
    /// read went over every followed date again.
    private struct Listing {
        /// Everyone followed, as the query has them.
        let performers: [PerformerProfile]
        /// Whoever's dates are on screen — everyone, or those picked.
        let shown: [PerformerProfile]
        /// Every date of everyone followed — what the subtitle counts.
        let everyone: [Event]
        /// Everything published for whoever is on screen that the search
        /// finds, before the filter — what the filter sheet counts over.
        let published: [Event]
        /// What the list shows: `published` held to the filter.
        let events: [Event]
        /// Broken into months the same way the library's own list is —
        /// `events` is already date-ordered, which is all
        /// ``EventGroup/byMonth(_:)`` asks of its caller — or under each
        /// performer, as ``order`` says.
        let groups: [EventGroup]
        /// Selecting reaches what is on screen and no further, as it does in
        /// My Events.
        let ids: Set<Event.ID>
    }

    private func listing(of performers: [PerformerProfile]) -> Listing {
        let shown = shown(picking: filter.people, among: performers)
        let everyone = followed.events(for: performers)
        let published = searched(shown == performers ? everyone : followed.events(for: shown))
        let events = narrowed(published)
        let groups = switch order {
        case .date: EventGroup.byMonth(events)
        // Among those on screen: a date shared with someone the filter leaves
        // out goes under the one picked.
        case .performer: EventGroup.byPerformer(events) { followed.billed(on: $0, among: shown).first }
        }
        return Listing(performers: performers, shown: shown, everyone: everyone, published: published,
                       events: events, groups: groups, ids: Set(events.map(\.id)))
    }

    var body: some View {
        let performers = self.performers
        let listing = listing(of: performers)
        let subtitle = subtitle(listing)
        NavigationStack(path: $path) {
            List(selection: $selection.listSelection()) {
                if performers.isEmpty {
                    nobodyFollowed.bareRow()
                } else {
                    // A section of its own with no gap after it: the gap a
                    // month opens with is for the month before it, not for
                    // the tokens.
                    if filter.isNarrowing {
                        Section {
                            // How the list is broken up after what holds it
                            // back, where that is not by month, as My Events
                            // says it.
                            FilterTokens(tokens: tokens,
                                         note: order == .date ? nil : Text("Sorted by \(Text(order.label))"),
                                         open: { isFiltering = true }) {
                                filter = FollowingFilter()
                            }
                            .disabled(isSelecting)
                            .bareRow(EdgeInsets(top: 8, leading: 0, bottom: 14, trailing: 0))
                        }
                        .listSectionSpacing(0)
                    }
                    // The whole screen goes to the failure only when there is
                    // nothing cached to fall back on. Otherwise the last copy
                    // stays up and the failure goes under it.
                    if let failure = followed.failure, !holdsAnything {
                        SearchFailure(message: failure) { await reload() }.bareRow()
                    } else if listing.groups.isEmpty {
                        Group {
                            if followed.isLoading {
                                SearchProgress()
                            } else if !search.isEmpty, listing.published.isEmpty {
                                // The search found nothing at all; where it
                                // found dates the filter then held back, the
                                // filter's card says so and offers its ways back.
                                ContentUnavailableView.search(text: query.trimmingCharacters(in: .whitespacesAndNewlines))
                                    .padding(.top, 40)
                            } else if filter.isNarrowing, filtered(listing.published).isEmpty {
                                nothingMatches
                            } else if unreadOnly, !listing.published.isEmpty {
                                allRead
                            } else {
                                noDatesPublished
                            }
                        }
                        .bareRow()
                        failureNote
                    } else {
                        sections(listing.groups, performers: performers)
                        if followed.isLoading { SearchProgress(compact: true).bareRow() }
                        failureNote
                        footnote
                    }
                }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            // Down the trailing edge while the dates stand under their
            // performers.
            .listSectionIndexVisibility(order == .performer ? .visible : .hidden)
            // Whether the title stands where it rests — see ``titleCover(_:)``.
            .onScrollGeometryChange(for: Bool.self) { geometry in
                abs(geometry.contentOffset.y + geometry.contentInsets.top) < 1
            } action: { _, atHead in
                titleSpot.listAtHead = atHead
                titleSpot.settle()
            }
            // On the list itself, inside the destinations and the sheet below.
            // A `.refreshable` is carried down the environment into whatever is
            // pushed or presented from beneath it, and a performer's page or an
            // event's sheet opened from here answered a pull by re-reading
            // every followed listing; those read themselves again from Refresh
            // in their own menus — see ``RefreshMenuItem``.
            .refreshable { await reload() }
            // Drawn here rather than by the tab, so a notice stands above
            // the tab bar — see ``refreshNotices(aboveBar:showing:)``.
            .refreshNotices(aboveBar: true)
            .monthSections()
            .pickingEditMode(isSelecting)
            .washBackground()
            .navigationTitle("Following")
            .navigationSubtitle(subtitle)
            // The title is the performer menu there too, drawn by the app
            // where a Mac draws no title of its own.
            .largeTitleMenuOnMac(Text("Following"), subtitle: subtitle, offered: offersTitleMenu(listing)) {
                titleMenu(listing)
            }
            // As on My Events: the dates already read, searched here alone,
            // under the title and tucked away until asked for.
            .searchable(text: $query, isPresented: $isSearching,
                        placement: .navigationBarDrawer(displayMode: .automatic),
                        prompt: Text("Title, performer, venue or note"))
            .pickingRows(isSelecting, selection: $selection, closing: $openEvent)
            .toolbar { toolbar(listing) }
            .venueDestination()
            .navigationDestination(for: FollowingPage.self) { _ in FollowedPerformersView() }
            .eventPane($openEvent)
            .sheet(isPresented: $isFiltering) { filterSheet(listing).macSheetSize(.form) }
            .placingHalls(while: filter.area.isNarrowing || isFiltering) { published }
            // Nobody picked who is no longer followed.
            .onChange(of: performers.map(\.id)) { _, ids in
                filter.people.formIntersection(ids)
            }
            // Following someone on their page should show their dates here on
            // the way back, so this follows the list rather than only the first
            // appearance of the screen — and the cache's generation with it,
            // so clearing it from Settings reads the dates again rather than
            // leaving this tab looking as though nobody has any.
            .task(id: followed.loadKey(for: performers)) { await load() }
            // Coming back to the app is the other moment a listing may have
            // gone stale under a screen already open; only those are read.
            .onChange(of: scenePhase) { _, phase in
                if phase == .active { Task { await load() } }
            }
            // Turning the filter off lets go of what it was keeping, and
            // turning it back on starts from what is unread now.
            .onChange(of: unreadOnly) { readWhileFiltering.removeAll() }
            // Nothing stays picked behind a filter that no longer shows it.
            .onChange(of: listing.ids) { _, shown in selection.formIntersection(shown) }
            .environment(\.imagesCheckedSince, imagesCheckedSince)
        }
        .overlay(alignment: .topLeading) { titleCover(listing) }
    }

    /// What the tab adds up to: how many people, and how much they have coming.
    /// While the filter or the search is narrowing, how much of it is on
    /// screen — a count that dropped without saying what it dropped out of
    /// would read as dates having gone missing.
    private func subtitle(_ listing: Listing) -> Text {
        let performers = listing.performers
        guard !performers.isEmpty else { return Text("Nobody followed yet") }
        if isSelecting {
            return selection.isEmpty
                ? Text("Select events to mark")
                : Text("^[\(selection.count) event](inflect: true) selected")
        }
        let people = Text("^[\(performers.count) performer](inflect: true)")
        guard filter.isNarrowing || unreadOnly || !search.isEmpty else {
            let dates = Text("^[\(listing.everyone.count) event](inflect: true)")
            let unread = listing.everyone.count(where: store.isUnread)
            guard unread > 0 else { return Text("\(people) · \(dates)") }
            return Text("\(people) · \(dates) · \(unread) unread")
        }
        // Out of everyone's: whose dates they are is part of the filter now.
        let shown = Text("\(listing.events.count) of \(Text("^[\(listing.everyone.count) event](inflect: true)"))")
        let unread = listing.events.count(where: store.isUnread)
        guard unread > 0 else { return shown }
        return Text("\(shown) · \(unread) unread")
    }

    // MARK: - The bar

    @ToolbarContentBuilder
    private func toolbar(_ listing: Listing) -> some ToolbarContent {
        if !listing.performers.isEmpty {
            // The title is the performer menu, drawn where the system draws
            // its large title. Not `ToolbarTitleMenu`: beside a large title
            // it drew no chevron and folded the bar's buttons into a ⋯
            // (iOS 27). Collapsed, the bar's own inline title stands.
            if !isMac {
                ToolbarItem(placement: .largeTitle) { titleMenuButton(listing) }
            }
            if isSelecting {
                ToolbarItem(placement: .primaryAction) {
                    Button("Done", systemImage: "checkmark") { isSelecting = false }
                }
                // Where Mail keeps it: the pick-everything control opposite
                // the way out.
                ToolbarItem(placement: .topBarLeading) {
                    Button(selection == listing.ids ? "Deselect All" : "Select All") {
                        selection = selection == listing.ids ? [] : listing.ids
                    }
                }
                ToolbarItemGroup(placement: .bottomBar) {
                    markButton(picked: listing.events.filter { selection.contains($0.id) })
                    Spacer()
                }
            } else {
                // Picking rows is a different act from finding or narrowing
                // them, and stands apart: the search, the filter and the
                // envelope together, then the pencil.
                ToolbarItem(placement: .primaryAction) {
                    // Plain, as the filter and the envelope are while off: in
                    // this group the tint says something is on.
                    Button("Search", systemImage: "magnifyingglass") { isSearching = true }
                        .tint(nil)
                }
                ToolbarItem(placement: .primaryAction) {
                    FilterButton(title: "Filter & Sort", active: tokens.count) { isFiltering = true }
                }
                ToolbarItem(placement: .primaryAction) { unreadButton }
                ToolbarSpacer(.fixed, placement: .primaryAction)
                ToolbarItem(placement: .primaryAction) {
                    Button("Select Events", systemImage: "pencil") { isSelecting = true }
                        .disabled(listing.events.isEmpty)
                }
            }
        }
    }

    private func markButton(picked: [Event]) -> MarkReadButton {
        let marksRead = picked.isEmpty || picked.contains(where: store.isUnread)
        return MarkReadButton(marksRead: marksRead, isEnabled: !picked.isEmpty) {
            mark(picked, read: marksRead)
        }
    }

    /// Only the dates not looked at yet. Filled in and tinted while it is on,
    /// so a short list is never a mystery.
    private var unreadButton: some View {
        Button {
            withAnimation(.snappy) { unreadOnly.toggle() }
        } label: {
            Label(unreadOnly ? "Show All Events" : "Show Unread Only",
                  systemImage: unreadOnly ? "envelope.badge.fill" : "envelope.badge")
        }
        .tint(unreadOnly ? Color.brandTint : nil)
    }

    // MARK: - The filter

    /// How much lower than the placement's own place the system draws a
    /// large title, and how much nearer its subtitle — see
    /// ``titleMenuButton(_:)``. Scaled with the title's type.
    @ScaledMetric(relativeTo: .largeTitle) private var titleDrop: CGFloat = 25
    @ScaledMetric(relativeTo: .largeTitle) private var titleTuck: CGFloat = 8

    /// Whether the title opens the performer menu: not before anybody is
    /// followed, nor while dates are being picked, when the tokens stand
    /// down too.
    private func offersTitleMenu(_ listing: Listing) -> Bool { !listing.performers.isEmpty && !isSelecting }

    /// The large title, opening the performer menu — still the title while
    /// dates are picked, its menu standing down with the tokens.
    private func titleMenuButton(_ listing: Listing) -> some View {
        Menu {
            titleMenu(listing)
        } label: {
            TitleMenuLabel(title: Text("Following"))
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .disabled(!offersTitleMenu(listing))
        // Where it stands, for the menu laid over it — see ``titleCover(_:)``.
        .background(TitleSpotReader(spot: titleSpot))
        // At the leading edge, where the system's own title stands: the
        // placement centres what it is handed.
        .frame(maxWidth: .infinity, alignment: .leading)
        // And at its height. The placement stands what it is handed right
        // under the bar's buttons, its subtitle a line's leading below it;
        // the system's own title stands lower and nearer its subtitle, and
        // switching tabs moved the title (iOS 27).
        .padding(.top, titleDrop)
        .padding(.bottom, -titleTuck)
    }

    /// The title's menu again, clear, laid over the title in front of the
    /// whole stack — what a tap on the title opens.
    ///
    /// **On iOS 27.2 nothing in the large title's place takes a tap.** The
    /// large title moved into the list's scroll view, and two things now
    /// stand in front of it: the screen's hosting view claims the item's
    /// whole row for itself and opens nothing, and the bar's stand-in for the
    /// list's `.refreshable` covers it, where a tap revealed the search field
    /// as the magnifying glass does. So the title is still drawn there, and
    /// still read by VoiceOver, but tapped here.
    ///
    /// Only while the title rests where it stands: the list at its head (the
    /// search field tucked or not), nothing pushed over it, nothing being
    /// searched or picked. Scrolled, pulled or collapsed, there is no title
    /// under it to tap, and a clear menu left in front of the bar would take
    /// whatever was tapped there. Placed by the title's own frame in its
    /// window as UIKit has it (``TitleSpot``): SwiftUI's own frame for it is
    /// not moved with the scroll view it now stands in.
    @ViewBuilder
    private func titleCover(_ listing: Listing) -> some View {
        if !isMac, path.isEmpty, !isSearching, offersTitleMenu(listing) {
            TitleCover(spot: titleSpot) { titleMenu(listing) }
        }
    }

    /// Whose dates the list is held to, from the title — see
    /// ``PerformerTitleMenu``. Everyone's dates are held to the search and
    /// the rest of the filter once, and each name counted over its own
    /// listing against them: as many full narrowings as there are people
    /// followed, at every redraw, would be the filter sheet's way of counting
    /// paid while the menu is shut.
    private func titleMenu(_ listing: Listing) -> PerformerTitleMenu {
        let left = filtered(searched(listing.everyone))
        let ids = Set(left.map(\.id))
        return PerformerTitleMenu(people: $filter.people, performers: listing.performers, everyone: left.count,
                                  count: { followed.count(for: $0, among: ids) }) {
            path.append(FollowingPage.performers)
        }
    }

    /// The days, the location and the performers, each counted over what
    /// the other two leave — and the subtitle over what all three leave,
    /// read or not, as every count in the sheet is: Show Unread Only is the
    /// bar's, not the filter's, and counted in, the subtitle said 3 of 37
    /// over chips that added up to 18.
    private func filterSheet(_ listing: Listing) -> some View {
        let published = listing.published
        let performers = listing.performers
        // What the days and the location leave of everyone's dates, once:
        // each performer's chip counts their own among them, as the title's
        // menu does, rather than merging their listing again for each chip.
        let left = filtered(searched(listing.everyone))
        let leftIDs = Set(left.map(\.id))
        return FilterSheet(scope: Text("Following"), counts: (filtered(published).count, listing.everyone.count),
                           isPristine: !filter.isNarrowing, reset: { filter = FollowingFilter() }) {
            // Every date here is ahead, so a range starts no earlier than
            // today.
            DateFilterSection(filter: $filter.date,
                              events: published.filter { filter.area.matches(prefecture: venues.prefecture(of: $0)) },
                              earliest: CalendarDay(today, in: .gregorian()))
            AreaFilterSection(filter: $filter.area, events: published.filter { filter.date.holds(stillOn: $0) })
            PeopleFilterSection(people: $filter.people, performers: performers, summary: peopleSummary) { followee in
                // Still nil while a listing has not been read: "none of them
                // match" and "not asked yet" are different things to say.
                guard let followee else { return left.count }
                return followed.count(for: followee, among: leftIDs)
            }
            SortSection(selection: $order, options: FollowingOrder.allCases, label: \.label)
        }
    }

    /// Whose dates the list is held to, in as few words as will say it.
    private var peopleSummary: Text {
        let picked = performers.filter { filter.people.contains($0.id) }
        guard let first = picked.first else { return Text("Everyone") }
        let name = Text(verbatim: first.name)
        return picked.count == 1 ? name : Text("\(name) +\(picked.count - 1)")
    }

    /// Each part of the filter holding anything back, as a token under the
    /// title.
    private var tokens: [FilterToken] {
        var tokens: [FilterToken] = []
        if filter.date.isNarrowing {
            tokens.append(FilterToken(id: "date", symbol: "calendar", label: filter.date.summary) {
                filter.date = .any
            })
        }
        if filter.area.isNarrowing {
            tokens.append(FilterToken(id: "area", symbol: "map", label: filter.area.summary(in: places)) {
                filter.area = AreaFilter()
            })
        }
        if !filter.people.isEmpty {
            tokens.append(FilterToken(id: "people", symbol: "person", label: peopleSummary) {
                filter.people = []
            })
        }
        return tokens
    }

    /// The ways back from a filter that leaves nothing: a span widened to the
    /// first that holds anything, each other part let go, then all of it.
    private var loosenings: [FilterLoosening] {
        let performers = self.performers
        var ways: [FilterLoosening] = []
        var widens = false
        if filter.date.isNarrowing {
            var wider: (DateFilter.Window, Int)?
            if case .next(let window) = filter.date {
                let windows = DateFilter.Window.allCases
                for candidate in windows.drop(while: { $0 != window }).dropFirst() {
                    var widened = filter
                    widened.date = .next(candidate)
                    let found = count(with: widened, among: performers)
                    if found > 0 { wider = (candidate, found); break }
                }
            }
            if let wider {
                let (window, found) = wider
                widens = true
                ways.append(FilterLoosening(id: "date", symbol: "calendar",
                                            title: Text("Widen to \(Text(window.label))"), count: found) {
                    filter.date = .next(window)
                })
            } else {
                var loosened = filter
                loosened.date = .any
                ways.append(FilterLoosening(id: "date", symbol: "calendar", title: Text("Remove \(filter.date.summary)"),
                                            count: count(with: loosened, among: performers)) { filter.date = .any })
            }
        }
        if filter.area.isNarrowing {
            var loosened = filter
            loosened.area = AreaFilter()
            ways.append(FilterLoosening(id: "area", symbol: "map",
                                        title: Text("Remove \(filter.area.summary(in: places))"),
                                        count: count(with: loosened, among: performers)) { filter.area = AreaFilter() })
        }
        if !filter.people.isEmpty {
            var loosened = filter
            loosened.people = []
            ways.append(FilterLoosening(id: "people", symbol: "person", title: Text("Remove \(peopleSummary)"),
                                        count: count(with: loosened, among: performers)) { filter.people = [] })
        }
        if tokens.count > 1 || widens {
            ways.append(FilterLoosening(id: "all", symbol: "xmark",
                                        title: tokens.count > 1 ? Text("Clear All Filters") : Text("Clear Filter"),
                                        count: count(with: FollowingFilter(), among: performers)) { filter = FollowingFilter() })
        }
        return ways
    }

    // MARK: - Read and unread

    private func open(_ event: Event) {
        mark([event], read: true)
        openEvent = event
    }

    private func mark(_ events: [Event], read: Bool) {
        withAnimation(.snappy) {
            if read, unreadOnly { readWhileFiltering.formUnion(events.map(\.id)) }
            store.markRead(events, read: read)
        }
        if isSelecting { isSelecting = false }
    }

    /// Whether anything at all is cached for the people followed — the line
    /// between a refresh that failed over a list the reader can still read and
    /// one that left them with nothing.
    private var holdsAnything: Bool {
        performers.contains { followed.count(for: $0) != nil }
    }

    @ViewBuilder private var failureNote: some View {
        if let failure = followed.failure, !followed.isLoading {
            RefreshFailureNote(message: failure)
                .bareRow(EdgeInsets(top: 4, leading: 16, bottom: 0, trailing: 16))
        }
    }

    // MARK: - Loading

    private func load() async {
        // Only when something was stale enough to read: opening the tab on a
        // fresh copy reads nothing, and says nothing. The app started this
        // one, so only a failure is worth a notice.
        if let outcome = await followed.load(for: performers) {
            notices?.report(.following(outcome), byHand: false)
        }
        await venues.settle(arrivedDates())
    }

    private func reload() async {
        imagesCheckedSince = .now
        if let outcome = await followed.reload(for: performers) {
            notices?.report(.following(outcome), byHand: true)
        }
        // A pull can bring a hall abroad nothing has dated yet, and until its
        // clock is settled the row reads on Tokyo time. Settled as a load
        // settles them, but not inside the pull: looking halls up is paced, and
        // the spinner is for the listings the reader asked for.
        let dates = arrivedDates()
        Task { await venues.settle(dates) }
    }

    /// What the listings now hold, handed to the store and with every hall
    /// the library already knows learnt — what a load and a pull both do with
    /// what arrived before their halls are settled.
    private func arrivedDates() -> [Event] {
        let dates = followed.events(for: performers)
        store.remember(dates)
        // The library is full of halls whose pages have already been read, and
        // a hall is the same hall whichever list it turned up in.
        venues.learn(from: store.library)
        return dates
    }

    // MARK: - The dates themselves

    /// Sectioned, and so pinned the way the library tab's own months are: a
    /// long list of published dates is read by month, or by performer, so the
    /// month or the name being read stays on screen while it is being read.
    @ViewBuilder private func sections(_ groups: [EventGroup], performers: [PerformerProfile]) -> some View {
        ForEach(groups) { group in
            Section {
                ForEach(group.events) { event in
                    let unread = store.unread(event)
                    let isUnread = unread != nil
                    FollowedDateRow(event: event,
                                    billing: followed.billed(on: event, among: performers),
                                    unread: unread,
                                    showPerformer: { path.append(PerformerLink.profile($0)) },
                                    open: { open(event) })
                        // In edit mode the row belongs to the selection, not to
                        // the sheet or to the controls drawn on it.
                        .allowsHitTesting(!isSelecting)
                        .pickedByClickOnMac(isSelecting, isPicked: selection.contains(event.id)) {
                            selection.toggle(event.id)
                        }
                        .groupedEventRow()
                        // Toward the dot, as in Mail: a swipe from the leading
                        // edge reads the row, or unreads it.
                        // Not while picking, which a Mac does out of edit mode.
                        .swipeActions(edge: .leading, allowsFullSwipe: true) {
                            if !isSelecting {
                                RowReadButton(isUnread: isUnread) { mark([event], read: isUnread) }
                            }
                        }
                        // The swipe again, from a right-click on a Mac.
                        .contextMenuOnMac {
                            if !isSelecting {
                                RowReadButton(isUnread: isUnread, inMenu: true) { mark([event], read: isUnread) }
                            }
                        }
                }
            } header: {
                GroupHeader(label: Text(group.label), count: group.events.count)
                    .listRowInsets(GroupHeader.insets)
            }
            // By performer, the kana row or letter on the first performer
            // filed under it, as a prefecture's venues are indexed.
            .sectionIndexLabel(group.indexLabel)
        }
    }

    // MARK: - When there is nothing to show

    /// Five different silences, told apart: nobody to follow dates for, nobody
    /// who has any, a search that finds none of them (the system's own view),
    /// a filter that has left none of them on screen, and nothing left unread.
    private var nobodyFollowed: some View {
        ContentUnavailableView {
            Label("Nobody Followed", systemImage: "person.2")
        } description: {
            Text("Follow a performer from their page and every date Eventernote publishes for them shows up here.")
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 60)
    }

    private var noDatesPublished: some View {
        ContentUnavailableView {
            Label("No Dates Published", systemImage: "calendar")
        } description: {
            Text("Eventernote has published nothing upcoming for the performers you follow. New dates appear here as they are listed.")
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 40)
    }

    private var nothingMatches: some View {
        FilterNoMatches(active: tokens.count, ways: loosenings)
            .padding(.horizontal, 16)
            .padding(.top, 4)
    }

    private var allRead: some View {
        ContentUnavailableView {
            Label("No Unread Events", systemImage: "envelope.open")
        } description: {
            Text("You have looked at every date here. New dates, and dates Eventernote changes, show up as unread.")
        } actions: {
            Button("Show All Events") {
                withAnimation(.snappy) { unreadOnly = false }
            }
            .buttonStyle(.bordered)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 40)
    }

    private var footnote: some View {
        Footnote(Text("Dates come from publicly accessible Eventernote pages. Following is kept in your own library — nothing is written back."))
            .bareRow(EdgeInsets(top: 6, leading: 26, bottom: 8, trailing: 26))
    }
}

private extension View {
    /// A row of the Following list that is not a date: no background, no
    /// separator, and nothing to pick while dates are being picked.
    func bareRow(_ insets: EdgeInsets = EdgeInsets()) -> some View {
        listRowInsets(insets)
            .listRowBackground(Color.clear)
            .listRowSeparator(.hidden)
            .selectionDisabled()
    }
}

// MARK: - What the list is held to

/// What the Following tab is narrowed to: how far ahead, whichever parts of
/// the country the reader picked (``AreaFilter``), and whose dates.
///
/// It starts empty, and empty narrows nothing: the tab opens on everything
/// that is coming, which is what it is for.
struct FollowingFilter: Equatable {
    /// How far ahead the list reaches — a span from today, or days picked.
    var date = DateFilter.any
    /// The prefectures the list is held to, and whether the halls nothing has
    /// placed are kept too. Empty means anywhere.
    var area = AreaFilter()
    /// The followed performers whose dates are shown — ids rather than
    /// profiles, so someone unfollowed meanwhile drops out. Empty is everyone.
    /// Held by the screen, which reads their listings (``FollowedDates``),
    /// not by ``matches(_:in:)``.
    var people: Set<PerformerProfile.ID> = []

    var isNarrowing: Bool { date.isNarrowing || area.isNarrowing || !people.isEmpty }

    /// Whether an event survives the filter, given the prefecture its hall is
    /// known to stand in — nil where nothing has placed it.
    func matches(_ event: Event, in prefecture: String?) -> Bool {
        date.holds(stillOn: event) && area.matches(prefecture: prefecture)
    }
}

/// Whose dates Following is held to, under Performers in its ``FilterSheet``: Everyone,
/// then each followed performer as a chip with how many dates they would
/// leave. Several at once; Everyone lets them all go.
private struct PeopleFilterSection: View {
    @Binding var people: Set<PerformerProfile.ID>
    let performers: [PerformerProfile]
    let summary: Text
    /// How many dates a performer — or everyone, for nil — would leave as the
    /// rest of the filter stands; nil while their listing is still to read.
    let count: (PerformerProfile?) -> Int?

    var body: some View {
        FilterSection(title: "Performers", summary: summary) {
            FlowLayout(spacing: 7) {
                FilterChip(label: Text("Everyone"), count: count(nil), isOn: people.isEmpty) {
                    people = []
                }
                ForEach(performers) { followee in
                    FilterChip(label: Text(verbatim: followee.name), count: count(followee),
                               isOn: people.contains(followee.id)) {
                        people.toggle(followee.id)
                    }
                }
            }
        }
    }
}

/// Whose dates Following is held to, from its title (the design's Following ·
/// Performers Menu): Everyone, then each followed performer, ticked while
/// picked and counted as the rest of the filter leaves them — the people of
/// the filter sheet's Performers, counted the same way, a tap away rather
/// than a sheet away. It stays open while names are ticked, so several are
/// picked in one go. Then everyone followed, in full
/// (``FollowedPerformersView``).
///
/// Picks here are the filter's (``FollowingFilter/people``): the token under
/// the title says them, the filter fills in the tint, and the sheet shows the
/// same chips on.
private struct PerformerTitleMenu: View {
    @Binding var people: Set<PerformerProfile.ID>
    let performers: [PerformerProfile]
    /// How many dates everyone's leave as the rest of the filter stands.
    let everyone: Int
    /// How many dates a performer's leave as the rest of the filter stands;
    /// nil while their listing is still to read.
    let count: (PerformerProfile) -> Int?
    let showPerformers: () -> Void

    var body: some View {
        Group {
            Section {
                Toggle(isOn: Binding(get: { people.isEmpty }, set: { _ in people = [] })) {
                    Text("Everyone")
                    dates(everyone)
                }
            }
            Section {
                ForEach(performers) { followee in
                    Toggle(isOn: Binding(get: { people.contains(followee.id) },
                                         set: { _ in people.toggle(followee.id) })) {
                        Text(verbatim: followee.name)
                        if let count = count(followee) { dates(count) }
                    }
                }
            }
        }
        .menuActionDismissBehavior(.disabled)
        Section {
            Button("Following Performers", systemImage: "person.2", action: showPerformers)
        }
    }

    /// How many dates a name leaves, as the item's subtitle: the second text
    /// of a menu item's label. A menu item has no trailing value of its own
    /// for the design's count to stand in, and takes no badge.
    private func dates(_ count: Int) -> Text {
        Text("^[\(count) event](inflect: true)")
    }
}

/// Where Following's title stands on screen — the frame UIKit has for it in its
/// window, read at the moment it is asked, through a view laid under it
/// (``TitleSpotReader``). Since iOS 27.2 the large title stands in the list's
/// scroll view, which moves it without telling SwiftUI, so SwiftUI's own frame
/// for it went stale; UIKit's is always where it is drawn.
///
/// Only ``resting`` draws anything again, and only ``TitleCover`` reads it:
/// kept in the screen's own state, it drew the whole tab again, and went
/// through every date on the list, in the frame each scroll began in.
@MainActor @Observable
private final class TitleSpot {
    @ObservationIgnored weak var view: UIView?
    /// Whether the list rests at its head, the title where it stands.
    @ObservationIgnored var listAtHead = true
    /// The title's frame in its window while the list rests at its head; nil
    /// while the list is scrolled or pulled.
    private(set) var resting: CGRect?

    private var frame: CGRect? {
        guard let view, view.window != nil else { return nil }
        return view.convert(view.bounds, to: nil)
    }

    /// Says where the title rests, as the list or the title moves.
    func settle() {
        let title = listAtHead ? frame : nil
        if title != resting { resting = title }
    }
}

/// The title's menu again, clear, standing where the title rests — see
/// ``FollowingView/titleCover(_:)``.
private struct TitleCover<Items: View>: View {
    let spot: TitleSpot
    @ViewBuilder let menu: () -> Items

    var body: some View {
        if let title = spot.resting {
            GeometryReader { proxy in
                let origin = proxy.frame(in: .global).origin
                Menu {
                    menu()
                } label: {
                    Color.clear.contentShape(.rect)
                }
                .menuStyle(.button)
                .buttonStyle(.plain)
                .frame(width: title.width, height: title.height)
                .offset(x: title.minX - origin.x, y: title.minY - origin.y)
            }
            // The title under it is the one VoiceOver reads and opens.
            .accessibilityHidden(true)
        }
    }
}

/// A UIKit view under the title, to read ``TitleSpot`` off, settled whenever
/// it is laid out or put in a window. It takes no touches.
private struct TitleSpotReader: UIViewRepresentable {
    let spot: TitleSpot

    func makeUIView(context: Context) -> SpotView {
        let view = SpotView()
        view.isUserInteractionEnabled = false
        return view
    }

    func updateUIView(_ view: SpotView, context: Context) {
        spot.view = view
        view.moved = { [weak spot] in spot?.settle() }
    }

    final class SpotView: UIView {
        var moved: () -> Void = {}

        override func didMoveToWindow() {
            super.didMoveToWindow()
            report()
        }

        override func layoutSubviews() {
            super.layoutSubviews()
            report()
        }

        /// After the pass that moved it, so nothing is written mid-update.
        private func report() {
            Task { @MainActor [weak self] in self?.moved() }
        }
    }
}

/// What Following pushes besides a performer or a hall.
private enum FollowingPage: Hashable {
    /// Everyone followed, in full, from the title menu's foot.
    case performers
}

/// One published date, captioned with whichever followed performers are billed
/// on it. Tapping the caption opens that performer; the circular control adds
/// the event to the library, or takes it out again. The tag after the names says
/// the reader has not looked at this copy of it yet — New, or Updated where the
/// listing changed after they did, with what changed under the date. A tag
/// rather than a dot, because the caption above already leads with one.
private struct FollowedDateRow: View {
    /// Which clock the day and times are printed on — see ``TimeDisplay``.
    @AppStorage(TimeDisplay.storageKey) private var timeDisplay = TimeDisplay.venue
    let event: Event
    let billing: [PerformerProfile]
    let unread: FollowingUnread?
    let showPerformer: (PerformerProfile) -> Void
    let open: () -> Void

    var body: some View {
        EventRowContent(event: event, detail: event.shown(on: timeDisplay).timeDetail,
                        changes: unread?.changes, opens: open) {
            HStack(spacing: 6) {
                if let first = billing.first {
                    // The whole caption leads to the first name on it. Two
                    // followed performers sharing a bill is the uncommon case,
                    // and a row is not the place to make the reader choose
                    // between them — their own page is one tap further on
                    // either way.
                    Button {
                        showPerformer(first)
                    } label: {
                        HStack(spacing: 6) {
                            Circle()
                                .fill(Color.brandTint)
                                .frame(width: 6, height: 6)
                            Text(verbatim: billing.map(\.name).joined(separator: " · "))
                                .scalingFont(size: 11.5, weight: .semibold)
                                .foregroundStyle(Color.brandTint)
                                .lineLimit(1)
                        }
                        .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                }
                // After the names, as the design has it, and held at its own
                // size: a long bill is what gives way. Outside the button, so
                // a tap on the tag opens the event rather than the performer.
                if let unread { UnreadTag(unread: unread) }
            }
        } trailing: {
            LibraryToggle(event: event)
        }
        .contentShape(.rect)
        .onTapGesture(perform: open)
        .marksEventBeside(event.id)
        .panel()
        .accessibilityElement(children: .contain)
    }
}

#Preview {
    FollowingView()
        .library(EventStore.preview)
        .environment(FollowedDates.preview)
        .environment(VenueRegions.preview)
}
