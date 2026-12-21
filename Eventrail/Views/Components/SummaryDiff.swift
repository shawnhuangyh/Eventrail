import SwiftUI

/// How a rewrite of the 概要 is laid out: one column of lines as a diff prints
/// them, or the two versions side by side.
enum SummaryDiffLayout: String, CaseIterable, Identifiable {
    case unified, split

    /// The `UserDefaults` key: the layout last picked is the one the next
    /// rewrite opens in.
    static let storageKey = "summaryDiffLayout"

    var id: Self { self }

    var label: LocalizedStringKey {
        switch self {
        case .unified: "Unified"
        case .split: "Split"
        }
    }
}

/// The 概要 of one version against another's, line by line: a line taken out
/// on red under a −, one put in on green under a +, its number in each version
/// in the gutter, and within a line rewritten rather than replaced, the
/// characters that changed marked deeper. Kept lines stand around each change
/// for its context; longer runs of them fold away behind a row that opens
/// them.
///
/// On the page the What Changed card opens (``SummaryEditsView``) and on Edit
/// History's (``SummaryVersionsView``), each putting its own bar over it. Its
/// display options go in that bar.
///
/// The page's own text, as Eventernote's members wrote it: no translation
/// here, which would rewrite every line and leave nothing to compare.
struct SummaryDiff: View {
    let edits: SummaryEdits

    @AppStorage(SummaryDiffLayout.storageKey) private var layout = SummaryDiffLayout.unified
    @AppStorage("summaryDiffLineNumbers") private var showsLineNumbers = true
    /// The folds the reader opened, by the first line each hides.
    @State private var unfolded: Set<Int> = []

