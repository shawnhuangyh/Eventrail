import SwiftUI

/// The 概要 rewritten since the reader last had the event's sheet open, line by
/// line as a diff prints it: a line taken out on red under a −, one put in on
/// green under a +, and within a line rewritten rather than replaced, the
/// characters that changed marked deeper. Kept lines stand around each change
/// for its context; longer runs of them fold away behind a row that opens
/// them. Opened from the What Changed card (``ListingChangesCard``).
///
/// The page's own text, as Eventernote's members wrote it: no translation
/// here, which would rewrite every line and leave nothing to compare.
struct SummaryEditsView: View {
    let edits: SummaryEdits

    /// The folds the reader opened, by the first line each hides.
    @State private var unfolded: Set<Int> = []

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                SummaryEditCounts(summary: edits)
                    .scalingFont(size: 13, weight: .semibold)
                    .padding(.horizontal, 6)

                VStack(alignment: .leading, spacing: 0) {
                    ForEach(edits.stretches()) { stretch in
                        switch stretch {
                        case .shown(let lines):
                            ForEach(lines) { SummaryEditLine(line: $0) }
                        case .folded(let lines):
                            if unfolded.contains(stretch.id) {
                                ForEach(lines) { SummaryEditLine(line: $0) }
                            } else {
                                fold(lines.count, id: stretch.id)
                            }
                        }
                    }
                }
                .padding(.vertical, 8)
                .textSelection(.enabled)
                .clipShape(.rect(cornerRadius: 22, style: .continuous))
                .panel(cornerRadius: 22)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
        }
        .washBackground()
        .navigationTitle("Overview Changes")
        .navigationBarTitleDisplayMode(.inline)
        .navigationSubtitle(Text("Since you last looked"))
    }

    /// A run of kept lines folded away, saying how many, opening them.
    private func fold(_ count: Int, id: Int) -> some View {
        Button {
            withAnimation(.snappy) { _ = unfolded.insert(id) }
        } label: {
            HStack(spacing: 7) {
                Image(systemName: "arrow.up.and.down")
                    .imageScale(.small)
                    .accessibilityHidden(true)
                Text("^[\(count) unchanged line](inflect: true)")
            }
            .scalingFont(size: 12, weight: .medium)
            .foregroundStyle(Color.brandTint)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 14)
            .padding(.vertical, 7)
            .background(Color.secondary.opacity(0.08))
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
    }
}

/// One line of the diff: its sign in the gutter, and the line on the colour
/// of what happened to it.
private struct SummaryEditLine: View {
    let line: SummaryEdits.Line

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(verbatim: sign)
                .monospaced()
                .fontWeight(.semibold)
                .foregroundStyle(tint ?? .secondary)
                .frame(width: 10)
            Text(text)
                .foregroundStyle(line.kind == .kept ? AnyShapeStyle(.secondary) : AnyShapeStyle(.primary))
                .lineSpacing(2)
                .frame(maxWidth: .infinity, alignment: .leading)
                .fixedSize(horizontal: false, vertical: true)
        }
        .scalingFont(size: 13.5)
        .padding(.horizontal, 14)
        .padding(.vertical, 3)
        .background(tint?.opacity(0.12) ?? .clear)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label)
    }

    private var sign: String {
        switch line.kind {
        case .kept: " "
        case .removed: "−"
        case .added: "+"
        }
    }

    private var tint: Color? {
        switch line.kind {
        case .kept: nil
        case .removed: .red
        case .added: .green
        }
    }

    private var label: Text {
        switch line.kind {
        case .kept: Text(verbatim: line.text)
        case .removed: Text("Removed: \(line.text)")
        case .added: Text("Added: \(line.text)")
        }
    }

    /// The line, its changed characters on a deeper shade of its colour. A
    /// blank line keeps a line's height.
    private var text: AttributedString {
        guard !line.text.isEmpty else { return AttributedString(" ") }
        let characters = Array(line.text)
        var text = AttributedString()
        var at = 0
        for range in line.marked {
            let range = range.clamped(to: at..<characters.count)
            guard !range.isEmpty else { continue }
            if range.lowerBound > at {
                text += AttributedString(String(characters[at..<range.lowerBound]))
            }
            var marked = AttributedString(String(characters[range]))
            marked.backgroundColor = tint?.opacity(0.3)
            text += marked
            at = range.upperBound
        }
        if at < characters.count {
            text += AttributedString(String(characters[at...]))
        }
        return text
    }
}

/// How many lines a rewrite of the 概要 put in and took out — "+3 −1", as a
/// diff counts them — in the caller's font.
struct SummaryEditCounts: View {
    let summary: SummaryEdits

    var body: some View {
        HStack(spacing: 6) {
            if summary.added > 0 {
                Text(verbatim: "+\(summary.added)").foregroundStyle(.green)
            }
            if summary.removed > 0 {
                Text(verbatim: "−\(summary.removed)").foregroundStyle(.red)
            }
        }
        .monospacedDigit()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("^[\(summary.added) line](inflect: true) added, ^[\(summary.removed) line](inflect: true) removed"))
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
