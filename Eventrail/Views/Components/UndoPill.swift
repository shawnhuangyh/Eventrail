import SwiftUI

/// What was just done, and the button that takes it back: over the foot of
/// the list, the page or the sheet for a few seconds, then gone.
struct UndoPill: View {
    /// Which doing this is, so the next one starts the seconds again.
    let id: UUID
    let symbol: String
    let tint: Color
    let words: Text
    let takeBack: () -> Void
    let dismiss: () -> Void

    /// How long it stands.
    private static let patience: Duration = .seconds(6)

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: symbol)
                .font(.system(size: 13, weight: .heavy))
                .foregroundStyle(tint)
            words
                .font(.system(size: 13.5, weight: .medium))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            Button {
                withAnimation(.snappy) {
                    takeBack()
                    dismiss()
                }
            } label: {
                Text("Undo")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(Color.brandTint)
                    .padding(.horizontal, 12)
                    .frame(height: 30)
                    .background(Color.brandTint.opacity(0.14), in: .capsule)
                    .contentShape(.capsule)
            }
            .buttonStyle(.plain)
        }
        .padding(.leading, 16)
        .padding(.trailing, 8)
        .frame(height: 44)
        .glassCapsule()
        .padding(.horizontal, 16)
        .transition(.move(edge: .bottom).combined(with: .opacity))
        .task(id: id) {
            try? await Task.sleep(for: Self.patience)
            guard !Task.isCancelled else { return }
            withAnimation(.snappy) { dismiss() }
        }
        .accessibilityElement(children: .contain)
    }
}

/// Something just deleted without a question first, for as long as the pill
/// that puts it back stands: a queue ticket, a time, a deadline, a serial
/// code, a performer group, a round of the reader's own.
struct RemovalUndo: Identifiable, Equatable {
    let id = UUID()
    /// What went, as the pill says it: "Queue ticket deleted".
    let words: LocalizedStringKey
    let symbol: String
    /// Puts it back over the record as it then stands.
    let putBack: () -> Void

    init(_ words: LocalizedStringKey, symbol: String = "trash", putBack: @escaping () -> Void) {
        self.words = words
        self.symbol = symbol
        self.putBack = putBack
    }

    static func == (lhs: RemovalUndo, rhs: RemovalUndo) -> Bool { lhs.id == rhs.id }
}

/// The pill that puts back what `removal` took.
struct RemovalUndoPill: View {
    let removal: RemovalUndo
    let dismiss: () -> Void

    var body: some View {
        UndoPill(id: removal.id, symbol: removal.symbol, tint: .secondary, words: Text(removal.words),
                 takeBack: removal.putBack, dismiss: dismiss)
    }
}

extension View {
    /// Stands the pill that puts `removal` back over the foot of this screen
    /// for as long as there is one.
    func undoPill(_ removal: Binding<RemovalUndo?>) -> some View {
        safeAreaInset(edge: .bottom) {
            if let removed = removal.wrappedValue {
                RemovalUndoPill(removal: removed) { removal.wrappedValue = nil }
                    .padding(.bottom, 8)
            }
        }
    }
}
