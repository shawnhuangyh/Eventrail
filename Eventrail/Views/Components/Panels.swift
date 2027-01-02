import SwiftUI

/// The circular control that puts an event in the reader's library — and, once
/// it is there, where it stands, as My Events says it.
///
/// It is the one gesture that turns something published into something the
/// reader has decided about, and it is offered in two places that are not the
/// library — a search result and a followed performer's date — so it has to
/// read the same in both.
///
/// Always an explicit choice: nothing found on Eventernote joins the library by
/// being looked at. **No button once it is kept**: a mark that says an event is
/// in has no business taking it out. That is the row's swipe, or a press held
/// on it, and the event's own sheet.
struct LibraryToggle: View {
    @Environment(EventStore.self) private var store

    let event: Event

    var body: some View {
        if store.isInLibrary(event) {
            StatusBadge(status: store.status(for: event))
                .transition(.scale(scale: 0.8).combined(with: .opacity))
        } else {
            Button {
                withAnimation(.snappy) { store.toggleLibraryMembership(event) }
            } label: {
                Image(systemName: "plus")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(Color.brandTint)
                    .frame(width: 38, height: 38)
                    .contentShape(.circle)
            }
            .buttonStyle(.plain)
            .circlePanel()
            .accessibilityLabel("Add to my events")
        }
    }
}

// MARK: - Taking an event out

/// What taking events out of the library is asked as, wherever it is done:
/// the trash, a swipe, a press held on a row, the event sheet's menus. Each says what goes with the event —
/// everything the reader wrote on it, on every device — and that the linked
/// account can bring the event back but not that.
enum EventRemoval {
    static var message: Text {
        Text("Its lottery entries, ticket details and notes are deleted too, on all your devices. If your Eventernote account still lists the event, it comes back on the next refresh, without them.")
    }

    static var messageForSeveral: Text {
        Text("Their lottery entries, ticket details and notes are deleted too, on all your devices. Anything your Eventernote account still lists comes back on the next refresh, without them; the rest you can add again from Search.")
    }
}

extension View {
    /// Asks before one event leaves the library. Hung off whatever asked, so
    /// the dialog points at it.
    func confirmingRemoval(isPresented: Binding<Bool>, remove: @escaping () -> Void) -> some View {
        confirmationDialog("Remove this event from your library?", isPresented: isPresented,
                           titleVisibility: .visible) {
            Button("Remove", role: .destructive, action: remove)
            Button("Keep it", role: .cancel) {}
        } message: {
            EventRemoval.message
        }
    }
}

// MARK: - Where a tap on a row goes

extension View {
    /// Opens an event's sheet over this screen.
    ///
    /// Every list in the app ends in the same sheet, so every list carried the
    /// same modifier written out in full. Kept as one so that a change to how
    /// an event is presented — a different detent, a different transition — is
    /// made once rather than in seven places, six of which would be found and
    /// one of which would not.
    ///
    /// The sheet draws refresh notices of its own, because it covers the root
    /// that draws everybody else's — see ``refreshNotices(aboveBar:showing:)``.
    /// It places them itself, so they stand clear of its action bar.
    ///
    /// `onDismiss` runs once the sheet has gone, not as it begins to go.
    func eventSheet(_ event: Binding<Event?>, onDismiss: (() -> Void)? = nil) -> some View {
        sheet(item: event, onDismiss: onDismiss) {
            EventDetailView(event: $0)
                .macSheetSize(.event)
        }
    }

    /// Registers a performer's page on this stack, and the reader's own
    /// history with a performer or a hall (``AttendedHistoryView``), which
    /// the performer's page opens.
    ///
    /// Each `NavigationStack` needs its own — a destination is not inherited
    /// across stacks, which is why the event sheet registers one too even
    /// though it was pushed from a screen that already had it.
    func performerDestination() -> some View {
        navigationDestination(for: PerformerLink.self) { PerformerView(link: $0) }
            .navigationDestination(for: AttendedLink.self) { AttendedHistoryView(link: $0) }
    }

    /// Registers a venue's page on this stack, with the performer's — a hall's
    /// page lists who plays there, and each of those names pushes a performer.
    ///
    /// And what the event's page opens besides: the 概要 rewritten
    /// (``SummaryEditsView``), from its What Changed card, and its Edit History
    /// (``EditHistoryView``), from its menu.
    /// Every stack the event's page pushes onto — its sheet's, and each list's
    /// it stands beside — registers this.
    func venueDestination() -> some View {
        performerDestination()
            .navigationDestination(for: VenueLink.self) { VenueView(link: $0) }
            .navigationDestination(for: SummaryEdits.self) { SummaryEditsView(edits: $0) }
            .navigationDestination(for: EditHistoryLink.self) { EditHistoryView(link: $0) }
    }
}