    var body: some View {
        let stretches = edits.stretches()
        VStack(alignment: .leading, spacing: 14) {
            Picker("Layout", selection: $layout.animation(.snappy)) {
                ForEach(SummaryDiffLayout.allCases) { Text($0.label).tag($0) }
            }
            .pickerStyle(.segmented)
            .fixedSize()

            VStack(alignment: .leading, spacing: 0) {
                heading
                ForEach(stretches) { stretch in
                    switch stretch {
                    case .shown(let lines):
                        shown(lines)
                    case .folded(let lines):
                        if unfolded.contains(stretch.id) {
                            shown(lines)
                        } else {
                            fold(lines.count, id: stretch.id)
                        }
                    }
                }
            }
            .textSelection(.enabled)
            .clipShape(.rect(cornerRadius: 20, style: .continuous))
            .panel(cornerRadius: 20)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .toolbar {
            ToolbarItem(placement: .primaryAction) { options(folds: Self.folds(in: stretches)) }
        }
    }

    @ViewBuilder
    private func shown(_ lines: [SummaryEdits.Line]) -> some View {
        switch layout {
        case .unified:
            ForEach(lines) { UnifiedLine(line: $0, showsNumbers: showsLineNumbers) }
        case .split:
            ForEach(SummaryEdits.rows(of: lines)) { SplitRow(row: $0, showsNumbers: showsLineNumbers) }
        }
    }

    /// The site's own name for the field, and how long it was and is.
    private var heading: some View {
        HStack(spacing: 8) {
            Image(systemName: "doc")
                .accessibilityHidden(true)
            Text(verbatim: "概要")
                .frame(maxWidth: .infinity, alignment: .leading)
            Text("\(edits.oldCount) → ^[\(edits.newCount) line](inflect: true)")
                .monospacedDigit()
        }
        .scalingFont(size: 12, weight: .semibold)
        .foregroundStyle(.secondary)
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(Color.secondary.opacity(0.08))
        .overlay(alignment: .bottom) { hairline }
        .accessibilityElement(children: .combine)
    }

    /// A run of kept lines folded away, saying how many, opening them.
    private func fold(_ count: Int, id: Int) -> some View {
        Button {
            withAnimation(.snappy) { _ = unfolded.insert(id) }
        } label: {
            HStack(spacing: 8) {
                Image(systemName: "chevron.up.chevron.down")
                    .imageScale(.small)
                    .accessibilityHidden(true)
                Text("Show ^[\(count) unchanged line](inflect: true)")
            }
            .scalingFont(size: 12, weight: .semibold)
            .foregroundStyle(Color.brandTint)
            .frame(maxWidth: .infinity, minHeight: 34, alignment: .leading)
            .padding(.horizontal, 14)
            .background(Color.brandTint.opacity(0.07))
            .overlay(alignment: .top) { hairline }
            .overlay(alignment: .bottom) { hairline }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
    }

    private var hairline: some View {
        Rectangle()
            .fill(.quaternary)
            .frame(height: 0.5)
    }

    private static func folds(in stretches: [SummaryEdits.Stretch]) -> Set<Int> {
        Set(stretches.compactMap { stretch in
            if case .folded = stretch { stretch.id } else { nil }
        })
    }

    private func options(folds: Set<Int>) -> some View {
        Menu {
            Toggle("Show All Lines", systemImage: "arrow.up.and.down", isOn: Binding {
                folds.isSubset(of: unfolded)
            } set: { showsAll in
                withAnimation(.snappy) { unfolded = showsAll ? folds : [] }
            })
            .disabled(folds.isEmpty)
            Toggle("Line Numbers", systemImage: "list.number", isOn: $showsLineNumbers.animation(.snappy))
        } label: {
            Label("Display Options", systemImage: "slider.horizontal.3")
        }
    }
}

// MARK: - Lines

/// One line of the diff in one column: its number in each version and its
/// sign in the gutter, and the line on the colour of what happened to it.
private struct UnifiedLine: View {
    let line: SummaryEdits.Line
    let showsNumbers: Bool

    private static let numberWidth: CGFloat = 26

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 0) {
            if showsNumbers {
                Group {
                    LineNumber(number: line.oldNumber, kind: line.kind)
                    LineNumber(number: line.newNumber, kind: line.kind)
                }
                .frame(width: Self.numberWidth, alignment: .trailing)
            }
            Text(verbatim: line.kind.sign)
                .scalingFont(size: 13, weight: .bold, design: .monospaced)
                .foregroundStyle(line.kind.ink ?? .secondary)
                .frame(width: 18)
            Text(line.printed)
                .foregroundStyle(line.kind == .kept ? AnyShapeStyle(.secondary) : AnyShapeStyle(.primary))
                .lineSpacing(4)
                .frame(maxWidth: .infinity, alignment: .leading)
                .fixedSize(horizontal: false, vertical: true)
        }
        .scalingFont(size: 13)
        .padding(.vertical, 2.5)
        .padding(.leading, showsNumbers ? 0 : 4)
        .padding(.trailing, 12)
        // Down the whole of a line that wraps, not only beside its first.
        .background(alignment: .leading) {
            if showsNumbers {
                line.kind.gutter
                    .frame(width: Self.numberWidth * 2)
            }
        }
        .background(line.kind.fill)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(line.spoken)
    }
}

/// One row of the two versions side by side: the line as it was, and as it
/// became, with nothing on the side that does not have it.
private struct SplitRow: View {
    let row: SummaryEdits.Row
    let showsNumbers: Bool

    var body: some View {
        HStack(spacing: 0) {
            side(row.was, number: row.was?.oldNumber)
            Rectangle()
                .fill(.quaternary)
                .frame(width: 0.5)
            side(row.now, number: row.now?.newNumber)
        }
        // Both sides as tall as the taller, so its colour fills the row.
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label)
    }

    private func side(_ line: SummaryEdits.Line?, number: Int?) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 5) {
            if showsNumbers {
                LineNumber(number: number, kind: line?.kind ?? .kept)
                    .frame(width: 20, alignment: .trailing)
            }
            Text(line?.printed ?? AttributedString(" "))
                .foregroundStyle(line?.kind == .kept ? AnyShapeStyle(.secondary) : AnyShapeStyle(.primary))
                .lineSpacing(3)
                .frame(maxWidth: .infinity, alignment: .leading)
                .fixedSize(horizontal: false, vertical: true)
        }
        .scalingFont(size: 11.5)
        .padding(.vertical, 3)
        // Clear of the panel's round corners, under the last line's number.
        .padding(.leading, showsNumbers ? 3 : 8)
        .padding(.trailing, 6)
        .frame(maxHeight: .infinity, alignment: .top)
        .background(line?.kind.fill ?? Color.secondary.opacity(0.08))
    }

    private var label: Text {
        switch (row.was, row.now) {
        case let (was?, now?) where was.kind != .kept: Text("\(was.spoken), \(now.spoken)")
        case let (line?, _), let (nil, line?): line.spoken
        case (nil, nil): Text(verbatim: "")
        }
    }
}

