import SwiftUI

/// The reader's own library: everything they have tracked, grouped and filtered.
///
/// Which half of it is on screen is chosen at the head of the list, and where
/// in the country and how it is broken up in the filter sheet the bar's
/// filter opens — see ``LibraryHalfPicker`` and ``FilterSheet``.
struct EventsView: View {
    @Environment(EventStore.self) private var store
    @Environment(VenueRegions.self) private var venues
    @Environment(RefreshNotices.self) private var notices: RefreshNotices?
    @PlaceNaming private var places
    /// Declared to be drawn again as the day turns — see ``EnvironmentValues/today``.
    @Environment(\.today) private var today

    @State private var filter: LibraryFilter = .upcoming
    @State private var grouping: Grouping = .date
    /// Where in the country the list is held to — see ``AreaFilter``. Not
    /// remembered, as Following's is not.
    @State private var area = AreaFilter()
    /// Whether Past is held to the events the reader went to with no playlist
    /// kept, so their set lists can be added one after another — see
    /// ``EventStore/lacksPlaylist(_:)``. Past's alone: let go on Upcoming.
    @State private var lackingPlaylist = false
    /// Whether the filter sheet is open — see ``FilterSheet``.
    @State private var isFiltering = false
    /// What the search field holds — see ``LibrarySearch``. Not remembered.
    @State private var query = ""
    /// Whether the search field is up — by the magnifying glass in the bar,
    /// or by pulling the list down to it.
    @State private var isSearching = false
    @State private var openEvent: Event?

    /// Picking events to remove. Kept apart from `openEvent`: while this is on,
    /// a tap chooses a row rather than opening it.
    @State private var isSelecting = false
    @State private var selection: Set<Event.ID> = []
    @State private var isConfirmingRemoval = false
    /// The row a swipe asked to take out, while its question is open.
    @State private var swipedAway: Event.ID?
    /// How many songs each past event was the first to play the reader — see
    /// ``FirstHeardReader``.
    @State private var firsts: [Event.ID: Int] = [:]
    /// What ``TicketReviewView`` is going through, while it is open.
    @State private var reviewing: TicketReviewList?
    @AppStorage(TicketReviewView.reviewedKey) private var ticketsReviewed: Double = 0
    @AppStorage(TicketReviewView.unpaidReviewedKey) private var unpaidWinsReviewed: Double = 0

    /// What the list shows, worked out once a drawing and handed down: the
    /// library, its half grouped, and how many there are — each a property
    /// of its own once, read several times a redraw, and every read went over
    /// the whole library again.
    private struct Shown {
        let library: [Event]
        let groups: [EventGroup]
        let count: Int
        /// The half on screen as the search leaves it, before the area has
        /// its say — what the filter sheet counts out of, and the subtitle
        /// says the count is of.
        let half: [Event]
        /// Selecting reaches what the filter is showing and no further —
        /// "Upcoming" on screen must not quietly take the past with it.
        let ids: Set<Event.ID>
        /// While the library is searched or held to an area, how many each
        /// half finds.
        let counts: [LibraryFilter: Int]?

        /// `library` is the whole of it whatever is searched for: a clash or
        /// a ticket awaited is the library's, not the search's. `lacksPlaylist`
        /// holds the past to the events it is true of, while it is given.
        init(library: [Event], filter: LibraryFilter, grouping: Grouping,
             search: LibrarySearch, note: (Event) -> String,
             area: AreaFilter, prefecture: (Event) -> String?,
             lacksPlaylist: ((Event) -> Bool)?) {
            self.library = library
            let searched = search.isEmpty ? library : library.filter { search.matches($0, note: note($0)) }
            half = filter.rows(of: searched)
            var found = area.isNarrowing
                ? searched.filter { area.matches(prefecture: prefecture($0)) }
                : searched
            if let lacksPlaylist { found = found.filter { $0.isUpcoming || lacksPlaylist($0) } }
            groups = EventGroup.groups(of: found, filter: filter, grouping: grouping)
            count = filter == .upcoming ? found.count(where: \.isUpcoming) : found.count { !$0.isUpcoming }
            ids = Set(groups.flatMap { $0.events.map(\.id) })
            if search.isEmpty, !area.isNarrowing, lacksPlaylist == nil {
                counts = nil
            } else {
                let upcoming = found.count(where: \.isUpcoming)
                counts = [.upcoming: upcoming, .past: found.count - upcoming]
            }
        }
    }

