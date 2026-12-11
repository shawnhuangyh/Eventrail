import SwiftUI

/// Settings › Ticket Rounds: the rounds a sale runs through, in its order —
/// the five (``LotteryRound``) and the reader's own among them (FC先行,
/// オフィシャル先行, 当日券), each drawn by lottery or sold first come
/// (Shawn; ``SaleRound``, ``EventStore/saleRounds``).
///
/// Every event's round chips are these, in this order, and so is every list
/// of rounds: the ticket sheet's, the Tickets screen's and the Passport's,
/// whose Rounds to Win counts in it. The reader's own are added with + (or
/// from Other… on a round's page), moved by Edit, and taken out by a swipe —
/// which leaves every round already written in them as it was, with its name
/// and rule (``LotteryEntry/firstCome``). The five can be moved, not taken
/// out.
struct TicketRoundsView: View {
    @Environment(EventStore.self) private var store
    @State private var isAdding = false

    var body: some View {
        List {
            Section {
                ForEach(store.saleRounds) { round in
                    SaleRoundRow(round: round)
                        .listRowBackground(Color.panelFill)
                        .deleteDisabled(round.isBuiltIn)
                        .swipeActions(edge: .trailing) {
                            if !round.isBuiltIn {
                                Button("Delete", systemImage: "trash", role: .destructive) { remove(round) }
                            }
                        }
                        .contextMenuOnMac {
                            if !round.isBuiltIn {
                                Button("Delete", systemImage: "trash", role: .destructive) { remove(round) }
                            }
                        }
                }
                .onMove(perform: move)
            } header: {
                SectionLabel(label: "In Sale Order")
            }
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .washBackground()
        .navigationTitle("Ticket Rounds")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button("Add Round", systemImage: "plus") { isAdding = true }
            }
            ToolbarItem(placement: .primaryAction) {
                EditButton()
            }
        }
        .addingSaleRound(isPresented: $isAdding) { _ in }
    }

    private func move(from offsets: IndexSet, to destination: Int) {
        var rounds = store.saleRounds
        rounds.move(fromOffsets: offsets, toOffset: destination)
        withAnimation(.snappy) { store.setSaleRounds(rounds) }
    }

    private func remove(_ round: SaleRound) {
        withAnimation(.snappy) { store.setSaleRounds(store.saleRounds.filter { $0.name != round.name }) }
    }
}

/// One round on Ticket Rounds: its name as the reader reads it, and how it
/// sells.
private struct SaleRoundRow: View {
    let round: SaleRound

    var body: some View {
        HStack(spacing: 12) {
            Text(verbatim: round.label)
                .scalingFont(size: 15, weight: .medium)
            Spacer(minLength: 8)
            Text(round.isFirstCome ? "First Come" : "Lottery")
                .scalingFont(size: 14)
                .foregroundStyle(.secondary)
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .combine)
    }
}

extension View {
    /// The alert naming a round of the reader's own (``SaleRound``): a field
    /// for its name, and a button for each way a round sells — Lottery or
    /// First Come — so naming it and saying how it sells are one answer.
    /// The round is kept in the library's list at once (``EventStore/addSaleRound(named:isFirstCome:)``)
    /// and handed to `added`; a name already there hands that round back
    /// instead.
    func addingSaleRound(isPresented: Binding<Bool>, added: @escaping (SaleRound) -> Void) -> some View {
        modifier(AddingSaleRound(isPresented: isPresented, added: added))
    }
}

private struct AddingSaleRound: ViewModifier {
    @Environment(EventStore.self) private var store
    @Binding var isPresented: Bool
    let added: (SaleRound) -> Void
    @State private var name = ""

    func body(content: Content) -> some View {
        content
            .alert("New Round", isPresented: $isPresented) {
                TextField("Round", text: $name, prompt: Text(verbatim: "FC先行"))
                Button("Cancel", role: .cancel) { name = "" }
                Button("Lottery") { add(isFirstCome: false) }
                Button("First Come") { add(isFirstCome: true) }
            } message: {
                Text("As the sale names it, such as FC先行 or 当日券. Is it drawn by lottery, or sold first come?")
            }
    }

    private func add(isFirstCome: Bool) {
        defer { name = "" }
        if let round = store.addSaleRound(named: name, isFirstCome: isFirstCome) {
            added(round)
        } else if let typed = SaleRound.typedName(name),
                  let held = SaleRounds.round(named: typed, among: store.saleRounds) {
            added(held)
        }
    }
}
