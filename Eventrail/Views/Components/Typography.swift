import SwiftUI

// **Words are never fainter than `.secondary`.** `.tertiary` is about a third
// of the text colour, too little to read a line of small type by, and is for
// what is not read: chevrons, symbols, a field's placeholder. Nor is `.secondary` set inside something already
// `.secondary`, which dims it twice: inside, name the colour
// (`Color.secondary`) or say nothing.
//
// **White is never written on `brandTint`, `trackAttended` or `trackTicket`.**
// They are for words, symbols and washes, and lighten in dark mode: white on
// them is about 2:1 there, half of what a button's name needs. What is filled
// behind white — a button, a chip picked, a badge, a system button's `.tint` —
// is filled in `solidTint`, `solidWon` or `solidTicket`.

extension View {
    /// The system font at the design's `size`, grown and shrunk with the
    /// reader's text size (Settings › Display & Brightness › Text Size) the
    /// way the text style nearest that size is — for what is read rather than
    /// tapped or glanced at: a list's rows, an event's page, Ticket Details
    /// and Settings, on Shawn's word (October 2026).
    ///
    /// Everything else keeps the design's point sizes — the Passport, the
    /// ticket stub (a picture), the capsules, chips and tiles, the Live
    /// Activity, the widgets and the watch — and the whole app stops growing
    /// at xxxLarge (``RootView``), the largest size short of the accessibility
    /// sizes, where rows laid out side by side would have to stack.
    func scalingFont(size: CGFloat, weight: Font.Weight = .regular, design: Font.Design = .default) -> some View {
        modifier(ScalingFont(size: size, weight: weight, design: design))
    }
}

private struct ScalingFont: ViewModifier {
    @ScaledMetric private var size: CGFloat
    let weight: Font.Weight
    let design: Font.Design

    init(size: CGFloat, weight: Font.Weight, design: Font.Design) {
        _size = ScaledMetric(wrappedValue: size, relativeTo: Self.style(nearest: size))
        self.weight = weight
        self.design = design
    }

    func body(content: Content) -> some View {
        content.font(.system(size: size, weight: weight, design: design))
    }

    /// The text style whose default size is nearest `size`, whose growth the
    /// font follows: a caption grows less than the body does.
    private static func style(nearest size: CGFloat) -> Font.TextStyle {
        switch size {
        case ..<11.5: .caption2
        case ..<12.5: .caption
        case ..<14: .footnote
        case ..<15.5: .subheadline
        case ..<16.5: .callout
        case ..<18.5: .body
        case ..<21: .title3
        case ..<25: .title2
        case ..<31: .title
        default: .largeTitle
        }
    }
}

/// The small uppercase label that stands over a group of cards, or over a list
/// of results.
///
/// Four screens wrote this out by hand — Settings over each of its four
/// headings, the Following filter over When and Where, Search over its result
/// count, and the account finder over Match — in four copies that happened to
/// agree down to the kerning. One of them drifting was only ever a matter of
/// which screen was edited next.
///
/// The horizontal inset belongs to the label rather than to the caller: it is
/// what lines the word up with the text inside the card beneath it, and that
/// relationship is the same wherever the label is used.
struct SectionLabel: View {
    let text: Text

    init(label: LocalizedStringKey) {
        text = Text(label)
    }

    /// A label worked out rather than written — a place, named as
    /// ``PlaceNames`` names it.
    init(text: Text) {
        self.text = text
    }

    var body: some View {
        text
            .kerning(0.35)
            .scalingFont(size: 11.5, weight: .semibold)
            .textCase(.uppercase)
            .foregroundStyle(.secondary)
            .padding(.horizontal, 6)
    }
}

/// The title a screen opens on, with the line under it saying what the screen
/// is for.
///
/// Shared by the welcome's steps and by the account sheet, which are the two
/// places in the app that introduce something rather than list it.
struct ScreenHeading: View {
    let title: LocalizedStringKey
    let detail: LocalizedStringKey

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .kerning(-0.84)
                .scalingFont(size: 28, weight: .bold)
            Text(detail)
                .scalingFont(size: 13.5)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 6)
    }
}