    private var search: LibrarySearch { LibrarySearch(query) }

    private var chosen: [Event] {
        selection.compactMap { store.event(id: $0) }
    }

    /// The events still ahead that clash with another of their day — they
    /// overlap, or a journey a sheet has asked Maps about takes longer than
    /// the time between them. Nothing is asked of Maps here: a row marks what
    /// the event's sheet found. See ``SameDay``.
    private func clashes(in library: [Event]) -> [Event.ID: SameDay.Clash] {
        guard filter == .upcoming else { return [:] }
        let travelTimes = TravelTimes.shared
        return SameDay.clashes(in: library.filter(\.isUpcoming)) { travelTimes.travel(for: $0)?.seconds }
    }

    /// The past events that have arrived with no ticket since the reader last
    /// went through them — what the row at the head of Past offers.
    private func awaitingTickets(in library: [Event]) -> [Event] {
        store.awaitingTickets(library, since: Date(timeIntervalSinceReferenceDate: ticketsReviewed),
                              unpaidSince: Date(timeIntervalSinceReferenceDate: unpaidWinsReviewed))
    }

    var body: some View {
        let lacksPlaylist: ((Event) -> Bool)? = lackingPlaylist ? { store.lacksPlaylist($0) } : nil
        let shown = Shown(library: store.library, filter: filter, grouping: grouping,
                          search: search, note: { store.tracking(for: $0).note },
                          area: area, prefecture: venues.prefecture(of:),
                          lacksPlaylist: lacksPlaylist)
        let subtitle = subtitle(shown)
        NavigationStack {
            list(shown)
            .background { if filter == .past { FirstHeardReader(firsts: $firsts) } }
            // The reader's own events, read here alone: nothing goes to
            // Eventernote, which is the Search tab's. Under the title rather
            // than at the foot, where the tab bar is — and
            // tucked away until asked for, since a field always there took
            // the large title down to the bar's (iOS 26).
            .listSearch(text: $query, isPresented: $isSearching, prompt: "Title, performer, venue or note")
            .washBackground()
            .navigationTitle("My Events")
            .navigationSubtitle(subtitle)
            .largeTitleOnMac(Text("My Events"), subtitle: subtitle)
            .pickingRows(isSelecting, selection: $selection, closing: $openEvent)
            .toolbar {
                // As on Following: picking rows is a different act from
                // finding or narrowing them, so Select stands apart from
                // the search and the filter.
                if !isSelecting {
                    ToolbarItem(placement: .primaryAction) {
                        // Lines behind the glass, as on Following. Plain, as
                        // the filter is while nothing is held back:
                        // in its group the tint says something is on.
                        Button("Search", systemImage: "text.magnifyingglass") { isSearching = true }
                            .tint(nil)
                    }
                    ToolbarItem(placement: .primaryAction) {
                        FilterButton(title: "Filter & Sort", active: tokens.count) { isFiltering = true }
                    }
                    ToolbarSpacer(.fixed, placement: .primaryAction)
                }
                SelectToolbar(isSelecting: $isSelecting, title: "Select Events",
                              canSelect: shown.count > 0)
                if isSelecting {
                    SelectionToolbar(
                        isEverythingSelected: selection == shown.ids,
                        selectAll: { selection = selection == shown.ids ? [] : shown.ids },
                        removeTitle: "Remove",
                        canRemove: !selection.isEmpty,
                        confirmation: RemovalConfirmation(
                            isPresented: $isConfirmingRemoval,
                            title: removalTitle,
                            message: selection.count == 1 ? EventRemoval.message : EventRemoval.messageForSeveral,
                            confirmTitle: "Remove",
                            cancelTitle: "Keep them",
                            confirm: {
                                store.remove(chosen)
                                endSelecting()
                            }
                        ),
                        markRead: filter == .upcoming ? markButton : nil,
                        markAttended: filter == .past ? attendedButton : nil,
                        remove: { isConfirmingRemoval = true }
                    )
                }
            }
            // Beside the list on an open iPhone Duo.
            .eventPane($openEvent)
            .venueDestination()
            .sheet(item: $reviewing) { TicketReviewView(events: $0.events).macSheetSize(.form) }
            .sheet(isPresented: $isFiltering) {
                FilterSheet(scope: Text("\(Text("My Events")) · \(Text(filter.label))"),
                            counts: (shown.count, shown.half.count),
                            isPristine: tokens.isEmpty, reset: clearFilter) {
                    AreaFilterSection(filter: $area,
                                      events: lackingPlaylist ? shown.half.filter(store.lacksPlaylist) : shown.half)
                    if filter == .past { playlistSection(shown) }
                    SortSection(selection: $grouping, options: Grouping.allCases, label: \.label)
                }
                .macSheetSize(.form)
            }
            // The library's halls are mostly placed by their own pages; those
            // added from a listing row are placed by name, as Following's are.
            .placingHalls(while: area.isNarrowing || isFiltering) {
                filter.rows(of: store.library)
            }
            // Nothing is left selected behind a filter or a search that no
            // longer shows it.
            .onChange(of: filter) {
                selection.removeAll()
                if filter != .past { lackingPlaylist = false }
            }
            .onChange(of: query) { selection.removeAll() }
            // Nothing stays picked behind an area that no longer shows it, or
            // once it has left the half by itself.
            .onChange(of: shown.ids) { _, shown in selection.formIntersection(shown) }
            // Read again as the sheet closes, against the copy the sheet has
            // just read: the row was marked as it stood when tapped, and a
            // page that had changed since would otherwise come back Updated
            // from the very sheet that showed the change. Beside the list, the
            // event goes as another row is chosen rather than as a sheet closes.
            .onChange(of: openEvent) { closed, open in
                guard let closed, open?.id != closed.id, let current = store.event(id: closed.id),
                      current.isUpcoming
                else { return }
                mark(current, read: true)
            }
        }
    }

