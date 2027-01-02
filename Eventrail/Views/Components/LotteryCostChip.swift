import SwiftUI

/// Counts what applying cost with what the tickets did, or leaves it out of the
/// Passport's spending card (``TicketSpending/countsLotteryCostKey``). Drawn
/// only where there is a lottery's cost to count, on or off.
///
/// The Passport's alone: an event's tickets card prints the two apart
/// (``EventTicketCard``), so there is nothing on it to switch.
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
