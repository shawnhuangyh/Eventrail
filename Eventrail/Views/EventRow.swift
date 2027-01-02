import SwiftUI

/// Flyer, title, venue and timing — the part every event row shares.
struct EventRowContent<Billing: View, Trailing: View>: View {
    /// Which clock the day and times are printed on — see ``TimeDisplay``.
    @AppStorage(TimeDisplay.storageKey) private var timeDisplay = TimeDisplay.venue
    @Environment(\.dynamicTypeSize) private var textSize

    let event: Event
    /// Shown after the date: the start time in the library, the listed head
    /// count in search results.
    let detail: Text
    /// The line under the title. Where the event is, in every list that could
    /// be about anywhere — and who is on it where the list is already one
    /// hall's, since there the venue is the one thing every row has in common.
    var caption: Text
    /// Shown above the title where the row belongs to somebody rather than
    /// standing on its own — whose date this is, on the Following list. Empty
    /// everywhere the list is already about one thing.
    @ViewBuilder var billing: Billing
    @ViewBuilder var trailing: Trailing
    /// What a tap on a row that is no button opens — Following's and Search's,
    /// which hold buttons of their own and open the event by a tap gesture.
    /// A gesture is nothing to VoiceOver or Voice Control, so the row's words
    /// are then one button for them, under the buttons beside it.
    var opens: (() -> Void)?
    /// What changed since the reader last read the event, on the rows that
    /// carry an Updated tag: the day, start, hall or title printed in
    /// ``Color/changedListing`` where it is one of them, and the rest of
    /// what is new in a line under the date (``ListingChangesLine``). Only as
    /// it is now — what it was is on the sheet.
    var changes: ListingChanges?
    /// What is wrong with the row's time, in red under the date.
    var warning: Text?

    var body: some View {
        // Centred, not top-aligned: the flyer is a fixed 5:7 block and the text
        // beside it is one line shorter whenever the title fits on one line, so
        // pinning both to the top left the row ragged along the bottom.
        HStack(alignment: .center, spacing: 13) {
            FlyerThumbnail(url: event.imageURL)

            VStack(alignment: .leading, spacing: 5) {
                billing
                VStack(alignment: .leading, spacing: 5) {
                    Text(event.title)
                        .scalingFont(size: 14.5, weight: .semibold)
                        .foregroundStyle(style(changed: changes?.titleChanged, else: .primary))
                        // A third at the largest sizes, where two hold little
                        // more than the tour's name.
                        .titleLines(textSize >= .xxLarge ? 3 : 2)
                        .fixedSize(horizontal: false, vertical: true)
                    caption
                        .scalingFont(size: 12)
                        .foregroundStyle(style(changed: changes?.venueChanged, else: .secondary))
                        .lineLimit(1)
                    // The day and the start on one line while they fit, and
                    // the start under the day where they do not: at the
                    // largest text sizes the day broke in two beside it —
                    // "Thu, Apr" over "29, 2027".
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 7) {
                            day
                            Circle()
                                .fill(.tertiary)
                                .frame(width: 3, height: 3)
                            start
                        }
                        VStack(alignment: .leading, spacing: 3) {
                            day
                            start
                        }
                    }
                    .padding(.top, 1)
                    if let warning {
                        warning
                            .scalingFont(size: 11.5, weight: .semibold)
                            .foregroundStyle(.red)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    if let changes { ListingChangesLine(changes: changes) }
                }
                .modifier(OpensEvent(open: opens))
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            trailing
        }
        .padding(12)
    }

    private var day: some View {
        Text(event.shown(on: timeDisplay).dayLine)
            .scalingFont(size: 12, weight: .semibold)
            .monospacedDigit()
            .foregroundStyle(style(changed: changes?.changed(.day), else: .primary))
    }

    /// The start: a row prints no other time.
    private var start: some View {
        detail
            .scalingFont(size: 12, weight: .medium)
            .monospacedDigit()
            .foregroundStyle(style(changed: changes?.changed(.time(.startsAt)), else: .secondary))
    }

