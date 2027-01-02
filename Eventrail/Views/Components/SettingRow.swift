import SwiftUI

/// One row of a settings card: an icon in the gutter, a name, a line under it
/// where the name alone leaves something unsaid, and whatever the row puts on the right — a switch,
/// a spinner, a chevron.
///
/// Settings draws every row this way, and the welcome draws the same switches
/// the same way, because they *are* the same switches — a reader who turned
/// iCloud on in one should recognise the row in the other. One view rather
/// than a shape per row also means a toggle and a button that share a card
/// line up down to the pixel: the icons sit in a gutter of one width, which is
/// what keeps the titles on one left edge.
///
/// The padding is left to the caller (``SwiftUI/View/settingRowPadding()``),
/// because it belongs to whatever is tappable — the whole `Toggle` for a
/// switch, the label alone inside a `Button`.
struct SettingRowLabel<Trailing: View>: View {
    let symbol: String
    let title: LocalizedStringKey
    /// What the row covers, where its name can't say it all: which dates an
    /// alert is for, what a button takes away. Gives way to ``status``.
    var detail: LocalizedStringKey?
    /// Said only when there is something to say *now* — a failure, a refresh
    /// under way.
    var status: Text?
    var needsAttention = false
    var tint: Color = .secondary
    var titleTint: Color = .primary
    @ViewBuilder var trailing: Trailing
    /// The icons' column, as wide as they grow with the reader's text.
    @ScaledMetric(relativeTo: .footnote) private var iconColumn: CGFloat = 20

    init(_ symbol: String, _ title: LocalizedStringKey, detail: LocalizedStringKey? = nil, status: Text? = nil,
         needsAttention: Bool = false, tint: Color = .secondary, titleTint: Color = .primary,
         @ViewBuilder trailing: () -> Trailing = { EmptyView() }) {
        self.symbol = symbol
        self.title = title
        self.detail = detail
        self.status = status
        self.needsAttention = needsAttention
        self.tint = tint
        self.titleTint = titleTint
        self.trailing = trailing()
    }

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: symbol)
                .scalingFont(size: 14, weight: .semibold)
                .foregroundStyle(tint)
                .frame(width: iconColumn)
            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .scalingFont(size: 14, weight: .semibold)
                    .foregroundStyle(titleTint)
                    // On one line, a little smaller where the reader's text
                    // size leaves a control beside it too little room: wrapped,
                    // "Appearance" broke in the middle of the word.
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                if let status {
                    status
                        .scalingFont(size: 11.5)
                        .monospacedDigit()
                        .foregroundStyle(needsAttention ? Color.favorite : .secondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .transition(.opacity)
                } else if let detail {
                    Text(detail)
                        .scalingFont(size: 11.5)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            trailing
        }
        .frame(minHeight: 28)
    }
}

/// A heading and the one card under it. Rows that share a card share a
/// question.
struct SettingSection<Rows: View>: View {
    let title: LocalizedStringKey
    @ViewBuilder let rows: Rows

    init(_ title: LocalizedStringKey, @ViewBuilder rows: () -> Rows) {
        self.title = title
        self.rows = rows()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionLabel(label: title)
                .padding(.top, 14)
            VStack(spacing: 0) { rows }
                .panel()
        }
    }
}

/// A row that pushes a screen of its own, a chevron at its end and whatever
/// `trailing` puts before it.
struct SettingLink<Destination: View, Trailing: View>: View {
    let symbol: String
    let title: LocalizedStringKey
    /// Said only where the screen behind needs the reader — see
    /// ``SettingRowLabel/status``.
    var status: Text?
    @ViewBuilder let destination: () -> Destination
    @ViewBuilder let trailing: Trailing

    init(_ symbol: String, _ title: LocalizedStringKey, status: Text? = nil,
         @ViewBuilder destination: @escaping () -> Destination,
         @ViewBuilder trailing: () -> Trailing = { EmptyView() }) {
        self.symbol = symbol
        self.title = title
        self.status = status
        self.destination = destination
        self.trailing = trailing()
    }

    var body: some View {
        NavigationLink(destination: destination) {
            SettingRowLabel(symbol, title, status: status, needsAttention: true) {
                trailing
                SettingRowChevron()
            }
            .settingRowPadding()
        }
        .buttonStyle(.plain)
    }
}

/// The way to the system's own switch, under a row's refusal.
struct OpenSettingsLink: View {
    let destination: URL

    var body: some View {
        Link("Open Settings", destination: destination)
            .scalingFont(size: 12.5, weight: .semibold)
            .foregroundStyle(Color.brandTint)
            .buttonStyle(.plain)
    }
}

