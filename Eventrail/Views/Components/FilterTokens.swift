import SwiftUI

/// The filter among a list's buttons at the top trailing corner, opening its
/// ``FilterSheet`` — one sheet, so one button, beside the others that change
/// what the list shows (Shawn), rather than a capsule over its foot.
///
/// Filled in the tint while anything is held back, as the unread envelope
/// beside it on Following fills. No count on a badge: the bar draws one red,
/// which beside the envelope read as unread dates. What the list is held to is
/// said under its title (``FilterTokens``).
struct FilterButton: View {
    /// "Filter & Sort" where the sheet orders the list too.
    var title: LocalizedStringKey = "Filter"
    /// How many parts of the filter hold anything back.
    let active: Int
    let open: () -> Void

    var body: some View {
        Button(title, systemImage: active > 0 ? "line.3.horizontal.decrease.circle.fill"
                                              : "line.3.horizontal.decrease.circle",
               action: open)
            .tint(active > 0 ? Color.brandTint : nil)
            .accessibilityValue(active > 0 ? Text("^[\(active) filter](inflect: true) on") : Text("Off"))
    }
}

/// One part of what a list is held to, as a token under its title.
struct FilterToken: Identifiable {
    let id: String
    let symbol: String
    let label: Text
    /// Lets this part of the filter go, leaving the rest.
    let remove: () -> Void
}

/// What a list is held to, under its title, each part a token: a tap on it
/// opens the sheet, its ✕ lets that part go. Clear All after them where there
/// are several, and after that anything else the list is put in order by that
/// is not its own (`note`: "Sorted by Performer").
///
/// So a short list is never a mystery, and nothing narrowing it is more than
/// a tap from gone.
struct FilterTokens: View {
    let tokens: [FilterToken]
    var note: Text?
    /// How far in from the edge the first token stands — the list's own
    /// margin, since the row scrolls to the screen's edge.
    var inset: CGFloat = 20
    let open: () -> Void
    let clearAll: () -> Void

    var body: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 8) {
                ForEach(tokens) { token in
                    tokenView(token)
                }
                if tokens.count > 1 {
                    Button {
                        withAnimation(.snappy) { clearAll() }
                    } label: {
                        Text("Clear All")
                            .font(.system(size: 13.5, weight: .semibold))
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 8)
                            .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                }
                if let note {
                    note
                        .font(.system(size: 13.5, weight: .medium))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 6)
                }
            }
            .padding(.horizontal, inset)
            .padding(.vertical, 2)
        }
        .scrollIndicators(.hidden)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Text("Filters"))
    }

    private func tokenView(_ token: FilterToken) -> some View {
        HStack(spacing: 0) {
            Button(action: open) {
                HStack(spacing: 6) {
                    Image(systemName: token.symbol)
                        .font(.system(size: 12, weight: .semibold))
                    token.label
                        .lineLimit(1)
                }
                .padding(.leading, 13)
                .padding(.trailing, 1)
                .padding(.vertical, 8)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)

            Button {
                withAnimation(.snappy) { token.remove() }
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 8, weight: .heavy))
                    .frame(width: 20, height: 20)
                    .background(Circle().fill(Color.brandTint.opacity(0.18)))
                    .padding(.leading, 6)
                    .padding(.trailing, 8)
                    // Taken from beyond the capsule as well: a tap that missed
                    // the cross opened the filter instead.
                    .padding(.vertical, 12)
                    .contentShape(.rect)
                    .padding(.vertical, -6)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text("Remove \(token.label)"))
        }
        .font(.system(size: 13.5, weight: .semibold))
        .foregroundStyle(Color.brandTint)
        .background(Capsule().fill(Color.brandTint.opacity(0.13)))
    }
}

/// One way out of a filter that leaves nothing — loosening one part of it,
/// or letting all of it go — and how many events that would bring back.
struct FilterLoosening: Identifiable {
    let id: String
    let symbol: String
    let title: Text
    /// Nil where nothing here knows it — a search, read a page at a time.
    let count: Int?
    let apply: () -> Void
}

