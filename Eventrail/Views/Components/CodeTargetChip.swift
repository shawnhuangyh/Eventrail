import SwiftUI

/// One group of a round (``PassShows/Group``), as a chip that has serial codes
/// go in for it or not: on
/// Add Codes for those about to be added (``AddCodesView``), and on Serial
/// Codes for every one on the round (``SerialCodesView``).
struct CodeTargetChip: View {
    /// How many of the codes go in for it.
    enum Coverage { case none, some, every }

    let name: String
    let coverage: Coverage
    let tap: () -> Void

    var body: some View {
        let isOn = coverage == .every
        Button(action: tap) {
            HStack(spacing: 6) {
                if coverage != .none {
                    Image(systemName: isOn ? "checkmark" : "minus")
                        .font(.system(size: 10, weight: .heavy))
                        .accessibilityHidden(true)
                }
                Text(verbatim: name)
            }
            .foregroundStyle(isOn ? Color.white : coverage == .some ? Color.brandTint : Color.primary)
            .modifier(Look(fill: isOn ? Color.brandTint
                           : coverage == .some ? Color.brandTint.opacity(0.14) : TicketForm.fieldFill))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isOn ? .isSelected : [])
        .sensoryFeedback(.selection, trigger: isOn)
    }

    struct Look: ViewModifier {
        let fill: Color

        func body(content: Content) -> some View {
            content
                .font(.system(size: 13.5, weight: .semibold))
                .padding(.horizontal, 13)
                .padding(.vertical, 8)
                .background(fill, in: .capsule)
                .contentShape(.capsule)
        }
    }
}
