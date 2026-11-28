import SwiftUI

/// What the filter sheets a list's capsule opens are built of —
/// ``AreaFilterSheet`` and ``DateFilterSheet`` alike: the frame, a choice
/// across the sheet's width, and a choice as a tile.
///
/// Written as answered: a tap narrows the list behind at once, and Done only
/// closes.
struct FilterSheetFrame<Content: View>: View {
    @Environment(\.dismiss) private var dismiss

    let title: LocalizedStringKey
    /// How much of the list the filter leaves, out of how much there is —
    /// "12 of 40 events" under the title. Nil where the list is read a page
    /// at a time from the site, and nothing here knows its whole.
    let counts: (matching: Int, total: Int)?
    /// Where the sheet stands on an iPhone, bound so a choice that needs the
    /// room — a calendar — can open it out.
    @Binding var detent: PresentationDetent
    @ViewBuilder var content: Content

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 9) {
                    content
                }
                .padding(.horizontal, 16)
                .padding(.top, 4)
                .padding(.bottom, 24)
            }
            .washBackground()
            .navigationTitle(title)
            .navigationSubtitle(ifAny: counts.map { Text("\($0.matching) of \(Text("^[\($0.total) event](inflect: true)"))") })
            .navigationBarTitleDisplayMode(.inline)
            .padNavigationBarOnMac()
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done", systemImage: "checkmark") { dismiss() }
                        .keyboardShortcut(.cancelAction)
                }
            }
        }
        .presentationDetents([.medium, .large], selection: $detent)
        .presentationDragIndicator(.visible)
        .opensFromOutside()
    }
}

/// A choice across a filter sheet's width rather than a tile — the one that
/// holds nothing back, and any that is not one of a kind (Not Placed, Custom
/// Range): the mark, the name and a line under it, and how many events it
/// leaves, where it leaves a number.
struct FilterChoiceRow: View {
    let isOn: Bool
    let title: Text
    var detail: Text?
    let count: Int?
    let choose: () -> Void

    var body: some View {
        Button {
            withAnimation(.snappy) { choose() }
        } label: {
            HStack(spacing: 12) {
                SelectionMark(isSelected: isOn)
                VStack(alignment: .leading, spacing: 3) {
                    title
                        .font(.system(size: 15, weight: .semibold))
                    if let detail {
                        detail
                            .font(.system(size: 11.5))
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                if let count {
                    Text(count, format: .number)
                        .font(.system(size: 12, weight: .semibold))
                        .monospacedDigit()
                        .foregroundStyle(.tertiary)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .panel(cornerRadius: 18)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

/// One of a kind of choice, as the Venues directory draws a prefecture: the
/// name over how many events it leaves, washed in the tint while it is
/// picked, and faint while it leaves none — still a choice, since a count can
/// climb as the list is read.
struct FilterChoiceTile: View {
    /// Spelled out, since a tile's name is a place or a span, not a key.
    let name: Text
    /// Nil where nothing here knows it — see ``FilterSheetFrame/counts``.
    let count: Int?
    let isOn: Bool
    let choose: () -> Void

    var body: some View {
        Button {
            withAnimation(.snappy) { choose() }
        } label: {
            VStack(spacing: 3) {
                name
                    .font(.system(size: 15, weight: .semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                if let count {
                    Text(count, format: .number)
                        .font(.system(size: 10.5, weight: .medium))
                        .monospacedDigit()
                        .foregroundStyle(isOn ? AnyShapeStyle(Color.brandTint) : AnyShapeStyle(.secondary))
                }
            }
            .foregroundStyle(isOn ? AnyShapeStyle(Color.brandTint)
                             : count == 0 ? AnyShapeStyle(.tertiary) : AnyShapeStyle(.primary))
            .frame(maxWidth: .infinity)
            .padding(.vertical, 10)
            .padding(.horizontal, 6)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .panel(cornerRadius: 16, tint: isOn ? Color.brandTint.opacity(0.14) : nil)
        .overlay {
            if isOn {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(Color.brandTint, lineWidth: 1.5)
            }
        }
        .accessibilityLabel(count.map { Text("\(name), ^[\($0) event](inflect: true)") } ?? name)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

private extension View {
    /// A subtitle where there is one, and none at all where there is not —
    /// an empty one still stands a line under the title.
    @ViewBuilder
    func navigationSubtitle(ifAny subtitle: Text?) -> some View {
        if let subtitle { navigationSubtitle(subtitle) } else { self }
    }
}
