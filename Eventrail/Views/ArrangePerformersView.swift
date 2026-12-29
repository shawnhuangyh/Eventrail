import SwiftUI

/// The order Following puts performers in, dragged into by hand (Shawn): from
/// a pill held down on Following, or Following Performers. The starred and the
/// rest are two lists, and a drag stays in its own: the starred always come
/// first. A star moves a performer from one to the other.
///
/// Opens in the order the pills stand in (``FollowedDates/pillOrder(of:starred:ahead:)``),
/// so the first drag moves one performer and no other. From then on it is the
/// reader's order (``EventStore/arrangeFollowed(_:)``), until Reset gives it
/// back to each performer's next date; somebody followed since stands last in
/// their list.
struct ArrangePerformersView: View {
    @Environment(EventStore.self) private var store
    @Environment(FollowedDates.self) private var followed
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let order = self.order
        let starred = order.filter(store.isStarred)
        let others = order.filter { !store.isStarred($0) }
        NavigationStack {
            List {
                if !starred.isEmpty {
                    Section {
                        rows(starred) { store.arrangeFollowed($0 + others.map(\.id)) }
                    } header: {
                        SectionLabel(label: "Starred")
                    }
                }
                if !others.isEmpty {
                    Section {
                        rows(others) { store.arrangeFollowed(starred.map(\.id) + $0) }
                    } header: {
                        if !starred.isEmpty { SectionLabel(label: "Others") }
                    }
                }
            }
            .listStyle(.insetGrouped)
            .scrollContentBackground(.hidden)
            .washBackground()
            // Always arranging: there is nothing else to do with these rows.
            .environment(\.editMode, .constant(.active))
            .navigationTitle("Arrange Performers")
            .navigationBarTitleDisplayMode(.inline)
            .padNavigationBarOnMac()
            .toolbar {
                if store.isFollowedArranged {
                    ToolbarItem(placement: .topBarLeading) {
                        Button("Reset") {
                            withAnimation(.snappy) { store.arrangeFollowed([]) }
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

    /// Everyone followed, as the pills stand.
    private var order: [PerformerProfile] {
        let performers = store.followedProfiles
        guard !store.isFollowedArranged else { return performers }
        return followed.pillOrder(of: performers, starred: store.starredPerformers,
                                  ahead: followed.ahead(in: followed.events(for: performers)) { _ in false })
    }

    /// One of the two lists, `arrange` handed its ids in their new order.
    private func rows(_ performers: [PerformerProfile],
                      arrange: @escaping ([PerformerProfile.ID]) -> Void) -> some View {
        ForEach(performers) { performer in
            HStack(spacing: 4) {
                StarButton(performer: performer)
                    .buttonStyle(RowStarStyle(isStarred: store.isStarred(performer)))
                Text(verbatim: performer.name)
                    .scalingFont(size: 15, weight: .semibold)
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .listRowInsets(EdgeInsets(top: 4, leading: 8, bottom: 4, trailing: 16))
            .listRowBackground(Color.panelFill)
        }
        .onMove { offsets, destination in
            var ids = performers.map(\.id)
            ids.move(fromOffsets: offsets, toOffset: destination)
            arrange(ids)
        }
    }
}

/// ``ArrangePerformersView`` opened — a value of its own for `sheet(item:)`.
struct ArrangingPerformers: Identifiable {
    let id = UUID()
}
