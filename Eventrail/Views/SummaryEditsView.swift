import SwiftUI

/// The 概要 rewritten since the reader last had the event's sheet open, line by
/// line (``SummaryDiff``). Opened from the What Changed card
/// (``ListingChangesCard``).
///
/// Only the two: the one the sheet last showed and the one it shows now.
/// Between any other two, Edit History's own page (``SummaryVersionsView``).
struct SummaryEditsView: View {
    let edits: SummaryEdits

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                SummaryEditCounts(summary: edits)
                    .scalingFont(size: 13, weight: .semibold)
                    .padding(.horizontal, 6)
                SummaryDiff(edits: edits)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
        }
        .washBackground()
        .navigationTitle("Overview Changes")
        .navigationBarTitleDisplayMode(.inline)
        .navigationSubtitle(Text("Since you last looked"))
    }
}

#Preview {
    NavigationStack {
        if let edits = SummaryEdits(
            from: "【チケット】\n全席指定 9,900円\n\n【一般発売】\n2026年12月1日(火)10:00〜\n\n※未就学児入場不可",
            to: "【チケット】\n全席指定 11,000円\n注釈付き指定席 9,900円\n\n【一般発売】\n2026年12月1日(火)10:00〜\n\n※未就学児入場不可\n※車椅子席あり") {
            SummaryEditsView(edits: edits)
        }
    }
}