    /// What Refresh on Me does, from a pull here: the account's list read, and
    /// the pages of what is ahead. In its own task, which a pull let go of does
    /// not end.
    private func refresh() async {
        guard store.eventernoteHandle != nil else {
            notices?.post(.refused("Link your Eventernote account on Me to refresh"))
            return
        }
        await Task {
            guard await store.refresh() else { return }
            notices?.report(.library(failure: store.refreshFailure), byHand: true)
        }.value
    }

    private func list(_ shown: Shown) -> some View {
        let clashes = clashes(in: shown.library)
        let groups = shown.groups
        // Said only to a reader who counts songs at all: one who keeps no
        // playlist has nothing missing from a count they never began.
        let marksLacking = filter == .past && shown.library.contains(where: store.keepsPlaylist)
        return List(selection: $selection.listSelection()) {
            // A section of its own with no gap after it, as Following's tokens
            // have: the gap a month opens with is for the month before it.
            // Held still while picking, for the reason the filter is put away.
            Section {
                LibraryHalfPicker(filter: $filter, counts: shown.counts)
                    .disabled(isSelecting)
                    .padding(.horizontal, 20)
                    .headRow(EdgeInsets(top: 8, leading: 0, bottom: tokens.isEmpty ? 14 : 10, trailing: 0))
                // What the half is held to, a tap from gone — and how it is
                // broken up, where that is not by date.
                if !tokens.isEmpty {
                    FilterTokens(tokens: tokens,
                                 note: grouping == .date ? nil : Text("Sorted by \(Text(grouping.label))"),
                                 open: { isFiltering = true }) {
                        clearFilter()
                    }
                    .disabled(isSelecting)
                    .headRow(EdgeInsets(top: 0, leading: 0, bottom: 14, trailing: 0))
                }
                // Under the picker, on Past alone and not while picking or
                // searching: an import's history arrives with no tickets, and
                // only a ticket says the reader went.
                if filter == .past, !isSelecting, search.isEmpty {
                    let awaiting = awaitingTickets(in: shown.library)
                    if !awaiting.isEmpty {
                        TicketReviewPrompt(count: awaiting.count) {
                            reviewing = TicketReviewList(events: awaiting)
                        } dismiss: {
                            withAnimation(.snappy) {
                                ticketsReviewed = Date.now.timeIntervalSinceReferenceDate
                                unpaidWinsReviewed = ticketsReviewed
                            }
                        }
                        .headRow(EdgeInsets(top: 0, leading: 16, bottom: 14, trailing: 16))
                    }
                }
            }
            .listSectionSpacing(0)

            if groups.isEmpty {
                emptyState(shown)
                    .frame(maxWidth: .infinity)
                    .headRow()
            }
            ForEach(groups) { group in
                Section {
                    ForEach(group.events) { event in
                        // Only an event still ahead is read or unread, as on
                        // Following: a past one is history rather than news, and
                        // its record has been pruned with the event anyway.
                        let unread = event.isUpcoming ? store.unread(event) : nil
                        let firsts = firstHeard(at: event)
                        LibraryRow(event: event, unread: unread, clash: clashes[event.id], firsts: firsts,
                                   lacksPlaylist: firsts == nil && marksLacking && store.lacksPlaylist(event),
                                   showsYear: grouping != .date) {
                            if event.isUpcoming { mark(event, read: true) }
                            openEvent = event
                        }
                            // In edit mode the row belongs to the selection, not
                            // to the sheet: the row's own button would otherwise
                            // take the tap, and only the strip the List draws
                            // its mark in would pick the row.
                            .allowsHitTesting(!isSelecting)
                            .pickedByClickOnMac(isSelecting, isPicked: selection.contains(event.id)) {
                                selection.toggle(event.id)
                            }
                            .groupedEventRow()
                            // Toward the tag, as on Following: a swipe from the
                            // leading edge reads the row, or unreads it.
                            // Not while picking, which a Mac does out of edit mode.
                            .swipeActions(edge: .leading, allowsFullSwipe: true) {
                                if event.isUpcoming, !isSelecting {
                                    RowReadButton(isUnread: unread != nil) {
                                        mark(event, read: unread != nil)
                                    }
                                }
                            }
                            // Every row, past or ahead: the one-row form of the
                            // selection bar's trash, and asked about first like
                            // it, since what the reader wrote on the event goes
                            // with it. No destructive role: that sends the row
                            // off the screen before the answer is in.
                            .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                                if !isSelecting {
                                    Button("Remove", systemImage: "trash") { swipedAway = event.id }
                                        .tint(.red)
                                }
                            }
                            // Both swipes again, from a right-click on a Mac. In
                            // a menu the destructive role only reddens the item.
                            .contextMenuOnMac {
                                if !isSelecting {
                                    if event.isUpcoming {
                                        RowReadButton(isUnread: unread != nil, inMenu: true) {
                                            mark(event, read: unread != nil)
                                        }
                                        Divider()
                                    }
                                    Button("Remove Event…", systemImage: "trash", role: .destructive) {
                                        swipedAway = event.id
                                    }
                                }
                            }
                            .confirmingRemoval(isPresented: Binding(
                                get: { swipedAway == event.id },
                                set: { if !$0 { swipedAway = nil } }
                            )) {
                                withAnimation(.snappy) { store.remove([event]) }
                            }
                    }
                } header: {
                    GroupHeader(label: Text(group.label), count: group.events.count)
                        .listRowInsets(GroupHeader.insets)
                }
                // By performer, the kana row or letter on the first performer
                // filed under it, as on Following and a prefecture's venues.
                .sectionIndexLabel(group.indexLabel)
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .listSectionIndexVisibility(grouping == .performer ? .visible : .hidden)
        // Drawn here rather than by the tab, so a notice stands above the
        // tab bar.
        // On the list itself, as on Following, so no sheet over it takes the
        // pull for its own.
        .refreshable { await refresh() }
        .refreshNotices(aboveBar: true)
        .monthSections()
        .pickingEditMode(isSelecting)
    }

    /// The subtitle carries the count that matters at the moment: how many are
    /// about to be acted on, rather than how many there are. Both halves mark
    /// as well as remove — Upcoming as read, Past as attended.
    /// While the list is held to an area, how much of the half is on screen,
    /// as Following says it.
    private func subtitle(_ shown: Shown) -> Text {
        if isSelecting {
            selection.isEmpty
                ? Text("Select events to mark or remove")
                : Text("^[\(selection.count) event](inflect: true) selected")
        } else if !tokens.isEmpty {
            Text("\(shown.count) of \(Text("^[\(shown.half.count) event](inflect: true)"))")
        } else {
            Text("^[\(shown.count) event](inflect: true)")
        }
    }

    /// Spelled out rather than inflected: a confirmation's title is handed to
    /// UIKit as plain text, and the `^[…](inflect:)` markup that reads as a
    /// count everywhere else in the app arrives there unprocessed.
    private var removalTitle: Text {
        selection.count == 1
            ? Text("Remove this event from your library?")
            : Text("Remove \(selection.count) events from your library?")
    }

    /// Following's logic, over the picked events still ahead: a past one has no
    /// read state, and would only write a record the next prune takes away.
    private var markButton: MarkReadButton {
        let picked = chosen.filter(\.isUpcoming)
        let marksRead = picked.isEmpty || picked.contains(where: store.isUnread)
        return MarkReadButton(marksRead: marksRead, isEnabled: !picked.isEmpty) {
            // One transaction for both. Here, unlike on Following, the dot
            // changes the row's height, and a List resizing its rows in an
            // animation left the edit-mode circles in place when edit mode was
            // ended outside it.
            withAnimation(.snappy) {
                endSelecting()
                store.markRead(picked, read: marksRead)
            }
        }
    }

    /// A ticket held for every picked event that has none, which makes each
    /// attended. One way: a ticket is taken back on the event's own Ticket
    /// Details, where what it was can be seen.
    private var attendedButton: MarkAttendedButton {
        let picked = chosen.filter { !store.tracking(for: $0).hasTicket }
        return MarkAttendedButton(isEnabled: !picked.isEmpty) {
            withAnimation(.snappy) {
                endSelecting()
                store.recordTickets(for: picked)
            }
        }
    }

    /// What a row says was new: nothing where nothing was, or where the ticket
    /// has since gone and the list has not been counted again.
    private func firstHeard(at event: Event) -> Int? {
        guard let count = firsts[event.id], count > 0, store.hasAttended(event) else { return nil }
        return count
    }

    private func mark(_ event: Event, read: Bool) {
        withAnimation(.snappy) { store.markRead([event], read: read) }
    }

    private func endSelecting() {
        isSelecting = false
        selection.removeAll()
    }

    @ViewBuilder
    private func emptyState(_ shown: Shown) -> some View {
        // What the search found and the area holds back is the area's to say.
        if !search.isEmpty, shown.half.isEmpty {
            ContentUnavailableView.search(text: query.trimmingCharacters(in: .whitespacesAndNewlines))
                .padding(.top, 40)
        } else if lackingPlaylist, !area.isNarrowing, search.isEmpty {
            allPlaylisted
                .padding(.top, 40)
        } else if !tokens.isEmpty {
            FilterNoMatches(active: tokens.count, ways: loosenings(shown))
            .padding(.horizontal, 16)
        } else {
            nothingKept
                .padding(.top, 40)
        }
    }

    /// What the half is held to — an area, the events with no playlist — as
    /// tokens under the title.
    private var tokens: [FilterToken] {
        var tokens: [FilterToken] = []
        if area.isNarrowing {
            tokens.append(FilterToken(id: "area", symbol: "map", label: area.summary(in: places)) { area = AreaFilter() })
        }
        if lackingPlaylist {
            tokens.append(FilterToken(id: "playlist", symbol: "music.note.list", label: Text("No Playlist")) {
                lackingPlaylist = false
            })
        }
        return tokens
    }

    private func clearFilter() {
        area = AreaFilter()
        lackingPlaylist = false
    }

    /// Each part of the filter let go, with what that brings back.
    private func loosenings(_ shown: Shown) -> [FilterLoosening] {
        let inArea = { (event: Event) in area.matches(prefecture: venues.prefecture(of: event)) }
        var ways: [FilterLoosening] = []
        if area.isNarrowing {
            ways.append(FilterLoosening(id: "area", symbol: "map", title: Text("Remove \(area.summary(in: places))"),
                                        count: lackingPlaylist ? shown.half.count(where: store.lacksPlaylist)
                                                               : shown.half.count) { area = AreaFilter() })
        }
        if lackingPlaylist {
            ways.append(FilterLoosening(id: "playlist", symbol: "music.note.list",
                                        title: Text("Remove \(Text("No Playlist"))"),
                                        count: area.isNarrowing ? shown.half.count(where: inArea) : shown.half.count) {
                lackingPlaylist = false
            })
        }
        if ways.count > 1 {
            ways.append(FilterLoosening(id: "all", symbol: "xmark", title: Text("Clear All Filters"),
                                        count: shown.half.count) { clearFilter() })
        }
        return ways
    }

    /// Past held to the events the reader went to with no playlist kept — what
    /// is left to add, one after another, for every song to be counted.
    private func playlistSection(_ shown: Shown) -> some View {
        let inArea = area.isNarrowing
            ? shown.half.filter { area.matches(prefecture: venues.prefecture(of: $0)) }
            : shown.half
        return FilterSection(title: "Set List", summary: lackingPlaylist ? Text("No Playlist") : nil) {
            FlowLayout(spacing: 7) {
                FilterChip(label: Text("All"), count: inArea.count, isOn: !lackingPlaylist) {
                    lackingPlaylist = false
                }
                FilterChip(label: Text("No Playlist"), count: inArea.count(where: store.lacksPlaylist),
                           isOn: lackingPlaylist) {
                    lackingPlaylist = true
                }
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .panel(cornerRadius: 22)
        }
    }

    /// Where every event the reader went to has its playlist: nothing left to
    /// add.
    private var allPlaylisted: some View {
        ContentUnavailableView {
            Label("Every Event Has a Playlist", systemImage: "music.note.list")
        } description: {
            Text("Every event you went to has an Apple Music playlist, so all of their songs are counted.")
        } actions: {
            Button("Show All Events") {
                withAnimation(.snappy) { lackingPlaylist = false }
            }
            .buttonStyle(.bordered)
        }
    }

    private var nothingKept: some View {
        ContentUnavailableView {
            Label(
                filter == .upcoming ? "No Upcoming Events" : "No Past Events",
                systemImage: "calendar"
            )
        } description: {
            Text("Events you track appear here. Find them in Search.")
        }
    }
}

#Preview {
    EventsView()
        .library(EventStore.preview)
        .environment(VenueRegions.preview)
}
