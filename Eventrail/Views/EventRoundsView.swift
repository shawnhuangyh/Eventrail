import SwiftUI

/// The rounds one event's sale runs, in its order (Shawn): from Edit on a
/// round's page, for that event alone (``Tracking/saleOrder``). A sale may
/// run no 見切れ席, or put its シリアル先行 first, so the rounds it doesn't
/// run are taken out — the red minus — and the rest dragged into its
/// order; one taken out stands under Not at This Event, put back with the
/// green plus. Its round chips are these, and its rounds on the event's sheet,
/// on Tickets and in the Passport's Rounds to Win are listed in this order.
///
/// Until it is changed here, an event runs every round Settings › Ticket
/// Rounds keeps, in that order (``EventStore/saleRounds``), and goes back to
/// that with Reset — or when it is set to the same. A round taken out stays
/// on any entry already written in it.
///
/// Written as answered into the round page's own copy, which that page's
/// checkmark writes down with everything else on it
/// (``LotteryEntryView``); the checkmark here only closes, and takes Escape.
struct EventRoundsView: View {
    @Environment(EventStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @Binding var saleOrder: [String]

    var body: some View {
        let catalog = store.saleRounds
        let listed = Tracking(saleOrder: saleOrder).saleRounds(from: catalog)
        let left = catalog.filter { round in !listed.contains { $0.name == round.name } }
        NavigationStack {
            List {
                Section {
                    ForEach(listed) { round in
                        SaleRoundRow(round: round)
                            .listRowBackground(Color.panelFill)
                            // A sale runs one round at least; none would read
                            // as the library's whole list again.
                            .deleteDisabled(listed.count == 1)
                    }
                    .onMove { offsets, destination in
                        var rounds = listed
                        rounds.move(fromOffsets: offsets, toOffset: destination)
                        set(rounds, from: catalog)
                    }
                    .onDelete { offsets in
                        var rounds = listed
                        rounds.remove(atOffsets: offsets)
                        set(rounds, from: catalog)
                    }
                } header: {
                    SectionLabel(label: "In Sale Order")
                }
                if !left.isEmpty {
                    Section {
                        ForEach(left) { round in
                            HStack(spacing: 12) {
                                Button {
                                    set(listed + [round], from: catalog)
                                } label: {
                                    Image(systemName: "plus.circle.fill")
                                        .symbolRenderingMode(.palette)
                                        .foregroundStyle(.white, .green)
                                        .font(.system(size: 20))
                                        .contentShape(.circle)
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel(Text("Add \(round.label)"))
                                SaleRoundRow(round: round)
                            }
                            .listRowBackground(Color.panelFill)
                        }
                    } header: {
                        SectionLabel(label: "Not at This Event")
                    }
                }
            }
            .listStyle(.insetGrouped)
            .scrollContentBackground(.hidden)
            .washBackground()
            // Always arranging: there is nothing else to do with these rows.
            .environment(\.editMode, .constant(.active))
            .navigationTitle("Rounds for This Event")
            .navigationBarTitleDisplayMode(.inline)
            .padNavigationBarOnMac()
            .toolbar {
                if !saleOrder.isEmpty {
                    ToolbarItem(placement: .topBarLeading) {
                        Button("Reset") {
                            withAnimation(.snappy) { saleOrder = [] }
                        }
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done", systemImage: "checkmark") { dismiss() }
                        .tint(.solidTint)
                        .keyboardShortcut(.cancelAction)
                }
            }
        }
        .opensFromOutside()
    }

    /// Keeps `rounds` as the event's own — or none, where they are the
    /// library's own list as it stands.
    private func set(_ rounds: [SaleRound], from catalog: [SaleRound]) {
        let names = rounds.map(\.name)
        withAnimation(.snappy) {
            saleOrder = names == catalog.map(\.name) ? [] : names
        }
    }
}
