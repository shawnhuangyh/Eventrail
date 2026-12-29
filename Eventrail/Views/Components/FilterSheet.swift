import SwiftUI

/// The one sheet a list's filter is picked in — Following's, My Events',
/// Search's and the site's lists' alike — opened from the filter among the
/// list's buttons at the top trailing corner (``FilterButton``) or from any of
/// the tokens under its title (``FilterTokens``).
///
/// Each list hands in the sections it can be narrowed by, in the design's
/// order: Events — Upcoming or Past (``UpcomingPastSection``) — Date
/// (``DateFilterSection``), Location (``AreaFilterSection``), Performers, and
/// the order (``SortSection``) where the list has one — each headed by what
/// it picks, never When, Where or Who (Shawn). Every count in a section is
/// counted over the list as the rest of the filter leaves it, so a choice says
/// what it would leave before it is made.
///
/// Written as answered: a tap narrows the list behind at once, and the
/// subtitle says how much of it that leaves as it goes ("Following · 12 of
/// 38 events"). So the checkmark at the top trailing corner only closes
/// (Shawn: no button at the foot), with no X beside it, which would read as
/// a way to take the choices back when nothing here keeps them to take back;
/// Reset stands where the X stood, letting every part of the filter go and
/// leaving the order as it was.
struct FilterSheet<Content: View>: View {
    @Environment(\.dismiss) private var dismiss

    /// What is being narrowed, under the title: "Following".
    let scope: Text
    /// How many events the list shows as the filter stands, out of how many
    /// it holds. Nil where the list is read from the site a page at a time,
    /// and nothing here knows its whole.
    var counts: (shown: Int, total: Int)?
    /// Whether the filter holds nothing back, so Reset has nothing to do.
    let isPristine: Bool
    let reset: () -> Void
    @ViewBuilder var content: Content

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    content
                }
                .padding(.horizontal, 16)
                .padding(.top, 8)
                .padding(.bottom, 24)
            }
            .washBackground()
            .navigationTitle("Filter")
            .navigationSubtitle(subtitle)
            .navigationBarTitleDisplayMode(.inline)
            .padNavigationBarOnMac()
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Reset") {
                        withAnimation(.snappy) { reset() }
                    }
                    .disabled(isPristine)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done", systemImage: "checkmark") { dismiss() }
                        .tint(.solidTint)
                        .keyboardShortcut(.cancelAction)
                }
            }
        }
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
        .opensFromOutside()
    }

    /// What is narrowed and, where it is known, how much of it the filter
    /// leaves — the whole while it leaves everything.
    private var subtitle: Text {
        guard let counts else { return scope }
        let events = Text("^[\(counts.total) event](inflect: true)")
        return counts.shown == counts.total
            ? Text("\(scope) · \(events)")
            : Text("\(scope) · \(Text("\(counts.shown) of \(events)"))")
    }
}

/// One part of the filter sheet: its name over it, and beside the name what
/// it is set to, in the tint.
struct FilterSection<Content: View>: View {
    let title: LocalizedStringKey
    var summary: Text?
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                SectionLabel(label: title)
                Spacer(minLength: 0)
                if let summary {
                    summary
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(Color.brandTint)
                        .lineLimit(1)
                        .padding(.trailing, 6)
                }
            }
            content
        }
    }
}

/// One choice of a kind the reader picks among — a span of days, a performer:
/// the name and how many events it leaves, filled in the tint while it is the
/// choice.
struct FilterChip: View {
    let label: Text
    /// Nil where nothing here knows it — a search, read a page at a time.
    var count: Int?
    let isOn: Bool
    let choose: () -> Void

    var body: some View {
        Button {
            withAnimation(.snappy) { choose() }
        } label: {
            // The count on the name's baseline, as a count beside a name is
            // everywhere else.
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                label
                    .font(.system(size: 14, weight: .semibold))
                    .lineLimit(1)
                if let count {
                    Text(count, format: .number)
                        .font(.system(size: 11.5, weight: .semibold))
                        .monospacedDigit()
                        .opacity(0.7)
                }
            }
            .foregroundStyle(isOn ? AnyShapeStyle(Color.white) : AnyShapeStyle(.primary))
            .padding(.horizontal, 13)
            .padding(.vertical, 8)
            .background {
                if isOn { Capsule().fill(Color.solidTint) }
            }
            .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .modifier(ChipRim(isOn: isOn))
        .accessibilityLabel(count.map { Text("\(label), ^[\($0) event](inflect: true)") } ?? label)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

/// A chip that is not the choice stands as a pill drawn as a card is; the
/// choice is the tint alone.
private struct ChipRim: ViewModifier {
    let isOn: Bool

    func body(content: Content) -> some View {
        if isOn { content } else { content.capsulePanel() }
    }
}

/// Whether the events a list of the site's are held to are still ahead —
/// Search's and the newest events' alike: all of them, the ones ahead, or the
/// ones gone. A choice of its own beside the days (``DateFilterSection``).
struct UpcomingPastSection: View {
    @Binding var when: SearchFilter.When

    var body: some View {
        FilterSection(title: "Events") {
            Picker("Events", selection: $when.animation(.snappy)) {
                ForEach(SearchFilter.When.allCases, id: \.self) { option in
                    Text(option.label).tag(option)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
        }
    }
}

/// The order a list runs in, last in the sheet: not a narrowing, so Reset
/// leaves it as it is.
struct SortSection<Value: Hashable>: View {
    @Binding var selection: Value
    let options: [Value]
    let label: (Value) -> LocalizedStringKey

    var body: some View {
        FilterSection(title: "Sort By") {
            Picker("Sort By", selection: $selection.animation(.snappy)) {
                ForEach(options, id: \.self) { option in
                    Text(label(option)).tag(option)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
        }
    }
}
