import SwiftUI

/// What stands where an event has no flyer: a soft colour with the first two
/// characters of whoever heads its bill, or of its title where nobody is
/// billed. One performer is the same colour everywhere, so their dates are
/// told at a glance. None of the colours is one a status is printed in.
struct NameCard: View {
    let mark: NameMark
    /// How wide it is drawn, which its letters are sized to.
    let width: CGFloat

    init(event: Event, width: CGFloat) {
        mark = NameMark(name: event.performers.first?.name ?? event.title)
        self.width = width
    }

    private static let colors: [(top: UInt32, bottom: UInt32)] = [
        (0xD98BA6, 0xA978B8), (0x6FAE9F, 0x3F7F8C), (0x8AA4D6, 0x5B6FB5), (0xB49AD6, 0x7E68B4),
        (0x7FB2CF, 0x4A7FA8), (0xC99AA0, 0x96687F), (0x93A9A0, 0x5A7A80), (0x9AA3B8, 0x626C8A),
    ]

    var body: some View {
        let colors = Self.colors[mark.shade % Self.colors.count]
        LinearGradient(colors: [Color(hex: colors.top), Color(hex: colors.bottom)],
                       startPoint: .topLeading, endPoint: .bottomTrailing)
            .overlay {
                Text(verbatim: mark.letters)
                    .font(.system(size: width * 0.33, weight: .heavy))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    .padding(.horizontal, width * 0.06)
            }
            .accessibilityHidden(true)
    }
}

/// The same card where a flyer is still on its way, kept back for a second: a
/// flyer already on the device is drawn well before that, and a colour shown
/// for a frame first would flash at every row scrolled in.
struct LateNameCard: View {
    let event: Event
    let width: CGFloat
    @State private var isShown = false

    var body: some View {
        ZStack {
            Color.clear
            if isShown { NameCard(event: event, width: width).transition(.opacity) }
        }
        .task {
            try? await Task.sleep(for: .seconds(1))
            guard !Task.isCancelled else { return }
            withAnimation(.easeOut(duration: 0.2)) { isShown = true }
        }
    }
}

/// A name cut down to what its card shows.
nonisolated struct NameMark: Equatable {
    /// Its first two letters or digits, past any bracket or mark it opens on.
    let letters: String
    /// Which colour it takes: worked out from its letters alone, since Swift's
    /// own hash differs from one launch to the next.
    let shade: Int

    init(name: String) {
        letters = String(name.filter { $0.isLetter || $0.isNumber }.prefix(2))
        let hash = name.unicodeScalars.reduce(UInt32(2_166_136_261)) { ($0 ^ $1.value) &* 16_777_619 }
        shade = Int((hash ^ (hash >> 15)) % 8)
    }
}

private extension Color {
    init(hex: UInt32) {
        self.init(red: Double(hex >> 16 & 0xFF) / 255, green: Double(hex >> 8 & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255)
    }
}
