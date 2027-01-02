import SwiftUI

/// A flyer and one column of words — every event row there is.
///
/// From the top of the column: the day and the start, with how far off it is
/// at the end of that line; the title, across the row; where it is; and last
/// how it stands. Nothing stands beside the column but a button, where the row
/// has one.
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
    /// Whether the day says its year: not under a heading that has.
    var showsYear: Bool
    /// How many days off it is, at the end of the day's line. Only in the
    /// library, the one list the reader keeps because they mean to be there:
    /// counting down to a date nobody has kept would be the app deciding it
    /// mattered.
    var daysAway: Int?
    /// Why the reader has not looked at it yet, for the dot ahead of the day.
    /// Where the page changed after they did, what changed since is printed in
    /// ``Color/changedListing`` — the day, start, hall or title where it is one
    /// of them, and the rest in a line of its own (``ListingChangesLine``).
    /// Only as it is now: what it was is on the sheet.
    var unread: FollowingUnread?
    /// How it stands and what is wrong with its time, as the row's last line.
    var marks: Text?
    var flyerWidth: CGFloat
    /// The room round the row, where it is a card of its own.
    var margins: CGFloat
    /// What a tap on a row that is no button opens — Following's and Search's,
    /// which hold buttons of their own and open the event by a tap gesture.
    /// A gesture is nothing to VoiceOver or Voice Control, so the row's words
    /// are then one button for them, under the buttons beside it.
    var opens: (() -> Void)?
    /// Shown over the title where the row belongs to somebody rather than
    /// standing on its own — whose date this is, on the Following list. Empty
    /// everywhere the list is already about one thing.
    @ViewBuilder var billing: Billing
    @ViewBuilder var trailing: Trailing

    init(
        event: Event, detail: Text, caption: Text? = nil, showsYear: Bool = true, daysAway: Int? = nil,
        unread: FollowingUnread? = nil, marks: Text? = nil, flyerWidth: CGFloat = 58, margins: CGFloat = 12,
        opens: (() -> Void)? = nil,
        @ViewBuilder billing: () -> Billing = { EmptyView() },
        @ViewBuilder trailing: () -> Trailing = { EmptyView() }
    ) {
        self.event = event
        self.detail = detail
        self.caption = caption ?? Text(event.venue)
        self.showsYear = showsYear
        self.daysAway = daysAway
        self.unread = unread
        self.marks = marks
        self.flyerWidth = flyerWidth
        self.margins = margins
        self.opens = opens
        self.billing = billing()
        self.trailing = trailing()
    }

    private var changes: ListingChanges? { unread?.changes }

    var body: some View {
        // Centred, not top-aligned: the flyer is a fixed 5:7 block and the text
        // beside it is one line shorter whenever the title fits on one line, so
        // pinning both to the top left the row ragged along the bottom.
        HStack(alignment: .center, spacing: 13) {
            FlyerThumbnail(event: event, width: flyerWidth, cornerRadius: flyerWidth * 0.22)

            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    when.frame(maxWidth: .infinity, alignment: .leading)
                    if let daysAway { DaysAway(days: daysAway) }
                }
                billing
                Text(event.title)
                    .scalingFont(size: 15, weight: .semibold)
                    .foregroundStyle(style(changed: changes?.titleChanged, else: .primary))
                    // A third at the largest sizes, where two hold little
                    // more than the tour's name.
                    .titleLines(textSize >= .xxLarge ? 3 : 2)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                caption
                    .scalingFont(size: 12)
                    .foregroundStyle(style(changed: changes?.venueChanged, else: .secondary))
                    .lineLimit(1)
                if let changes { ListingChangesLine(changes: changes) }
                if let marks {
                    marks
                        .scalingFont(size: 12)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .modifier(OpensEvent(open: opens))

            trailing
        }
        .padding(margins)
    }

    /// The day and the start on one line while they fit, and the start under
    /// the day where they do not: at the largest text sizes the day broke in
    /// two beside it — "Thu, Apr" over "29, 2027".
    private var when: some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                if unread != nil { UnreadDot() }
                day
                start
                updated
            }
            VStack(alignment: .leading, spacing: 3) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    if unread != nil { UnreadDot() }
                    day
                    updated
                }
                start
            }
        }
    }

    private var day: some View {
        let shown = event.shown(on: timeDisplay)
        return Text(showsYear ? shown.dayLine : shown.dayLineWithoutYear)
            .scalingFont(size: 12.5, weight: .semibold)
            .foregroundStyle(style(changed: changes?.changed(.day), else: .primary))
            .lineLimit(1)
    }

    /// The start: a row prints no other time.
    private var start: some View {
        detail
            .scalingFont(size: 12.5, weight: .semibold)
            .foregroundStyle(style(changed: changes?.changed(.time(.startsAt)), else: .primary))
            .lineLimit(1)
    }

    /// That what is unread is news of a date already looked at: the dot alone
    /// says it has not been.
    @ViewBuilder private var updated: some View {
        if changes != nil {
            Text("UPDATED")
                .scalingFont(size: 11.5, weight: .semibold)
                .foregroundStyle(Color.brandTint)
                .lineLimit(1)
        }
    }

    /// ``Color/changedListing`` where the field changed, else its usual style.
    private func style(changed: Bool?, else usual: HierarchicalShapeStyle) -> AnyShapeStyle {
        changed == true ? AnyShapeStyle(Color.changedListing) : AnyShapeStyle(usual)
    }
}

