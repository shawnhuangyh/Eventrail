import SwiftUI

/// The head of an event's bar and of a performer's: the way in, in words —
/// Add to my events, Follow — and once in, the word for that over a menu that
/// holds the way out.
///
/// **A mark that says something is kept never undoes it**: a checkmark that
/// took the event out at a tap read as a finished job, not as a button. So
/// the word opens a menu, and the act is named in there.
///
/// Only the icon where the bar has no room for a word (`isWorded`): beside a
/// list, and down the side of an iPhone Duo.
struct BarMembership<Choices: View>: View {
    let isMember: Bool
    let isWorded: Bool
    /// What it is once in: Added, Following.
    let joined: Text
    /// What the button does before that.
    let join: LocalizedStringKey
    let add: () -> Void
    @ViewBuilder let menu: Choices

    var body: some View {
        if isMember {
            Menu {
                menu
            } label: {
                if isWorded {
                    HStack(spacing: 5) {
                        Image(systemName: "checkmark")
                            .font(.system(size: 13, weight: .bold))
                        joined
                            .font(.system(size: 15, weight: .semibold))
                        Image(systemName: "chevron.down")
                            .font(.system(size: 10, weight: .bold))
                            .opacity(0.7)
                    }
                    .lineLimit(1)
                    .fixedSize()
                    .padding(.horizontal, 4)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(joined)
                } else {
                    Label { joined } icon: { Image(systemName: "checkmark") }
                }
            }
            .tint(.trackAttended)
        } else {
            Button(action: add) {
                if isWorded {
                    HStack(spacing: 5) {
                        Image(systemName: "plus")
                            .font(.system(size: 14, weight: .bold))
                        Text(join)
                            .font(.system(size: 15, weight: .semibold))
                    }
                    .lineLimit(1)
                    .fixedSize()
                    .padding(.horizontal, 4)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(Text(join))
                } else {
                    Label(join, systemImage: "plus")
                }
            }
            .tint(.brandTint)
        }
    }
}