    /// ``Color/changedListing`` where the field changed, else its usual style.
    private func style(changed: Bool?, else usual: HierarchicalShapeStyle) -> AnyShapeStyle {
        changed == true ? AnyShapeStyle(Color.changedListing) : AnyShapeStyle(usual)
    }
}

extension EventRowContent {
    /// The venue under the title, which is what places a row in every list that
    /// is not already about one place.
    init(
        event: Event, detail: Text, changes: ListingChanges? = nil, warning: Text? = nil,
        opens: (() -> Void)? = nil,
        @ViewBuilder billing: () -> Billing, @ViewBuilder trailing: () -> Trailing
    ) {
        self.init(event: event, detail: detail, caption: Text(event.venue),
                  billing: billing, trailing: trailing, opens: opens, changes: changes, warning: warning)
    }
}

extension EventRowContent where Billing == EmptyView {
    /// A row about the event alone, which is every list but Following.
    init(event: Event, detail: Text, caption: Text? = nil, opens: (() -> Void)? = nil,
         @ViewBuilder trailing: () -> Trailing) {
        self.init(event: event, detail: detail, caption: caption ?? Text(event.venue),
                  billing: { EmptyView() }, trailing: trailing, opens: opens)
    }
}

/// A row's words as one button that opens its event, for VoiceOver and Voice
/// Control — see ``EventRowContent/opens``. Left alone where the row is a
/// button already.
private struct OpensEvent: ViewModifier {
    let open: (() -> Void)?

    func body(content: Content) -> some View {
        if let open {
            content
                .accessibilityElement(children: .combine)
                .accessibilityAddTraits(.isButton)
                .accessibilityHint("Opens the event")
                .accessibilityAction(.default, open)
        } else {
            content
        }
    }
}

extension Event {
    /// What a row says after the day.
    ///
    /// Eventernote routinely announces an event months before it publishes a
    /// start time, and a performer's own listing prints one for some rows and
    /// not others, so a row says so rather than inventing an hour. Three lists
    /// each said it in their own identical copy; a search result has one more
    /// thing to offer and says so for itself.
    var timeDetail: Text {
        timeLine.map { Text(verbatim: $0) } ?? Text("TBA")
    }
}

/// A row in the reader's own library. Tapping it opens the event.
struct LibraryRow: View {
    @Environment(EventStore.self) private var store
    /// Which clock the day and times are printed on — see ``TimeDisplay``.
    @AppStorage(TimeDisplay.storageKey) private var timeDisplay = TimeDisplay.venue

    let event: Event
    /// Why the reader has not looked at this event yet, for the tag above the
    /// title — nil where they have, and on every event already past.
    var unread: FollowingUnread? = nil
    /// Why it cannot be made beside another event the reader keeps that day,
    /// for the line under its date — see ``SameDay``. Nil where it can, as
    /// far as is known, and on every list but My Events' Upcoming.
    var clash: SameDay.Clash? = nil
    /// How many songs the reader first heard live at this event, as far as the
    /// set lists they keep say — nil where none, and on every list but My
    /// Events' Past. See ``FirstHeardReader``.
    var firsts: Int? = nil
    /// Whether to say no playlist is kept for it, where the reader went — see
    /// ``NoPlaylistTag``.
    var lacksPlaylist = false
    /// Whether the event's status is on the row: not in a list of one status
    /// alone, where the title has its room.
    var showsStatus = true
    let open: () -> Void

    /// Which way the event clashes with another of the day, in words: a
    /// triangle alone said something was wrong and not what. With which event
    /// is the sheet's to say.
    private var warning: Text? {
        switch clash {
        case nil: nil
        case .overlap:
            Text("Overlaps another event")
                .accessibilityLabel(Text("Overlaps another event that day"))
        default:
            Text("May not make it from another event")
                .accessibilityLabel(Text("Not enough time to get there from another event that day"))
        }
    }