/// What stands where a list's filter leaves nothing: that nothing has gone,
/// and a row for each way back to something, with what it brings back — the
/// part of the filter to widen or take away, then all of it.
struct FilterNoMatches: View {
    /// How many parts of the filter hold anything back.
    let active: Int
    let ways: [FilterLoosening]

    var body: some View {
        VStack(spacing: 0) {
            VStack(spacing: 6) {
                Image(systemName: "line.3.horizontal.decrease.circle")
                    .font(.system(size: 34, weight: .light))
                    .foregroundStyle(.tertiary)
                    .padding(.bottom, 2)
                title
                    .scalingFont(size: 17, weight: .bold)
                Text("Nothing has been removed. Loosen one filter to see events again:")
                    .scalingFont(size: 13)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity)
            .padding(.bottom, 16)

            // A way that would bring nothing back is no way back.
            ForEach(ways.filter { $0.count != 0 }) { way in
                Divider()
                Button {
                    withAnimation(.snappy) { way.apply() }
                } label: {
                    HStack(spacing: 12) {
                        Image(systemName: way.symbol)
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(Color.brandTint)
                            .frame(width: 30, height: 30)
                            .background(RoundedRectangle(cornerRadius: 9, style: .continuous)
                                .fill(Color.brandTint.opacity(0.12)))
                        way.title
                            .scalingFont(size: 15, weight: .semibold)
                            .foregroundStyle(Color.brandTint)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        if let count = way.count {
                            Text("^[\(count) event](inflect: true)")
                                .scalingFont(size: 13, weight: .semibold)
                                .monospacedDigit()
                                .foregroundStyle(.secondary)
                        }
                    }
                    .padding(.horizontal, 2)
                    .padding(.vertical, 13)
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 18)
        .padding(.top, 22)
        .padding(.bottom, 8)
        .panel(cornerRadius: 28)
    }

    private var title: Text {
        switch active {
        case ..<2: Text("No events match the filter")
        case 2: Text("No events match both filters")
        default: Text("No events match all three filters")
        }
    }
}

extension SearchFilter {
    /// Each part of the filter holding anything back, as a token whose ✕ lets
    /// that part of `filter` go — Search's and the site's lists' alike.
    func tokens(in places: PlaceNames, editing filter: Binding<SearchFilter>) -> [FilterToken] {
        var tokens: [FilterToken] = []
        if when != .any {
            tokens.append(FilterToken(id: "when", symbol: When.symbol, label: Text(when.label)) {
                filter.wrappedValue.when = .any
            })
        }
        if date.isNarrowing {
            tokens.append(FilterToken(id: "date", symbol: "calendar", label: date.summary) {
                filter.wrappedValue.date = .any
            })
        }
        if area.isNarrowing {
            tokens.append(FilterToken(id: "area", symbol: "map", label: area.summary(in: places)) {
                filter.wrappedValue.area = AreaFilter()
            })
        }
        return tokens
    }

    /// The ways back from a filter that leaves nothing of what was read: each
    /// part let go, then all of it. No counts — only the pages read are known.
    func loosenings(in places: PlaceNames, editing filter: Binding<SearchFilter>) -> [FilterLoosening] {
        var ways = tokens(in: places, editing: filter).map { token in
            FilterLoosening(id: token.id, symbol: token.symbol, title: Text("Remove \(token.label)"), count: nil,
                            apply: token.remove)
        }
        if ways.count > 1 {
            ways.append(FilterLoosening(id: "all", symbol: "xmark", title: Text("Clear All Filters"), count: nil) {
                filter.wrappedValue = SearchFilter()
            })
        }
        return ways
    }
}

extension SearchFilter.When {
    /// What stands beside Upcoming or Past, as a token.
    static let symbol = "clock.arrow.trianglehead.counterclockwise.rotate.90"
}
