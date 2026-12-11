import SwiftUI

/// Settings › Ticket Rounds: the rounds a sale runs through, in its order —
/// the five (``LotteryRound``) and the reader's own among them (FC先行,
/// オフィシャル先行, 当日券), each drawn by lottery or sold first come
/// (Shawn; ``SaleRound``, ``EventStore/saleRounds``).
///
/// Every event's round chips are these, in this order, and so is every list
/// of rounds: the ticket sheet's, the Tickets screen's and the Passport's,
/// whose Rounds to Win counts in it. The reader's own are added with + (or
/// from Other… on a round's page), moved by Edit, and taken out by a swipe or
/// Edit's red minus — which leaves every round already written in them as it
/// was, with its name and rule (``LotteryEntry/firstCome``). **The five stand
/// in their own order and are neither moved nor taken out** (Shawn): Edit
/// moves and offers to take out only the reader's own, among and around them
/// (``SaleRounds/whole(_:)``), and stands only while there is one.
struct TicketRoundsView: View {
    @Environment(EventStore.self) private var store
    @Environment(\.editMode) private var editMode
    @State private var isAdding = false

    var body: some View {
        List {
            Section {
                ForEach(store.saleRounds) { round in
                    SaleRoundRow(round: round)
                        .listRowBackground(Color.panelFill)
                        .moveDisabled(round.isBuiltIn)
                        .deleteDisabled(round.isBuiltIn)
                        .swipeActions(edge: .trailing) {
                            if !round.isBuiltIn {
                                Button("Delete", systemImage: "trash", role: .destructive) { remove(round) }
                                    // Said outright, as Ticket Details says it:
                                    // the role alone left it in the app's tint.
                                    .tint(.red)
                            }
                        }
                        .contextMenuOnMac {
                            if !round.isBuiltIn {
                                Button("Delete", systemImage: "trash", role: .destructive) { remove(round) }
                            }
                        }
                }
                .onMove(perform: move)
                // What draws Edit's red minus, on the reader's own alone
                // (`deleteDisabled`).
                .onDelete(perform: remove)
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
            if holdsOwnRounds {
                ToolbarItem(placement: .primaryAction) {
                    EditButton()
                }
            }
        }
        .addingSaleRound(isPresented: $isAdding) { _ in }
        .onChange(of: holdsOwnRounds) { _, holds in
            // The last of the reader's own taken out, here or on another
            // device: nothing is left to move, and no button to stop editing.
            if !holds { editMode?.wrappedValue = .inactive }
        }
    }

    /// Whether any round is the reader's own: only those move.
    private var holdsOwnRounds: Bool {
        store.saleRounds.contains { !$0.isBuiltIn }
    }

    private func move(from offsets: IndexSet, to destination: Int) {
        var rounds = store.saleRounds
        rounds.move(fromOffsets: offsets, toOffset: destination)
        withAnimation(.snappy) { store.setSaleRounds(rounds) }
    }

    private func remove(_ round: SaleRound) {
        withAnimation(.snappy) { store.setSaleRounds(store.saleRounds.filter { $0.name != round.name }) }
    }

    private func remove(at offsets: IndexSet) {
        let rounds = store.saleRounds
        let going = Set(offsets.filter { rounds.indices.contains($0) && !rounds[$0].isBuiltIn }.map { rounds[$0].name })
        withAnimation(.snappy) { store.setSaleRounds(rounds.filter { !going.contains($0.name) }) }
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
