import SwiftUI

/// The reader's note on an event, on a sheet of its own over the event's: it
/// is about the event, ticket or none, so it is asked apart from both the
/// ticket and the lotteries (Shawn).
///
/// Holds a copy, as Ticket Details does: the checkmark writes it, the X leaves
/// the note as it was, asking first where that throws something away.
struct EventNoteView: View {
    @Environment(EventStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    let event: Event

    /// The note as the sheet opened on it, and as it has it.
    @State private var opened: String
    @State private var note: String
    @State private var isConfirmingDiscard = false
    @FocusState private var isWriting: Bool

    init(event: Event, note: String) {
        self.event = event
        _opened = State(initialValue: note)
        _note = State(initialValue: note)
    }

    private func save() {
        if note != opened {
            var record = store.tracking(for: event)
            record.note = note
            store.setTracking(record, for: event)
        }
        dismiss()
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                TextField("Notes", text: $note, prompt: Text("Something only you will see"), axis: .vertical)
                    .lineLimit(5...)
                    .textFieldStyle(.plain)
                    .scalingFont(size: 16)
                    .labelsHidden()
                    .focused($isWriting)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 13)
                    .panel(cornerRadius: FormCard<EmptyView>.cornerRadius)
                    .padding(.horizontal, 16)
                    .padding(.top, 4)
                    .padding(.bottom, 40)
            }
            .scrollDismissesKeyboard(.interactively)
            .formGround()
            .navigationTitle("Notes")
            .navigationBarTitleDisplayMode(.inline)
            .padNavigationBarOnMac()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", systemImage: "xmark") {
                        if note != opened { isConfirmingDiscard = true } else { dismiss() }
                    }
                    .tint(.primary)
                    .keyboardShortcut(.cancelAction)
                    .confirmationDialog("Discard your changes?", isPresented: $isConfirmingDiscard,
                                        titleVisibility: .visible) {
                        Button("Discard Changes", role: .destructive) { dismiss() }
                        Button("Keep Editing", role: .cancel) {}
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(role: .confirm, action: save)
                        .tint(.solidTint)
                }
            }
        }
        .presentationDetents([.medium, .large])
        .interactiveDismissDisabled(note != opened)
        .opensFromOutside()
        // Straight to writing where there is nothing yet to read.
        .onAppear { if opened.isEmpty { isWriting = true } }
    }
}

#Preview {
    Color.clear.sheet(isPresented: .constant(true)) {
        EventNoteView(event: PreviewData.events[0], note: "")
            .library(EventStore.preview)
    }
}
