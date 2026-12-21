import SwiftUI

/// What had changed in an Updated date the reader has just read, on its sheet:
/// each change with what it was and what it is now, the bill's names whole.
/// The row it was read from printed only what is new, in
/// ``Color/changedListing``; this says what it replaced, and who left. See
/// ``EventStore/changesRead(in:)``.
///
/// Last, where the 概要 was rewritten since the sheet last showed it, a row
/// saying how much, which opens the rewrite line by line
/// (``SummaryEditsView``) — a 概要 runs to forty lines, too long to print
/// twice here. See ``EventStore/summaryEdits(in:)``.
struct ListingChangesCard: View {
    let changes: ListingChanges?
    var summary: SummaryEdits?
    /// The clock the sheet prints its times on.
    let clock: TimeDisplay

    var body: some View {
        VStack(alignment: .leading, spacing: 13) {
            CardHeader(title: "What Changed", caption: Text("Since you last looked"))

            VStack(alignment: .leading, spacing: 12) {
                if let changes { ListingChangeRows(changes: changes, clock: clock) }
                if let summary {
                    NavigationLink(value: summary) { SummaryEditsRow(summary: summary) }
                        .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 6)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(18)
        .panel(cornerRadius: 28)
        .padding(.horizontal, 18)
    }
}