/// A line's number in one of the two versions, blank in the one without it.
private struct LineNumber: View {
    let number: Int?
    let kind: SummaryEdits.Line.Kind

    var body: some View {
        // A space where there is none: an empty text has no baseline to stand
        // on, and hung below the line's, making its row taller.
        Text(verbatim: number.map(String.init) ?? " ")
            .scalingFont(size: 10.5, design: .monospaced)
            .foregroundStyle(kind.ink?.opacity(0.75) ?? Color(.tertiaryLabel))
            .lineLimit(1)
            .minimumScaleFactor(0.6)
            .padding(.trailing, 4)
    }
}

private extension SummaryEdits.Line.Kind {
    var sign: String {
        switch self {
        case .kept: " "
        case .removed: "−"
        case .added: "+"
        }
    }

    /// The sign's colour, and a paler number's. Nil on a kept line.
    var ink: Color? {
        switch self {
        case .kept: nil
        case .removed: .diffRemoved
        case .added: .diffAdded
        }
    }

    var fill: Color {
        switch self {
        case .kept: .clear
        case .removed: .red.opacity(0.1)
        case .added: .green.opacity(0.12)
        }
    }

    /// Laid over ``fill``.
    var gutter: Color {
        switch self {
        case .kept: .secondary.opacity(0.06)
        case .removed: .red.opacity(0.06)
        case .added: .green.opacity(0.08)
        }
    }

    /// Behind the characters that changed, over ``fill``.
    var mark: Color? {
        switch self {
        case .kept: nil
        case .removed: .red.opacity(0.24)
        case .added: .green.opacity(0.3)
        }
    }
}

private extension SummaryEdits.Line {
    /// The line, its changed characters on a deeper shade of its colour. A
    /// blank line keeps a line's height.
    var printed: AttributedString {
        guard !text.isEmpty else { return AttributedString(" ") }
        let characters = Array(text)
        var printed = AttributedString()
        var at = 0
        for range in marked {
            let range = range.clamped(to: at..<characters.count)
            guard !range.isEmpty else { continue }
            if range.lowerBound > at {
                printed += AttributedString(String(characters[at..<range.lowerBound]))
            }
            var changed = AttributedString(String(characters[range]))
            changed.backgroundColor = kind.mark
            printed += changed
            at = range.upperBound
        }
        if at < characters.count {
            printed += AttributedString(String(characters[at...]))
        }
        return printed
    }

    /// The line as VoiceOver reads it, which sees neither its sign nor its
    /// colour.
    var spoken: Text {
        switch kind {
        case .kept: Text(verbatim: text)
        case .removed: Text("Removed: \(text)")
        case .added: Text("Added: \(text)")
        }
    }
}

// MARK: - Counts

/// How many lines a rewrite of the 概要 put in and took out — "+3 −1", as a
/// diff counts them — in the caller's font.
struct SummaryEditCounts: View {
    let summary: SummaryEdits

    var body: some View {
        HStack(spacing: 6) {
            if summary.added > 0 {
                Text(verbatim: "+\(summary.added)").foregroundStyle(Color.diffAdded)
            }
            if summary.removed > 0 {
                Text(verbatim: "−\(summary.removed)").foregroundStyle(Color.diffRemoved)
            }
        }
        .monospacedDigit()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("^[\(summary.added) line](inflect: true) added, ^[\(summary.removed) line](inflect: true) removed"))
    }
}