/// The hairline between two rows of one settings card, inset past the icon
/// gutter so it starts under the text rather than cutting the icons off.
///
/// A sibling in the stack rather than something laid over the row beneath it:
/// an overlay renders at the mercy of whatever the row is made of, and went
/// missing over the one row in Settings built from a `ShareLink`.
struct SettingRowDivider: View {
    /// ``SettingRowLabel``'s column of icons.
    @ScaledMetric(relativeTo: .footnote) private var iconColumn: CGFloat = 20

    var body: some View {
        Divider().padding(.leading, 28 + iconColumn)
    }
}

/// The current answer on the right of a row — a language, an appearance, a
/// version number — and the sign after it saying what a tap does.
///
/// Its colours are fixed label colours rather than the hierarchical
/// `.secondary`/`.tertiary`: those are worked out from whatever foreground the
/// row's container sets, and a `Menu` sets a different one from a `Link`, so
/// the same style drew two different greys on two neighbouring rows. The
/// answer is secondary-label grey, dark enough to read as an answer rather
/// than as a disabled control.
struct SettingRowValue: View {
    let text: Text
    /// An SF Symbol after the answer — an arrow for a link out, up-and-down
    /// chevrons for a menu, a chevron for a push. Nil for none.
    var accessory: String?

    init(_ text: Text, accessory: String? = nil) {
        self.text = text
        self.accessory = accessory
    }

    var body: some View {
        HStack(spacing: 6) {
            text
                .scalingFont(size: 14)
                .monospacedDigit()
                .foregroundStyle(Color(uiColor: .secondaryLabel))
            if let accessory {
                SettingRowAccessory(symbol: accessory)
            }
        }
    }
}

/// The answer at the end of a row, opening a menu of the others.
struct SettingRowMenu<Choices: View>: View {
    let value: Text
    @ViewBuilder let choices: Choices

    init(_ value: Text, @ViewBuilder choices: () -> Choices) {
        self.value = value
        self.choices = choices()
    }

    /// Round the answer, which alone is a line of small words to hit: laid out
    /// and taken back, since a menu takes no ``SwiftUI/View/widerTapArea()``.
    private static var room: CGFloat { 14 }

    var body: some View {
        Menu {
            choices
        } label: {
            SettingRowValue(value, accessory: "chevron.up.chevron.down")
                .fixedSize()
                .padding(Self.room)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .padding(-Self.room)
    }
}

/// The sign at the end of a row saying what a tap does, in the one fixed grey
/// every row shares — see ``SettingRowValue`` for why it is not `.tertiary`.
struct SettingRowAccessory: View {
    let symbol: String

    var body: some View {
        Image(systemName: symbol)
            .scalingFont(size: 11, weight: .semibold)
            .foregroundStyle(Color(uiColor: .tertiaryLabel))
    }
}

/// The chevron at the end of a row that opens something.
struct SettingRowChevron: View {
    var body: some View {
        SettingRowAccessory(symbol: "chevron.right")
    }
}

extension Toggle {
    /// A settings row's switch, drawn as an iPhone and an iPad draw it, where
    /// a Mac would draw a checkbox before the name.
    ///
    /// On each switch, never on a screen: a toggle in a menu on the screen —
    /// Default Currency's choices — takes the style too, and a menu cannot
    /// draw a switch; on a Mac every choice came out split in two and greyed.
    func settingSwitch() -> some View {
        toggleStyle(.switch)
    }
}

extension View {
    /// The inset every settings row shares, on whatever the reader taps.
    func settingRowPadding() -> some View {
        padding(.horizontal, 16)
            .padding(.vertical, 12)
            .contentShape(.rect)
    }
}

/// What a sync status says, in the words Settings and the Welcome screen
/// share — never a claim that it worked when it did not. Nil for the
/// ordinary case, which each screen words for itself.
enum CloudSyncStatus {
    static func text(for status: LibraryDatabase.SyncStatus?) -> Text? {
        switch status {
        case .notConfigured:
            Text("iCloud is not available in this build")
        case .signedOut:
            Text("Sign in to iCloud to sync")
        case .unavailable:
            Text("iCloud is unavailable right now — will retry")
        case .offline:
            Text("Offline — will sync when connected")
        case .iCloudFull:
            Text("Your iCloud storage is full")
        case .accountChanged:
            Text("iCloud account changed — turn on again to sync")
        case .cloudDataDeleted:
            Text("Eventrail's iCloud data was deleted — turn on again to sync")
        case .failed(let reason):
            Text(verbatim: reason)
        case .synced, .none:
            nil
        }
    }
}
