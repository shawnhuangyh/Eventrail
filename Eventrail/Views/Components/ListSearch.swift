import SwiftUI

extension View {
    /// Searches a list from a field under its title, tucked away until
    /// `isPresented` or a pull brings it down.
    ///
    /// The system's field — but not where the list stands beside its event
    /// (``eventPane(_:)``): that field belongs to the bar and is as wide as
    /// the screen, so it ran over the event too, and nothing narrows it. There
    /// the list carries a field of its own, as wide as its half.
    ///
    /// `staysBeside` for a list with no button to search it by: there is no
    /// pulling that field of its own down, so beside its event it always stands
    /// over the list.
    ///
    /// Goes inside ``largeTitleOnMac(_:subtitle:trailing:)``, for the field to
    /// stand under the title a Mac draws.
    func listSearch(text: Binding<String>, isPresented: Binding<Bool>, prompt: LocalizedStringKey,
                    staysBeside: Bool = false) -> some View {
        modifier(ListSearch(text: text, isPresented: isPresented, prompt: prompt, staysBeside: staysBeside))
    }
}

private struct ListSearch: ViewModifier {
    @Environment(\.opensEventsBeside) private var isBeside
    @Binding var text: String
    @Binding var isPresented: Bool
    let prompt: LocalizedStringKey
    let staysBeside: Bool

    /// Up for as long as it holds anything too: a search carried over from the
    /// system's field, as an iPad turns or a Duo opens, is not left holding
    /// the list with nothing on screen to say so.
    private var showsField: Bool { isBeside && (staysBeside || isPresented || !text.isEmpty) }

    func body(content: Content) -> some View {
        content
            .safeAreaBar(edge: .top, spacing: 0) {
                if showsField {
                    HalfSearchField(text: $text, isPresented: $isPresented, prompt: prompt, stays: staysBeside)
                        .transition(.opacity)
                }
            }
            .animation(.snappy, value: showsField)
            // Behind the list rather than on it, so that the list keeps its
            // place as the screen parts and the system's field goes.
            .background {
                if !isBeside {
                    Color.clear
                        .searchable(text: $text, isPresented: $isPresented,
                                    placement: .navigationBarDrawer(displayMode: .automatic),
                                    prompt: Text(prompt))
                }
            }
    }
}

/// A search field as the system draws its own under a title, with the button
/// that puts it away — or, where it `stays`, that ends the search in it.
private struct HalfSearchField: View {
    @Binding var text: String
    @Binding var isPresented: Bool
    let prompt: LocalizedStringKey
    let stays: Bool

    @FocusState private var isFocused: Bool

    private static let height: CGFloat = 44

    var body: some View {
        HStack(spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
                TextField(prompt, text: $text)
                    .textFieldStyle(.plain)
                    .focused($isFocused)
                    .submitLabel(.search)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                    .accessibilityAddTraits(.isSearchField)
                if !text.isEmpty {
                    Button("Clear", systemImage: "xmark.circle.fill") {
                        text = ""
                        isFocused = true
                    }
                    .labelStyle(.iconOnly)
                    .buttonStyle(.plain)
                    .foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 14)
            .frame(height: Self.height)
            .contentShape(.capsule)
            .onTapGesture { isFocused = true }
            .glassBackground(in: .capsule)
            if !stays || isFocused || !text.isEmpty {
                Button {
                    text = ""
                    isPresented = false
                    isFocused = false
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 16, weight: .medium))
                        .frame(width: Self.height, height: Self.height)
                        .contentShape(.circle)
                }
                .buttonStyle(.plain)
                .glassCircle(interactive: true)
                .keyboardShortcut(.cancelAction)
                .accessibilityLabel(Text("Cancel"))
                .transition(.opacity)
            }
        }
        .animation(.snappy, value: isFocused)
        .padding(.horizontal, 16)
        .padding(.top, 4)
        .padding(.bottom, 8)
        // Typed into at once where it was asked for, and not where a search
        // was only carried over to it.
        .onAppear { isFocused = isPresented }
    }
}
