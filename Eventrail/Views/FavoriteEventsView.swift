import SwiftUI

/// Everything the reader has hearted, in full.
///
/// The Me tab shows the first few and sends the rest here rather than growing
/// without limit: a card that runs past the bottom of the screen stops being a
/// summary of the library and becomes the library.
///
/// It carries the same controls My Events does — the halves at its head and
/// how it is broken up beside them, and the button that turns a tap on a row
/// into a choice — because by the time a list is long enough to need its own screen it is
/// long enough to need them.
struct FavoriteEventsView: View {
    @Environment(EventStore.self) private var store
    /// Declared to be drawn again as the day turns — see ``EnvironmentValues/today``.
    @Environment(\.today) private var today

    @State private var filter: LibraryFilter = .upcoming
    /// Whether the screen has chosen the half it opens on — see ``body``.
    @State private var hasChosenHalf = false
    @State private var grouping: Grouping = .date
    @State private var openEvent: Event?

    @State private var isSelecting = false
    @State private var selection: Set<Event.ID> = []
    @State private var isConfirmingRemoval = false
    /// How to put back the one just un-hearted, while the pill offers it.
    @State private var removal: RemovalUndo?

    /// A favourite can be an event met in Search and never added, whose
    /// facts are kept with the heart all the same.
    private var favorites: [Event] { store.favorites.upcomingFirst() }

    private var chosen: [Event] {
        selection.compactMap { store.event(id: $0) }
    }

    var body: some View {
        // Worked out once a drawing, as My Events works its own out.
        let favorites = self.favorites
        let groups = EventGroup.groups(of: favorites, filter: filter, grouping: grouping)
        // Picking reaches what the filter is showing and no further.
        let shownIDs = Set(groups.flatMap { $0.events.map(\.id) })
        let subtitle = subtitle(count: favorites.count)
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if !favorites.isEmpty {
                    HStack(spacing: 14) {
                        LibraryHalfPicker(filter: $filter)
                        EventListMenu(grouping: $grouping)
                    }
                    .disabled(isSelecting)
                    .padding(.horizontal, 4)
                }
                if favorites.isEmpty {
                    // Reachable by un-hearting the last one from this screen.
                    EmptyNote(FavoriteEventRow.emptyNote).padding(16).panel()
                } else if groups.isEmpty {
                    EmptyNote(filter == .upcoming
                              ? "Nothing you have hearted is still to come."
                              : "Nothing you have hearted has happened yet.")
                        .padding(16)
                        .panel()
                } else {
                    ForEach(groups) { group in
                        EventGroupCard(group: group) { event, showsDivider in
                            FavoriteEventRow(event: event, showsYear: grouping != .date, showsDivider: showsDivider,
                                             isSelecting: isSelecting,
                                             isSelected: selection.contains(event.id),
                                             removed: { removal = $0 }) {
                                if isSelecting {
                                    toggle(event)
                                } else {
                                    openEvent = event
                                }
                            }
                        }
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
        }
        // Inside the room the pill leaves, so a notice — the Me card's
        // refresh can still be running — stands above it.
        .refreshNotices(aboveBar: true)
        .safeAreaInset(edge: .bottom) {
            if let removal {
                RemovalUndoPill(removal: removal) { self.removal = nil }
                    .padding(.bottom, 8)
            }
        }
        .washBackground()
        .navigationTitle("Favorite Events")
        .navigationSubtitle(subtitle)
        .largeTitleOnMac(Text("Favorite Events"), subtitle: subtitle)
        .pickingRows(isSelecting, selection: $selection, closing: $openEvent)
        .toolbar {
            SelectToolbar(isSelecting: $isSelecting, title: "Select Events",
                          canSelect: !favorites.isEmpty)
            if isSelecting {
                SelectionToolbar(
                    isEverythingSelected: selection == shownIDs,
                    selectAll: { selection = selection == shownIDs ? [] : shownIDs },
                    removeTitle: "Remove",
                    canRemove: !selection.isEmpty,
                    // Asked for the same reason My Events asks: a bar that empties
                    // a list on one tap is worth a second one, even where the act
                    // itself is mild.
                    confirmation: RemovalConfirmation(
                        isPresented: $isConfirmingRemoval,
                        title: removalTitle,
                        message: removalMessage,
                        confirmTitle: "Remove",
                        cancelTitle: "Keep them",
                        confirm: removeChosen
                    ),
                    remove: { isConfirmingRemoval = true }
                )
            }
        }
        .eventPane($openEvent)
        // Opened on the past where nothing hearted is still to come, as Not on
        // Your Account is, rather than on an empty Upcoming behind a card that
        // has just shown a favourite. Once, so coming back from an event
        // leaves the half the reader chose.
        .onAppear {
            guard !hasChosenHalf else { return }
            hasChosenHalf = true
            let favorites = self.favorites
            if !favorites.isEmpty, !favorites.contains(where: \.isUpcoming) { filter = .past }
        }
        .onChange(of: filter) { selection.removeAll() }
    }

    /// The subtitle carries the count that matters at the moment: how many are
    /// about to go, rather than how many there are.
    private func subtitle(count: Int) -> Text {
        if isSelecting {
            selection.isEmpty
                ? Text("Select events to remove")
                : Text("^[\(selection.count) event](inflect: true) selected")
        } else {
            Text("^[\(count) event](inflect: true)")
        }
    }

    private func toggle(_ event: Event) {
        if selection.contains(event.id) {
            selection.remove(event.id)
        } else {
            selection.insert(event.id)
        }
    }

    /// Spelled out rather than inflected: a dialog's words reach UIKit as plain
    /// text, and the `^[…](inflect:)` markup would arrive there unprocessed.
    private var removalTitle: Text {
        selection.count == 1
            ? Text("Remove this event from your favorites?")
            : Text("Remove \(selection.count) events from your favorites?")
    }

    /// What un-hearting leaves of the picked events. One in the library stays
    /// there; one met in Search or on Following and only hearted was kept in
    /// the app by its heart alone, and is found again only through Search.
    private var removalMessage: Text {
        let events = chosen
        let kept = events.filter { store.isInLibrary($0) }.count
        if kept == events.count {
            return Text("Only the heart comes off — they stay in your library, and you can heart them again any time.")
        } else if kept > 0 {
            return Text("Only the hearts come off. Those in your library stay there; to heart the rest again, find them in Search.")
        } else if events.count == 1 {
            return Text("Only the heart comes off. The event is not in your library, so to heart it again, find it in Search.")
        } else {
            return Text("Only the hearts come off. They are not in your library, so to heart them again, find them in Search.")
        }
    }

    /// Un-hearting rather than removing: an event in the library stays there.
    /// Only the ones still hearted: a heart taken off on another device while
    /// they were picked was put back by a toggle.
    private func removeChosen() {
        let events = chosen.filter(store.isFavorite)
        withAnimation(.snappy) {
            for event in events { store.toggleFavorite(event) }
        }
        isSelecting = false
    }
}

#Preview {
    NavigationStack {
        FavoriteEventsView()
    }
    .library(EventStore.preview)
}
