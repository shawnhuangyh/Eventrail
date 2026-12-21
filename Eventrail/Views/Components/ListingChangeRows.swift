import SwiftUI

/// What an event's listing says differently, a line to a change: each with
/// what it was and what it is now, the bill's names whole. On the What Changed
/// card (``ListingChangesCard``) and under each version of Edit History
/// (``EditHistoryView``), which space the lines themselves.
struct ListingChangeRows: View {
    let changes: ListingChanges
    /// The clock the times are printed on.
    let clock: TimeDisplay

    var body: some View {
        ForEach(changes.changes, id: \.self) { change in
            row(change)
        }
    }

    @ViewBuilder
    private func row(_ change: ListingChanges.Change) -> some View {
        let (was, now) = changes.shown(on: clock)
        switch change {
        case .day:
            pair("Date", was: was.dayLine, now: now.dayLine)
        case .time(let stop):
            switch stop {
            case .doorsOpen: pair("Doors", was: was.doorsLine, now: now.doorsLine)
            case .startsAt: pair("Start", was: was.timeLine, now: now.timeLine)
            case .endsAt: pair("End", was: was.endsLine, now: now.endsLine)
            }
        case let .venue(old, new):
            pair("changes.venue", was: old, now: new)
        case let .performers(added, removed):
            if !added.isEmpty {
                LabelledChange("Performers Added") {
                    Text(verbatim: ListingChangesLine.list(added))
                        .scalingFont(size: 14, weight: .semibold)
                        .foregroundStyle(Color.changedListing)
                }
            }
            if !removed.isEmpty {
                LabelledChange("Performers Removed") {
                    Text(verbatim: ListingChangesLine.list(removed))
                        .strikethrough()
                        .scalingFont(size: 14)
                        .foregroundStyle(.secondary)
                }
            }
        case .billingOrder:
            LabelledChange("Performers") {
                Text("Billing order changed")
                    .scalingFont(size: 14, weight: .semibold)
            }
        case let .title(old, new):
            pair("Title", was: old, now: new)
        }
    }

    /// What it was, struck through, and what it is now: on one line where
    /// both fit, the one over the other where they do not — a title never
    /// does. A dash for a time not printed then, or no longer.
    private func pair(_ label: LocalizedStringKey, was: String?, now: String?) -> some View {
        let old = Text(verbatim: was ?? "—")
            .strikethrough(was != nil)
            .foregroundStyle(.secondary)
            .accessibilityLabel(Text("Was \(was ?? "—")"))
        let new = Text(verbatim: now ?? "—")
            .fontWeight(.semibold)
            .foregroundStyle(Color.changedListing)
            .accessibilityLabel(Text("Now \(now ?? "—")"))
        return LabelledChange(label) {
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .firstTextBaseline, spacing: 7) {
                    old
                    Image(systemName: "arrow.right")
                        .imageScale(.small)
                        .foregroundStyle(.tertiary)
                        .accessibilityHidden(true)
                    new
                }
                .fixedSize()
                VStack(alignment: .leading, spacing: 3) {
                    old
                    new
                }
            }
            .scalingFont(size: 14)
            .monospacedDigit()
        }
    }
}

/// The 概要 rewritten, as the last of those lines: how many of its lines went
/// in and came out, as a diff counts them. The label of whatever opens the
/// diff itself.
struct SummaryEditsRow: View {
    let summary: SummaryEdits

    var body: some View {
        HStack(alignment: .center, spacing: 8) {
            LabelledChange("Overview") {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text("Edited")
                        .scalingFont(size: 14, weight: .semibold)
                        .foregroundStyle(Color.changedListing)
                    SummaryEditCounts(summary: summary)
                        .scalingFont(size: 12.5, weight: .bold)
                }
            }
            Image(systemName: "chevron.right")
                .scalingFont(size: 12, weight: .semibold)
                .foregroundStyle(.tertiary)
                .accessibilityHidden(true)
        }
        .contentShape(.rect)
        .accessibilityHint("Shows what was rewritten")
    }
}

/// A line of what changed: what it is about, small over what it says.
struct LabelledChange<Value: View>: View {
    let label: LocalizedStringKey
    @ViewBuilder let value: Value

    init(_ label: LocalizedStringKey, @ViewBuilder value: () -> Value) {
        self.label = label
        self.value = value()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label)
                .scalingFont(size: 11.5, weight: .semibold)
                .foregroundStyle(.secondary)
            value
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}