    var body: some View {
        Button(action: open) {
            EventRowContent(event: event, detail: event.shown(on: timeDisplay).timeDetail,
                            changes: unread?.changes, warning: warning) {
                // Above the title, where Following carries it after the names:
                // a library row has no billing line to put it on the end of.
                if let unread { UnreadTag(unread: unread) }
            } trailing: {
                // Held apart over the row's full height rather than packed into
                // the middle of it: the badge belongs beside the title it
                // qualifies, and the chevron in the corner it points out of.
                VStack(alignment: .trailing, spacing: 0) {
                    if showsStatus { StatusBadge(status: store.status(for: event)) }
                    Spacer(minLength: 7)
                    if let firsts {
                        FirstHeardTag(label: Text("+\(firsts) new"))
                            .accessibilityLabel(Text("^[\(firsts) song](inflect: true) heard for the first time"))
                            .transition(.opacity)
                        Spacer(minLength: 7)
                    } else if lacksPlaylist {
                        NoPlaylistTag()
                            .transition(.opacity)
                        Spacer(minLength: 7)
                    }
                    HStack(spacing: 7) {
                        // Only on the events still ahead, and so only in this
                        // row: the library is the one list the reader keeps
                        // because they mean to be there. Every other list on
                        // the app is somebody else's or somewhere else's, and
                        // counting down to a date nobody has kept would be the
                        // app deciding it mattered.
                        if let days = event.daysAway { DaysAway(days: days) }
                        RowChevron()
                    }
                }
                .frame(maxHeight: .infinity)
                .padding(.top, 2)
                .padding(.bottom, 4)
            }
            // The row is only as tappable as it is drawn: a title that fits on
            // one line leaves the gap between it and the badge column hittable
            // by nothing, which on an iPad is half the row. The panel behind it
            // is the row, so the whole rectangle opens the event.
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .marksEventBeside(event.id)
        .panel()
        .accessibilityHint("Opens the event")
    }
}

/// One event out of a performer's or a hall's listing — on either page and on
/// the screen behind its See All. The badge appears only where the reader has
/// recorded something; an untracked row has nothing to say there.
struct AppearanceRow: View {
    @Environment(EventStore.self) private var store
    /// Which clock the day and times are printed on — see ``TimeDisplay``.
    @AppStorage(TimeDisplay.storageKey) private var timeDisplay = TimeDisplay.venue

    let event: Event
    /// Whose listing this row is in, which decides the line under the title:
    /// see ``EventRowContent/caption``.
    let subject: ListingSubject
    let open: () -> Void

    /// The bill, for a hall's own listing. Eventernote prints one name per
    /// line; a row has one line, so they are run together on it.
    private var caption: Text? {
        guard case .venue = subject, !event.performers.isEmpty else { return nil }
        return Text(verbatim: event.performers.map(\.name).joined(separator: "・"))
    }

    var body: some View {
        Button(action: open) {
            EventRowContent(event: event, detail: event.shown(on: timeDisplay).timeDetail, caption: caption) {
                let status = store.status(for: event)
                HStack(spacing: 8) {
                    if status != .untracked { StatusBadge(status: status) }
                    RowChevron()
                }
            }
            .padding(.horizontal, 5)
            // The whole row, not just the words on it — see `LibraryRow`.
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        // A row inside its page's card rather than a card of its own, so
        // marked a little in from the card's edge.
        .marksEventBeside(event.id, cornerRadius: 20)
        .accessibilityHint("Opens the event")
    }
}

#Preview {
    List {
        LibraryRow(event: PreviewData.events[0], open: {})
            .listRowInsets(EdgeInsets(top: 5, leading: 16, bottom: 5, trailing: 16))
            .listRowBackground(Color.clear)
            .listRowSeparator(.hidden)
    }
    .listStyle(.plain)
    .scrollContentBackground(.hidden)
    .washBackground()
    .library(EventStore.preview)
}