/// The line across the top of a card: what the card holds, how much of it there
/// is, and whatever way there is into the rest.
///
/// Five cards drew this themselves — the two on the Me tab, both halves of a
/// performer's listing, the same-bill card, and an event's billing — each with
/// its own idea of how a count sits beside a title. The padding is still the
/// caller's, because it belongs to the card rather than to the line.
struct CardHeader<Trailing: View>: View {
    let title: LocalizedStringKey
    /// Shown small and dimmed after the title. Nil where there is nothing to
    /// count, or nothing worth counting yet — a heading that said "12" beside a
    /// listing still paging in would be counting the reading rather than the
    /// thing.
    var count: Int?
    /// A second line under the title, for a card that has to qualify what it is
    /// showing rather than count it.
    var caption: Text?
    /// A See All, usually. Empty where the card is the whole of it.
    @ViewBuilder var trailing: Trailing

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(title)
                    .scalingFont(size: 17, weight: .bold)
                if let count {
                    Text(count.formatted())
                        .monospacedDigit()
                        .scalingFont(size: 12, weight: .medium)
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 8)
                trailing
            }
            if let caption {
                caption
                    .monospacedDigit()
                    .scalingFont(size: 11.5)
                    .foregroundStyle(.secondary)
            }
        }
    }
}

extension View {
    /// The line under a screen's large title. Set off from it and a size over
    /// the system's own, which stands against the title's foot; once the title
    /// is in the bar, the system's.
    func largeSubtitle(_ subtitle: Text) -> some View {
        navigationSubtitle(subtitle)
            .toolbar {
                ToolbarItem(placement: .largeSubtitle) {
                    subtitle
                        .font(.system(size: 15))
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .padding(.top, 4)
                        // The bar gives it the whole width and sets it in the
                        // middle of that.
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
    }
}

extension CardHeader where Trailing == EmptyView {
    /// A card whose whole contents are on screen, so there is nowhere to send
    /// the reader.
    init(title: LocalizedStringKey, count: Int? = nil, caption: Text? = nil) {
        self.init(title: title, count: count, caption: caption) { EmptyView() }
    }
}

/// The way into the whole of a list a card only samples.
///
/// The label rather than the link, because the two screens that show one reach
/// their destinations differently: the Me tab pushes a value onto its stack and
/// a performer's listing hands its already-read feed to the screen behind the
/// arrow. What the reader sees is the same either way, which is the part that
/// belongs here.
///
/// It sits on the words' baseline, so a header lines "See All" up with its
/// title. Centred on the words as it used to be, the label took its baseline
/// from the smaller chevron instead, and the words sat a point below the
/// title beside them.
struct SeeAllLabel: View {
    var title: LocalizedStringKey = "See All"
    private static let font = UIFont.systemFont(ofSize: 13, weight: .semibold)

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 2) {
            Text(title)
                .font(Font(Self.font))
            Image(systemName: "chevron.right")
                .font(.system(size: 10, weight: .semibold))
                .centredOnLine(of: Self.font)
        }
        .foregroundStyle(Color.brandTint)
        .widerTapArea()
    }
}

extension View {
    /// The area round a line of small words that takes a tap for them: the
    /// words alone are about fifteen points tall, a third of what a finger
    /// needs. Takes no room in the layout.
    func widerTapArea() -> some View {
        contentShape(.interaction, Rectangle().inset(by: -14))
    }

    /// Beside words set in `font`, in a row lined up by their baseline: an
    /// icon, a spinner or a badge, centred on the words' line as it would be
    /// if the two were centred on each other.
    ///
    /// Centred on each other outright, a row takes the topmost baseline of
    /// what is in it, and a smaller icon's sits higher than the words' — so
    /// the words of a label made that way sit a point low beside a title.
    /// This puts the icon's middle where the words' line has its middle,
    /// measured from their baseline, and leaves the baseline to the words.
    func centredOnLine(of font: UIFont) -> some View {
        alignmentGuide(.firstTextBaseline) {
            $0[VerticalAlignment.center] + (font.ascender + font.descender) / 2
        }
    }
}

