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
    /// The performers' order, open over the list (``ArrangePerformersView``).
    @State private var arranging: ArrangingPerformers?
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
    /// The kept date whose removal a swipe has asked about.
    @State private var swipedAway: Event.ID?

    /// Everyone followed, in the order ``EventStore/followedProfiles`` gives.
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
    private func narrowed(_ events: [Event], unread: Set<Event.ID>) -> [Event] {
        let placed = filtered(events)
        guard unreadOnly else { return placed }
        return placed.filter { unread.contains($0.id) || readWhileFiltering.contains($0.id) }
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
        /// Which of `everyone` the reader has not read.
        let unread: Set<Event.ID>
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
        let unread = followed.unread(for: performers, in: store)
        let events = narrowed(published, unread: unread)
        let performerGroups = store.performerGroups
        let followOrder = store.followOrder
        let groups = switch order {
        case .date: EventGroup.byMonth(events)
        // Among those on screen: a date shared with someone the filter leaves
        // out goes under the one picked, or the group they are billed beside.
        case .performer: EventGroup.byPerformer(events, order: followOrder) {
            followed.credited(on: $0, among: shown, groups: performerGroups, order: followOrder).first
        }
        }
        return Listing(performers: performers, shown: shown, everyone: everyone, unread: unread, published: published,
                       events: events, groups: groups, ids: Set(events.map(\.id)))
    }

    var body: some View {
        let performers = self.performers
        let listing = listing(of: performers)
        let subtitle = subtitle(listing)
        NavigationStack(path: $path) {
            List(selection: $selection.listSelection()) {
                if performers.isEmpty {
                    nobodyFollowed.headRow()
                } else {
                    // Sections of their own with no gap after them: the gap a
                    // month opens with is for the month before it, not for
                    // the pills or the tokens.
                    Section {
                        rail(listing)
                            .disabled(isSelecting)
                            .headRow(EdgeInsets(top: 4, leading: 0, bottom: 8, trailing: 0))
                    }
                    .listSectionSpacing(0)
                    if !shownTokens.isEmpty {
                        Section {
                            // How the list is broken up after what holds it
                            // back, where that is not by month, as My Events
                            // says it.
                            FilterTokens(tokens: shownTokens,
                                         note: order == .date ? nil : Text("Sorted by \(Text(order.label))"),
                                         open: { isFiltering = true }) {
                                filter = FollowingFilter()
                            }
                            .disabled(isSelecting)
                            .headRow(EdgeInsets(top: 0, leading: 0, bottom: 14, trailing: 0))
                        }
                        .listSectionSpacing(0)
                    }
                    // The whole screen goes to the failure only when there is
                    // nothing cached to fall back on. Otherwise the last copy
                    // stays up and the failure goes under it.
                    if let failure = followed.failure, !holdsAnything {
                        SearchFailure(message: failure) { await reload() }.headRow()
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
                        .headRow()
                        failureNote
                    } else {
                        sections(listing.groups, performers: performers)
                        if followed.isLoading { SearchProgress(compact: true).headRow() }
                        failureNote
                    }
                }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            // Down the trailing edge while the dates stand under their
            // performers, filed by name rather than as the reader arranged
            // them.
            .listSectionIndexVisibility(listing.groups.first?.indexLabel != nil ? .visible : .hidden)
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
            // As on My Events: the dates already read, searched here alone,
            // under the title and tucked away until asked for.
            .listSearch(text: $query, isPresented: $isSearching, prompt: "Title, performer, venue or note")
            .washBackground()
            .navigationTitle("Following")
            .navigationSubtitle(subtitle)
            .largeTitleOnMac(Text("Following"), subtitle: subtitle)
            .pickingRows(isSelecting, selection: $selection, closing: $openEvent)
            .toolbar { toolbar(listing) }
            .venueDestination()
            .navigationDestination(for: FollowingPage.self) { _ in FollowedPerformersView() }
            .eventPane($openEvent)
            .sheet(isPresented: $isFiltering) { filterSheet(listing).macSheetSize(.form) }
            .sheet(item: $arranging) { _ in ArrangePerformersView().macSheetSize(.form) }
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
        // No count of dates before any listing has been read: "0 events" over
        // the first read's spinner said nobody had any.
        guard holdsAnything else { return people }
        guard filter.isNarrowing || unreadOnly || !search.isEmpty else {
            let dates = Text("^[\(listing.everyone.count) event](inflect: true)")
            let unread = listing.unread.count
            guard unread > 0 else { return Text("\(people) · \(dates)") }
            return Text("\(people) · \(dates) · \(unread) unread")
        }
        // Out of everyone's: whose dates they are is part of the filter now.
        let shown = Text("\(listing.events.count) of \(Text("^[\(listing.everyone.count) event](inflect: true)"))")
        let unread = listing.events.count { listing.unread.contains($0.id) }
        guard unread > 0 else { return shown }
        return Text("\(shown) · \(unread) unread")
    }

    // MARK: - The bar

    @ToolbarContentBuilder
    private func toolbar(_ listing: Listing) -> some ToolbarContent {
        if !listing.performers.isEmpty {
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
                // them, and stands apart: the search and the filter together,
                // then Select. Show only what is unread is the rail's.
                ToolbarItem(placement: .primaryAction) {
                    // Lines behind the glass, since it searches this list: the
                    // plain one is the Search tab's, beside it on an iPad.
                    // Plain, as the filter is while off: in this group the
                    // tint says something is on.
                    Button("Search", systemImage: "text.magnifyingglass") { isSearching = true }
                        .tint(nil)
                }
                ToolbarItem(placement: .primaryAction) {
                    FilterButton(title: "Filter & Sort", active: tokens.count) { isFiltering = true }
                }
                ToolbarSpacer(.fixed, placement: .primaryAction)
                ToolbarItem(placement: .primaryAction) {
                    SelectButton(title: "Select Events") { isSelecting = true }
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

    // MARK: - The filter

    /// Whose dates the list is held to, at its head — see ``PerformerRail``.
    ///
    /// As the reader arranged them, or else whoever is starred first (Shawn),
    /// then in the order of each performer's next date
    /// (``FollowedDates/pillOrder(of:starred:ahead:)``) — whatever the search
    /// and the filter leave, so no pill moves as either does; what a pill says is of what they leave, as every count in
    /// the filter sheet is.
    private func rail(_ listing: Listing) -> PerformerRail {
        let isUnread = { (event: Event) in listing.unread.contains(event.id) }
        let whole = followed.ahead(in: listing.everyone, isUnread: isUnread)
        let isHeld = filter.date.isNarrowing || filter.area.isNarrowing || !search.isEmpty
        let left = isHeld ? filtered(searched(listing.everyone)) : listing.everyone
        return PerformerRail(
            people: $filter.people,
            unreadOnly: $unreadOnly,
            // One person followed is nobody to pick among.
            performers: listing.performers.count == 1 ? [] : store.isFollowedArranged
                ? listing.performers
                : followed.pillOrder(of: listing.performers, starred: store.starredPerformers, ahead: whole),
            starred: store.starredPerformers,
            everyone: holdsAnything ? left.count : nil,
            unread: holdsAnything ? left.count(where: isUnread) : nil,
            ahead: isHeld ? followed.ahead(in: left, isUnread: isUnread) : whole,
            showPerformers: { path.append(FollowingPage.performers) },
            arrange: { arranging = ArrangingPerformers() }
        )
    }

    /// The days, the location and the performers, each counted over what
    /// the other two leave — and the subtitle over what all three leave,
    /// read or not, as every count in the sheet is: Unread is the rail's, not
    /// the filter's, and counted in, the subtitle said 3 of 37
    /// over chips that added up to 18.
    private func filterSheet(_ listing: Listing) -> some View {
        let published = listing.published
        let performers = listing.performers
        // What the days and the location leave of everyone's dates, once:
        // each performer's chip counts their own among them rather than
        // merging their listing again for each chip.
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
        guard let first = picked.first else { return Text("All") }
        let name = Text(verbatim: first.name)
        return picked.count == 1 ? name : Text("\(name) +\(picked.count - 1)")
    }

    /// The tokens drawn over the list: whoever is picked is said by their pill
    /// instead — see ``PerformerRail``.
    private var shownTokens: [FilterToken] { tokens.filter { $0.id != "people" } }

    /// Each part of the filter holding anything back, as a token.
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
                .headRow(EdgeInsets(top: 4, leading: 16, bottom: 0, trailing: 16))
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
        let performerGroups = store.performerGroups
        let followOrder = store.followOrder
        ForEach(groups) { group in
            Section {
                ForEach(group.events) { event in
                    let unread = store.unread(event)
                    let isUnread = unread != nil
                    FollowedDateRow(event: event,
                                    billing: followed.credited(on: event, among: performers,
                                                               groups: performerGroups, order: followOrder),
                                    unread: unread,
                                    showPerformer: { path.append($0) },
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
                        // A date kept goes as it goes on My Events, and is
                        // asked about first there as here.
                        .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                            if !isSelecting, store.isInLibrary(event) {
                                Button("Remove", systemImage: "trash") { swipedAway = event.id }
                                    .tint(.red)
                            }
                        }
                        // The swipes again, from a right-click on a Mac.
                        .contextMenuOnMac {
                            if !isSelecting {
                                RowReadButton(isUnread: isUnread, inMenu: true) { mark([event], read: isUnread) }
                                if store.isInLibrary(event) {
                                    Divider()
                                    Button("Remove Event…", systemImage: "trash", role: .destructive) {
                                        swipedAway = event.id
                                    }
                                }
                            }
                        }
                        .confirmingRemoval(isPresented: Binding(
                            get: { swipedAway == event.id },
                            set: { if !$0 { swipedAway = nil } }
                        )) {
                            withAnimation(.snappy) { store.remove(CollectionOfOne(event)) }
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

/// Whose dates Following is held to, under Performers in its ``FilterSheet``: All,
/// then each followed performer as a chip with how many dates they would
/// leave. Several at once; All lets them go.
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
                FilterChip(label: Text("All"), count: count(nil), isOn: people.isEmpty) {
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

/// Whose dates Following is held to, at the head of its list: All (Shawn: not Everyone), then
/// Unread, which shows only the dates not looked at yet of whoever is picked, then a
/// pill for each followed performer — a dot while any of their dates is unread,
/// a star where the reader starred them, the name and how many they have, and
/// nothing more (Shawn) — and everyone followed, in full, at the end
/// (``FollowedPerformersView``).
///
/// What else holds the list back stands under them as ``FilterTokens``, smaller
/// and only washed with the tint, each with its symbol and ✕, where a pill here
/// is drawn as a card is and filled whole once picked. A performer picked is
/// said by their pill, and takes no token.
///
/// Several at once (Shawn): a tap adds a performer and a tap on one picked
/// lets them go, as the filter sheet's chips do over the same
/// ``FollowingFilter/people``. While anything is on, a ✕ stands at the
/// trailing end, out of the scroll, and lets it all go, as All does — there rather than
/// at the head, where its coming would move every pill from under the finger
/// between one pick and the next.
///
/// A pill held down stars its performer, or opens the order they all stand in
/// (``ArrangePerformersView``).
private struct PerformerRail: View {
    @Binding var people: Set<PerformerProfile.ID>
    /// Whether only what is unread is shown.
    @Binding var unreadOnly: Bool
    /// Everyone followed, in the order their pills stand — nobody where there
    /// is one alone.
    let performers: [PerformerProfile]
    /// Whoever of them is starred.
    let starred: Set<PerformerProfile.ID>
    /// How many dates everyone's leave as the rest of the filter stands; nil
    /// before any listing has been read.
    let everyone: Int?
    /// How many of those are unread.
    let unread: Int?
    /// What each performer's leave; nothing for a listing still to be read.
    let ahead: [PerformerProfile.ID: FollowedDates.Ahead]
    let showPerformers: () -> Void
    let arrange: () -> Void

    /// Whether what `people` is about to hold is a pill tapped here.
    @State private var isTapped = false

    private static let height: CGFloat = 36
    /// What a tap has to land in, over and under the pill too.
    private static let reach: CGFloat = 44
    private static let everyoneID = -1
    private static let unreadID = -2
    private var isOn: Bool { unreadOnly || !people.isEmpty }

    var body: some View {
        HStack(spacing: 0) {
            pills
            if isOn {
                clearButton
                    .padding(.trailing, 12)
                    .transition(.scale(scale: 0.6).combined(with: .opacity))
            }
        }
        // However they were let go: here, in the sheet, from the tokens.
        .animation(.snappy, value: isOn)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Text("Performers"))
    }

    private var pills: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal) {
                // Lazy, at a height of its own: an account can follow
                // hundreds, and the row is drawn again at every write.
                LazyHStack(spacing: 8) {
                    everyonePill.id(Self.everyoneID)
                    unreadPill.id(Self.unreadID)
                    ForEach(performers) { pill($0) }
                    allButton
                }
                .frame(height: Self.reach)
            }
            .contentMargins(.horizontal, 16, for: .scrollContent)
            .scrollIndicators(.hidden)
            // Run out at either end rather than cut: beside an open event the
            // list ends in the middle of the wash, with no edge to go under.
            .mask {
                HStack(spacing: 0) {
                    LinearGradient(colors: [.clear, .black], startPoint: .leading, endPoint: .trailing)
                        .frame(width: 14)
                    Color.black
                    LinearGradient(colors: [.black, .clear], startPoint: .leading, endPoint: .trailing)
                        .frame(width: 14)
                }
            }
            // Whoever was just picked, here half out of sight or in the filter
            // sheet, is brought on screen, and no further than that: the next
            // one is picked from beside them. Everyone let go at once goes
            // back to the start; the last of them tapped off does not, since
            // someone else is likely next.
            .onChange(of: people) { before, people in
                let added = performers.first { people.contains($0.id) && !before.contains($0.id) }
                withAnimation(.snappy) {
                    if let added {
                        proxy.scrollTo(added.id)
                    } else if people.isEmpty, !isTapped {
                        proxy.scrollTo(Self.everyoneID)
                    }
                }
                isTapped = false
            }
        }
    }

    private var clearButton: some View {
        Button {
            withAnimation(.snappy) { letGo() }
        } label: {
            Image(systemName: "xmark")
                .font(.system(size: 12, weight: .bold))
                .foregroundStyle(.secondary)
                .frame(width: Self.height, height: Self.height)
                .circlePanel()
                .frame(width: Self.reach, height: Self.reach)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text("Clear"))
    }

    private var everyonePill: some View {
        pill(Text("All"), count: everyone, isOn: !isOn, choose: letGo)
    }

    /// The dates not looked at yet, with the dot that marks them everywhere.
    /// Always there, dimmed with none left, so nothing moves as the last is
    /// read.
    private var unreadPill: some View {
        pill(Text("Unread"), count: unread, hasUnread: (unread ?? 0) > 0, isOn: unreadOnly) { unreadOnly.toggle() }
            .opacity(unread == 0 && !unreadOnly ? 0.55 : 1)
    }

    private func letGo() {
        people = []
        unreadOnly = false
    }

    private func pill(_ performer: PerformerProfile) -> some View {
        let isOn = people.contains(performer.id)
        let ahead = ahead[performer.id]
        return pill(Text(verbatim: performer.name), count: ahead?.count, hasUnread: ahead?.hasUnread == true,
                    isStarred: starred.contains(performer.id), isOn: isOn) {
            isTapped = true
            people.toggle(performer.id)
        }
        .contentShape(.contextMenuPreview, .capsule)
        .contextMenu {
            StarButton(performer: performer)
            Button("Arrange Performers", systemImage: "arrow.up.arrow.down", action: arrange)
        }
        // Nothing of theirs to show, as the search and the filter stand.
        .opacity(ahead?.count == 0 && !isOn ? 0.55 : 1)
        .id(performer.id)
    }

    private var allButton: some View {
        Button(action: showPerformers) {
            HStack(spacing: 6) {
                Text("See All")
                    .font(.system(size: 14, weight: .semibold))
                RowChevron()
            }
            .foregroundStyle(Color.brandTint)
            .padding(.horizontal, 10)
            .frame(height: Self.reach)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text("Following Performers"))
    }

    /// The unread dot leads, as in Mail: between the name and the count it read
    /// as a separator. `count` is nil while their listing is still to be read:
    /// none of them, and not asked yet, are different things to say.
    private func pill(_ name: Text, count: Int?, hasUnread: Bool = false, isStarred: Bool = false, isOn: Bool,
                      choose: @escaping () -> Void) -> some View {
        let states = [isStarred ? Text("Starred") : nil, hasUnread ? Text("Unread") : nil].compactMap(\.self)
        return Button {
            withAnimation(.snappy) { choose() }
        } label: {
            HStack(spacing: 6) {
                if hasUnread {
                    Circle()
                        .fill(isOn ? Color.white : Color.brandTint)
                        .frame(width: 6, height: 6)
                }
                if isStarred {
                    Image(systemName: "star.fill")
                        .font(.system(size: 11))
                        .foregroundStyle(isOn ? Color.white : Color.starred)
                }
                // The count on the name's baseline, as a count beside a name
                // is everywhere else.
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    WidthLimit(most: 180) {
                        name
                            .font(.system(size: 14, weight: .semibold))
                            .lineLimit(1)
                    }
                    if let count {
                        Text(count, format: .number)
                            .font(.system(size: 12, weight: .semibold))
                            .monospacedDigit()
                            .foregroundStyle(isOn ? AnyShapeStyle(Color.white.opacity(0.8)) : AnyShapeStyle(.secondary))
                    }
                }
            }
            .fixedSize()
            .padding(.horizontal, 15)
            .frame(height: Self.height)
            .foregroundStyle(isOn ? AnyShapeStyle(Color.white) : AnyShapeStyle(.primary))
            // The choice is the tint alone, as a chip's is.
            .background {
                if isOn {
                    Capsule().fill(Color.solidTint)
                } else {
                    Color.clear.capsulePanel()
                }
            }
            .frame(height: Self.reach)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(count.map { Text("\(name), ^[\($0) event](inflect: true)") } ?? name)
        .accessibilityValue(states.dropFirst().reduce(states.first ?? Text(verbatim: "")) { Text("\($0), \($1)") })
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

/// Its content at the size it asks for, but no wider than `most` — where a
/// `frame(maxWidth:)` in a row that scrolls sideways, offered no width, lets
/// a long name run on out of its frame.
private struct WidthLimit: Layout {
    let most: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard let content = subviews.first else { return .zero }
        let ideal = content.sizeThatFits(.unspecified)
        return ideal.width <= most ? ideal : content.sizeThatFits(ProposedViewSize(width: most, height: nil))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        subviews.first?.place(at: bounds.origin, proposal: ProposedViewSize(bounds.size))
    }
}

/// What Following pushes besides a performer or a hall.
private enum FollowingPage: Hashable {
    /// Everyone followed, in full, from the end of the performers' pills.
    case performers
}

/// One published date, captioned with whichever followed performers are billed
/// on it, a group standing for its members
/// (``FollowedDates/credited(on:among:groups:order:)``). Tapping the caption opens
/// that performer; the circular control adds the event to the library, or takes
/// it out again. The tag after the names says the reader has not looked at this
/// copy of it yet — New, or Updated where the listing changed after they did,
/// with what changed under the date. A tag
/// rather than a dot, because the caption above already leads with one.
private struct FollowedDateRow: View {
    /// Which clock the day and times are printed on — see ``TimeDisplay``.
    @AppStorage(TimeDisplay.storageKey) private var timeDisplay = TimeDisplay.venue
    let event: Event
    let billing: [PerformerLink]
    let unread: FollowingUnread?
    let showPerformer: (PerformerLink) -> Void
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
