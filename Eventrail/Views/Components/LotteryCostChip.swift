import SwiftUI

/// Counts what applying cost with what the tickets did, or leaves it out: one
/// answer for the event's tickets card and the Passport's spending card
/// (``TicketSpending/countsLotteryCostKey``), and turned with one tap on either
/// (Shawn). Drawn only where there is a lottery's cost to count, on or off.
struct LotteryCostChip: View {
    @AppStorage(TicketSpending.countsLotteryCostKey) private var isCounted = true

    var body: some View {
        Button {
            withAnimation(.snappy) { isCounted.toggle() }
        } label: {
            HStack(spacing: 4) {
                Image(systemName: isCounted ? "checkmark" : "plus")
                    .scalingFont(size: 9.5, weight: .heavy)
                    .accessibilityHidden(true)
                Text("spending.lotteries",
                     comment: "A switch on what a ticket cost: whether what applying in the lotteries cost is counted with its price.")
                    .scalingFont(size: 12, weight: .semibold)
            }
            .lineLimit(1)
            .fixedSize()
            .foregroundStyle(isCounted ? AnyShapeStyle(Color.brandTint) : AnyShapeStyle(.secondary))
            .padding(.horizontal, 9)
            .frame(minHeight: 24)
            .background(isCounted ? AnyShapeStyle(Color.brandTint.opacity(0.14)) : AnyShapeStyle(.quaternary.opacity(0.6)),
                        in: .capsule)
            .widerTapArea()
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isCounted ? .isSelected : [])
        .sensoryFeedback(.selection, trigger: isCounted)
    }
}
