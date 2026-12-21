import SwiftUI

/// The way onto an event's Edit History, from its sheet's ⋯ menu.
struct EditHistoryLink: Hashable {
    let event: Event
    /// The clock the sheet prints its times on, which the history keeps to.
    let clock: TimeDisplay
}

/// Every version of an event's page this device has read, newest first down a
/// rail, as a log prints commits: when Eventrail read it, and what it changed
/// from the version before it. The oldest is the first this device read, which
/// has nothing to have changed from, and says so.
///
/// A version is dated by the read that found it, not by the edit itself, which
/// Eventernote does not publish — see ``EditHistories``. The 概要 opens as a
/// diff between any two of them (``SummaryVersionsView``).
struct EditHistoryView: View {
    @Environment(EventStore.self) private var store

    let link: EditHistoryLink

    /// The diff open from one of the cards. Pushed here, not as a value on the
    /// stack's path: beside a list this page is itself pushed by its event's
    /// (``EventDetailView``), over whatever the path holds, and a value put on
    /// the path from it opened nothing.
    @State private var comparing: SummaryVersionsLink?

    var body: some View {
        // As it stands, so its hall's clock is the one the sheet is on.
        let event = store.event(id: link.event.id) ?? link.event
        let history = store.editHistory(of: event) ?? EditHistory()
        let entries = history.entries(of: event)
        ScrollView {
            LazyVStack(spacing: 0) {
                ForEach(entries) { entry in
                    Apart {
                        VersionRow(event: event, entry: entry, clock: link.clock,
                                   isLatest: entry.id == entries.first?.id,
                                   isFirst: entry.id == entries.last?.id) { comparing = $0 }
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 24)
        }
        .washBackground()
        .navigationTitle("Edit History")
        .navigationBarTitleDisplayMode(.inline)
        .navigationSubtitle(subtitle(of: history))
        .navigationDestination(item: $comparing) { SummaryVersionsView(link: $0) }
    }

    private func subtitle(of history: EditHistory) -> Text {
        guard let first = history.versions.first else { return Text(verbatim: "") }
        return Text("^[\(history.versions.count) version](inflect: true) since \(VersionText.day(first.readAt))")
    }
}

/// One version: its node on the rail, and beside it a card of when it was read
/// and what it changed.
private struct VersionRow: View {
    let event: Event
    let entry: EditHistory.Entry
    let clock: TimeDisplay
    let isLatest: Bool
    let isFirst: Bool
    /// Opens the 概要 of the version before it against its own.
    let compare: (SummaryVersionsLink) -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            rail
            card
        }
    }

    /// The node level with the card's first line, and the rail running through
    /// it to the versions either side.
    private var rail: some View {
        VStack(spacing: 3) {
            line(isLatest ? .clear : Self.railColor)
                .frame(height: 19)
            Circle()
                .fill(isLatest ? Color.changedListing : Color(.systemBackground))
                .strokeBorder(ring, lineWidth: 3)
                .frame(width: 14, height: 14)
            line(isFirst ? .clear : Self.railColor)
        }
        .frame(width: 22)
        .accessibilityHidden(true)
    }

    private static let railColor = Color.secondary.opacity(0.35)

    private var ring: Color {
        if isLatest { return .changedListing.opacity(0.35) }
        return isFirst ? Self.railColor : .changedListing
    }

    private func line(_ color: Color) -> some View {
        color.frame(width: 2)
    }

    private var card: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(verbatim: VersionText.moment(entry.version.readAt, weekday: true))
                    .scalingFont(size: 15, weight: .bold)
                    .monospacedDigit()
                    .frame(maxWidth: .infinity, alignment: .leading)
                if isLatest, !isFirst { latestBadge }
                (isFirst ? Text("First read") : Text("^[\(entry.count) change](inflect: true)"))
                    .scalingFont(size: 12, weight: .medium)
                    .foregroundStyle(.secondary)
            }
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)

            if let changes = entry.changes {
                ListingChangeRows(changes: changes, clock: clock)
            }
            if let summary = entry.summary, let previous = entry.previous {
                Button {
                    compare(SummaryVersionsLink(event: event, from: previous.id, to: entry.version.id))
                } label: {
                    SummaryEditsRow(summary: summary)
                }
                .buttonStyle(.plain)
            }
            if isFirst {
                LabelledChange("Listing") {
                    Text("First read on this device. Earlier edits weren't seen.")
                        .scalingFont(size: 14)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
        .panel(cornerRadius: 24)
        .padding(.top, 10)
        .padding(.bottom, 4)
    }

    private var latestBadge: some View {
        Text("Latest")
            .textCase(.uppercase)
            .kerning(0.3)
            .scalingFont(size: 10.5, weight: .bold)
            .foregroundStyle(Color.changedListing)
            .padding(.horizontal, 7)
            .padding(.vertical, 2)
            .background(Color.changedListing.opacity(0.12), in: .rect(cornerRadius: 6, style: .continuous))
            .fixedSize()
    }
}

/// When a version was read, as Edit History prints it: on the reader's own
/// clock, whichever the event's times are on, since the reading was theirs.
enum VersionText {
    /// "Oct 12", with the year only where it is not this one.
    static func day(_ date: Date) -> String {
        LotteryText.short(CalendarDay(date))
    }

    /// "Nov 26 · 09:12", or with the day of the week "Thu, Nov 26 · 09:12".
    static func moment(_ date: Date, weekday: Bool = false) -> String {
        var day = Date.FormatStyle.gregorian().month(.abbreviated).day()
        if weekday { day = day.weekday(.abbreviated) }
        if !Calendar.gregorian().isDate(date, equalTo: .now, toGranularity: .year) { day = day.year() }
        return "\(date.formatted(day)) · \(date.formatted(date: .omitted, time: .shortened))"
    }
}

#if DEBUG
#Preview {
    NavigationStack {
        EditHistoryView(link: EditHistoryLink(event: PreviewData.events[0], clock: .venue))
            .venueDestination()
    }
    .library(EventStore.previewWithEdits)
}
#endif