/// The small print at the bottom of a screen.
///
/// Under a page read from Eventernote — an event's sheet, a performer's page,
/// a hall's, the site's directories — it says when that page was read:
/// "Updated 2 hours ago." Here rather than under Refresh in the page's menu,
/// where it could be read only by opening the menu. Where the page is
/// Eventernote's, that is all it says: that the facts are read from its
/// public pages and never written back is About's to say, once, rather than
/// every page's.
///
/// A sentence after it only where the screen has something of its own to
/// add — who last edited an event's page, the credits About owes. It takes a
/// `Text` rather than a key because an event's says two different things
/// depending on whether an import is still running.
///
/// The padding stays with each screen — a footnote under a run of cards is
/// inset to the cards, one under a full-width list to the text — but nothing
/// else about it should differ, and this is what stops it.
struct Footnote: View {
    let text: Text?
    /// When the page under this was read from Eventernote; nil where it is
    /// not such a page, or has not been read yet.
    let updated: Date?

    init(_ text: Text? = nil, updated: Date? = nil) {
        self.text = text
        self.updated = updated
    }

    var body: some View {
        if let updated {
            // Redrawn by the minute, so a page left open does not go on
            // saying "just now".
            TimelineView(.everyMinute) { _ in
                if let text {
                    styled(Text("sentences.joined \(Self.updated(updated)) \(text)",
                                comment: "Two sentences side by side, a full stop ending the first."))
                } else {
                    styled(Self.updated(updated))
                }
            }
        } else if let text {
            styled(text)
        }
    }

    private func styled(_ text: Text) -> some View {
        text
            .scalingFont(size: 11)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// "Updated 2 hours ago.", or "Updated just now." inside the first minute,
    /// where the relative style would count the seconds.
    private static func updated(_ readAt: Date) -> Text {
        let readAt = min(readAt, .now)
        guard Date.now.timeIntervalSince(readAt) >= 60 else { return Text("Updated just now.") }
        return Text("Updated \(readAt.formatted(.relative(presentation: .named))).")
    }
}

/// `text` with the web addresses written in it made tappable
/// (``Swift/String/linkingURLs``).
///
/// A view of its own so a long 概要 is read once: worked out in the sheet's
/// body, it was read again each time anything else on the sheet moved.
struct LinkedText: View {
    private let text: String

    init(_ text: String) { self.text = text }

    var body: some View { Text(text.linkingURLs) }
}

nonisolated extension String {
    private static let linkDetector = try? NSDataDetector(
        types: NSTextCheckingResult.CheckingType.link.rawValue)

    /// This text with the web addresses written in it made tappable.
    ///
    /// Eventernote's members write an event's 概要 as plain text, and a ticket
    /// link in the middle of it is printed as the address itself. A `Text` does
    /// nothing with those, so they are detected and marked up here — which is
    /// the difference between a reader tapping through to the ticket agency and
    /// copying forty characters out by hand.
    ///
    /// Built by splicing the runs together rather than by attributing ranges in
    /// place: the two index spaces are not the same, and this one cannot put a
    /// link on the wrong words.
    var linkingURLs: AttributedString {
        guard let detector = Self.linkDetector else { return AttributedString(self) }

        var attributed = AttributedString()
        var plain = startIndex
        for match in detector.matches(in: self, range: NSRange(startIndex..., in: self)) {
            guard let url = match.url, let found = Range(match.range, in: self) else { continue }
            attributed += AttributedString(self[plain ..< found.lowerBound])
            var link = AttributedString(self[found])
            link.link = url
            attributed += link
            plain = found.upperBound
        }
        return attributed + AttributedString(self[plain...])
    }
}
