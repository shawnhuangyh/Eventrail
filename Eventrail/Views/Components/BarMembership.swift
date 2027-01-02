import SwiftUI

/// The head of an event's bar and of a performer's, by its symbol alone
/// (Shawn): a plus that adds or follows, and once in, a checkmark over a menu
/// that holds the way out.
///
/// **A mark that says something is kept never undoes it**: a checkmark that
/// took the event out at a tap read as a finished job, not as a button. So
/// it opens a menu, and the act is named in there.
struct BarMembership<Choices: View>: View {
    let isMember: Bool
    /// What it is once in, as VoiceOver says it: Added, Following.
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
                Label { joined } icon: { Image(systemName: "checkmark") }
            }
            .tint(.trackAttended)
        } else {
            Button(join, systemImage: "plus", action: add)
                .tint(.brandTint)
        }
    }
}
