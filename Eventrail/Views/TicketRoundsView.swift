import SwiftUI

/// Settings › Ticket Rounds: the rounds a sale may run, in two lists
/// (Shawn) — Built-In, the six (``LotteryRound``) in the order a sale runs
/// them, and Custom, the reader's own (FC先行, オフィシャル先行, 当日券)
/// after them in the order they were added, each drawn by lottery or sold
/// first come (``SaleRound``, ``EventStore/saleRounds``).
///
/// An event's round chips are these, in this order, until the reader sets
/// the rounds of its sale and their order for it alone, from Edit on a
/// round's page (``EventRoundsView``, ``Tracking/saleOrder``; Shawn) — so
/// nothing here is moved. The reader's own are added with + (or from
/// Other… on a round's page), and taken out by a swipe or Edit's red minus —
/// which leaves every round already written in them as it was, with its
/// name and rule (``LotteryEntry/firstCome``). **The six are never taken
/// out** (``SaleRounds/whole(_:)``). Edit stands only while there is one of
/// the reader's own, and Custom only then.
struct TicketRoundsView: View {
    @Environment(EventStore.self) private var store
    @Environment(\.editMode) private var editMode
    @State private var isAdding = false
    /// The round just deleted, while it can be put back.
    @State private var removal: RemovalUndo?

    var body: some View {
        let own = ownRounds
        List {
            Section {
                ForEach(SaleRounds.builtIn) { round in
                    SaleRoundRow(round: round)
                        .listRowBackground(Color.panelFill)
                }
            } header: {
                SectionLabel(label: "Built-In")
            }
            if !own.isEmpty {
                Section {
                    ForEach(own) { round in
                        SaleRoundRow(round: round)
                            .listRowBackground(Color.panelFill)
                            .swipeActions(edge: .trailing) {
                                Button("Delete", systemImage: "trash", role: .destructive) { remove(round) }
                                    // Said outright, as Ticket Details says it:
                                    // the role alone left it in the app's tint.
                                    .tint(.red)
                            }
                            .contextMenuOnMac {
                                Button("Delete", systemImage: "trash", role: .destructive) { remove(round) }
                            }
                    }
                    // What draws Edit's red minus.
                    .onDelete(perform: remove)
                } header: {
                    SectionLabel(label: "Custom")
                }
            }
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .undoPill($removal)
        .washBackground()
        .navigationTitle("Ticket Rounds")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button("Add Round", systemImage: "plus") { isAdding = true }
            }
            if !own.isEmpty {
                ToolbarItem(placement: .primaryAction) {
                    EditButton()
                }
            }
        }
        .addingSaleRound(isPresented: $isAdding) { _ in }
        .onChange(of: own.isEmpty) { _, isEmpty in
            // The last of the reader's own taken out, here or on another
            // device: nothing is left to take out, and no button to stop editing.
            if isEmpty { editMode?.wrappedValue = .inactive }
        }
    }

    /// The reader's own rounds, in the order they were added: the only ones
    /// taken out.
    private var ownRounds: [SaleRound] {
        store.saleRounds.filter { !$0.isBuiltIn }
    }

    private func remove(_ round: SaleRound) {
        remove(named: [round.name])
    }

    private func remove(at offsets: IndexSet) {
        let own = ownRounds
        remove(named: Set(offsets.filter { own.indices.contains($0) }.map { own[$0].name }))
    }

    private func remove(named going: Set<String>) {
        let before = store.saleRounds
        withAnimation(.snappy) {
            store.setSaleRounds(before.filter { !going.contains($0.name) })
            removal = RemovalUndo("Round deleted") {
                // Each where it stood, over the list as it is by then.
                var rounds = store.saleRounds
                for (index, round) in before.enumerated()
                where going.contains(round.name) && !rounds.contains(where: { $0.name == round.name }) {
                    rounds.insert(round, at: min(index, rounds.count))
                }
                store.setSaleRounds(rounds)
            }
        }
    }
}

/// One round on Ticket Rounds and on an event's own list of rounds: its
/// name as the reader reads it, and how it sells.
struct SaleRoundRow: View {
    let round: SaleRound

    var body: some View {
        HStack(spacing: 12) {
            Text(verbatim: round.label)
                .scalingFont(size: 15, weight: .medium)
            Spacer(minLength: 8)
            Text(round.name == LotteryRound.resale.rawValue ? "Second-Hand"
                 : round.isFirstCome ? "First Come" : "Lottery")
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
    /// instead. Where the page it is named on is for one kind of round alone,
    /// `isFirstCome` says which, and only the name is asked.
    func addingSaleRound(isPresented: Binding<Bool>, isFirstCome: Bool? = nil,
                         added: @escaping (SaleRound) -> Void) -> some View {
        modifier(AddingSaleRound(isPresented: isPresented, isFirstCome: isFirstCome, added: added))
    }
}

private struct AddingSaleRound: ViewModifier {
    @Environment(EventStore.self) private var store
    @Binding var isPresented: Bool
    let isFirstCome: Bool?
    let added: (SaleRound) -> Void
    @State private var name = ""

    func body(content: Content) -> some View {
        content
            .alert("New Round", isPresented: $isPresented) {
                TextField("Round", text: $name, prompt: Text(verbatim: "FC先行"))
                Button("Cancel", role: .cancel) { name = "" }
                if let isFirstCome {
                    Button("Add") { add(isFirstCome: isFirstCome) }
                } else {
                    Button("Lottery") { add(isFirstCome: false) }
                    Button("First Come") { add(isFirstCome: true) }
                }
            } message: {
                switch isFirstCome {
                case false?: Text("As the sale names the lottery, such as FC先行.")
                case true?: Text("As the sale names it, such as 当日券.")
                case nil:
                    Text("As the sale names it, such as FC先行 or 当日券. Is it drawn by lottery, or sold first come?")
                }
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