extension Text {
    /// A row's marks run together on its last line, a wide space between one
    /// and the next, so the line breaks between two of them as it breaks
    /// between words. Nil for none.
    static func rowMarks(_ marks: [Text?]) -> Text? {
        let marks = marks.compactMap(\.self)
        guard let first = marks.first else { return nil }
        return marks.dropFirst().reduce(first) { Text("\($0)\(Text(verbatim: "\u{2003}"))\($1)") }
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
    /// Why the reader has not looked at this event yet, for the dot ahead of
    /// its day — nil where they have, and on every event already past.
    var unread: FollowingUnread? = nil
    /// Why it cannot be made beside another event the reader keeps that day,
    /// for its last line — see ``SameDay``. Nil where it can, as
    /// far as is known, and on every list but My Events' Upcoming.
    var clash: SameDay.Clash? = nil
    /// How many songs the reader first heard live at this event, as far as the
    /// set lists they keep say — nil where none, and on every list but My
    /// Events' Past. See ``FirstHeardReader``.
    var firsts: Int? = nil
    /// Whether to say no playlist is kept for it, where the reader went, so
    /// its songs are not counted (``EventStore/lacksPlaylist(_:)``).
    var lacksPlaylist = false
    /// Whether the event's status is on the row: not in a list of one status
    /// alone.
    var showsStatus = true
    /// Whether its day says its year: not under a heading that has.
    var showsYear = true
    let open: () -> Void

    /// Which way the event clashes with another of the day, in words: a
    /// triangle alone said something was wrong and not what. With which event
    /// is the sheet's to say.
    private var warning: Text? {
        let line: Text
        switch clash {
        case nil: return nil
        case .overlap:
            line = Text("Overlaps another event")
                .accessibilityLabel(Text("Overlaps another event that day"))
        default:
            line = Text("May not make it from another event")
                .accessibilityLabel(Text("Not enough time to get there from another event that day"))
        }
        return line.fontWeight(.semibold).foregroundStyle(.red)
    }

    /// What its songs say: how many were heard there for the first time, or
    /// that none are counted.
    private var songs: Text? {
        if let firsts {
            Text("\(Text(Image(systemName: "sparkles"))) \(Text("+\(firsts) new"))")
                .fontWeight(.semibold).foregroundStyle(.primary)
                .accessibilityLabel(Text("^[\(firsts) song](inflect: true) heard for the first time"))
        } else if lacksPlaylist {
            Text("No Playlist").foregroundStyle(.secondary)
                .accessibilityLabel(Text("No Apple Music playlist: its songs aren't counted"))
        } else {
            nil
        }
    }

    var body: some View {
        Button(action: open) {
            EventRowContent(event: event, detail: event.shown(on: timeDisplay).timeDetail,
                            showsYear: showsYear, daysAway: event.daysAway, unread: unread,
                            marks: .rowMarks([showsStatus ? store.status(for: event).rowText : nil, warning, songs]))
            // The row is only as tappable as it is drawn: a title that fits on
            // one line leaves the gap after it hittable by nothing, which on an
            // iPad is half the row. The panel behind it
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
/// the screen behind its See All. How it stands is said only where the reader
/// has recorded something; an untracked row has nothing to say there.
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
            let status = store.status(for: event)
            EventRowContent(event: event, detail: event.shown(on: timeDisplay).timeDetail, caption: caption,
                            marks: status == .untracked ? nil : status.rowText)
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
