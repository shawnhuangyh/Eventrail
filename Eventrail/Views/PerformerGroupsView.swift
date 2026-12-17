import SwiftUI

/// Settings › Performer Groups: every group the reader has said who is in
/// (``PerformerGroup``, ``EventStore/performerGroups``), and how performers
/// are counted on this device (``PerformerCounting``).
///
/// A group is added from Suggested — the groups the library's bills look to
/// hold (``PerformerGroups/suggestions(in:)``), each opening with its members
/// picked, or turned down with a swipe — with +, from the names the library
/// bills, or from Group Members on the group's own page (Shawn). A row opens
/// who is in it, and a swipe or Edit's red minus takes it out — which only
/// stops counting it as a group, and suggesting it: nothing written on any
/// event moves.
struct PerformerGroupsView: View {
    @Environment(EventStore.self) private var store
    @Environment(\.editMode) private var editMode
    @AppStorage(PerformerCounting.storageKey) private var counting = PerformerCounting.groups
    /// Handed again to the sheets this opens: in Settings this stands in a
    /// sheet over the window's root — see ``RootEnvironment``.
    @Environment(\.rootEnvironment) private var root
    @State private var sheet: GroupSheet?

    var body: some View {
        let kept = store.performerGroups
        let groups = kept.groups
        let suggestions = kept.suggestions(in: store.library)
        List {
            Section {
                Picker("Count Performers", selection: $counting) {
                    ForEach(PerformerCounting.allCases) { Text($0.label).tag($0) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .listRowBackground(Color.panelFill)
            } header: {
                SectionLabel(label: "Count Performers")
            } footer: {
                Text(counting.explanation)
            }
            if !suggestions.isEmpty {
                Section {
                    ForEach(suggestions) { suggestion in
                        Button { sheet = .suggestion(suggestion) } label: { GroupSuggestionRow(suggestion: suggestion) }
                            .buttonStyle(.plain)
                            .listRowBackground(Color.panelFill)
                            .swipeActions(edge: .trailing) {
                                Button("Not a Group", systemImage: "xmark") { turnDown(suggestion.name) }
                                    .tint(.gray)
                            }
                            .contextMenuOnMac {
                                Button("Not a Group", systemImage: "xmark") { turnDown(suggestion.name) }
                            }
                    }
                } header: {
                    SectionLabel(label: "Suggested")
                } footer: {
                    Text("Eventernote bills a group before its members, so these are names your events bill the same people after. Check who is in each before you add it; one you turn down isn't suggested again.")
                }
            }
            Section {
                if groups.isEmpty {
                    Text("No groups yet. Add one with +, or with Group Members on a group's page.")
                        .scalingFont(size: 14)
                        .foregroundStyle(.secondary)
                        .listRowBackground(Color.panelFill)
                }
                ForEach(groups) { group in
                    Button { sheet = .members(group.name) } label: { PerformerGroupRow(group: group) }
                        .buttonStyle(.plain)
                        .listRowBackground(Color.panelFill)
                        .swipeActions(edge: .trailing) {
                            Button("Delete", systemImage: "trash", role: .destructive) { remove(group.name) }
                                .tint(.red)
                        }
                        .contextMenuOnMac {
                            Button("Delete", systemImage: "trash", role: .destructive) { remove(group.name) }
                        }
                }
                // What draws Edit's red minus.
                .onDelete { offsets in
                    for index in offsets where groups.indices.contains(index) { remove(groups[index].name) }
                }
            } header: {
                SectionLabel(label: "Groups")
            } footer: {
                Text("Eventernote doesn't say who is in a group, so the members are yours to name. They sync with your library.")
            }
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .washBackground()
        .navigationTitle("Performer Groups")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button("Add Group", systemImage: "plus") { sheet = .adding }
            }
            if !groups.isEmpty {
                ToolbarItem(placement: .primaryAction) {
                    EditButton()
                }
            }
        }
        .sheet(item: $sheet) { sheet in
            Group {
                switch sheet {
                case .adding: NewPerformerGroupSheet()
                case .members(let name): PerformerGroupSheet(group: name, events: store.library)
                case .suggestion(let suggestion):
                    PerformerGroupSheet(group: suggestion.name, events: store.library, proposed: suggestion.members)
                }
            }
            .macSheetSize(.form)
            .rootEnvironment(root)
        }
        .onChange(of: groups.isEmpty) { _, isEmpty in
            // The last taken out, here or on another device: no button to
            // stop editing.
            if isEmpty { editMode?.wrappedValue = .inactive }
        }
    }

    private func remove(_ name: String) {
        withAnimation(.snappy) { store.setMembers([], of: name) }
    }

    /// Kept as a name that is no group, so it is not suggested again.
    private func turnDown(_ name: String) {
        withAnimation(.snappy) { store.setMembers([], of: name) }
    }

    private enum GroupSheet: Identifiable, Hashable {
        case adding
        case members(String)
        case suggestion(GroupSuggestion)

        var id: Self { self }
    }
}

/// Performer Groups as a sheet of its own, from the Passport's Top
/// Performers.
struct PerformerGroupsSheet: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            PerformerGroupsView()
                .padNavigationBarOnMac()
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Done", systemImage: "checkmark") { dismiss() }
                            .keyboardShortcut(.cancelAction)
                    }
                }
        }
        .opensFromOutside()
    }
}

/// One suggested group on Performer Groups: its name, who it looks to hold,
/// and on how many events — a green plus before it, as a round to put back
/// is drawn on an event's own rounds.
private struct GroupSuggestionRow: View {
    let suggestion: GroupSuggestion

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "plus.circle.fill")
                .symbolRenderingMode(.palette)
                .foregroundStyle(.white, .green)
                .font(.system(size: 20))
            VStack(alignment: .leading, spacing: 4) {
                Text(verbatim: suggestion.name)
                    .scalingFont(size: 15, weight: .semibold)
                    .lineLimit(1)
                Text(verbatim: suggestion.members.formatted(.list(type: .and, width: .narrow)))
                    .scalingFont(size: 12)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Text("^[\(suggestion.events) event](inflect: true)")
                .scalingFont(size: 13)
                .monospacedDigit()
                .foregroundStyle(.secondary)
            RowChevron()
        }
        .padding(.vertical, 2)
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
    }
}

/// One group on Performer Groups: its name, and who is in it.
private struct PerformerGroupRow: View {
    let group: PerformerGroup

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text(verbatim: group.name)
                    .scalingFont(size: 15, weight: .semibold)
                    .lineLimit(1)
                Text(verbatim: group.members.formatted(.list(type: .and, width: .narrow)))
                    .scalingFont(size: 12)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Text("^[\(group.members.count) member](inflect: true)")
                .scalingFont(size: 13)
                .monospacedDigit()
                .foregroundStyle(.secondary)
            RowChevron()
        }
        .padding(.vertical, 2)
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
    }
}

extension PerformerCounting {
    /// What the setting does, under the switch that sets it.
    var explanation: LocalizedStringKey {
        switch self {
        case .groups:
            "A member billed beside their group counts under the group. Billed without it, they count as themselves."
        case .members:
            "A group counts for each of its members, never as itself. Where an event bills the group alone, every member counts."
        }
    }
}

// MARK: - Who is in a group

/// Who is in one group, in a sheet of its own — from Group Members on the
/// group's page, and from a row of Performer Groups.
struct PerformerGroupSheet: View {
    @Environment(\.dismiss) private var dismiss
    let group: String
    /// Where the names billed beside it are read from — see
    /// ``PerformerGroupMembers/events``.
    let events: [Event]
    /// Who a suggestion said is in it — see ``PerformerGroupMembers/proposed``.
    var proposed: [String]?

    var body: some View {
        NavigationStack {
            PerformerGroupMembers(group: group, events: events, proposed: proposed, isPushed: false) { dismiss() }
        }
        .opensFromOutside()
    }
}

/// A new group: first which name is the group, from the names billed on the
/// library's events, most billed first, then who is in it.
private struct NewPerformerGroupSheet: View {
    @Environment(EventStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var path: [String] = []
    @State private var query = ""

    var body: some View {
        let names = self.names
        NavigationStack(path: $path) {
            List {
                Section {
                    ForEach(names, id: \.name) { name in
                        Button { path.append(name.name) } label: {
                            HStack(spacing: 12) {
                                Text(verbatim: name.name)
                                    .scalingFont(size: 15, weight: .medium)
                                    .lineLimit(1)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                Text("^[\(name.count) event](inflect: true)")
                                    .scalingFont(size: 13)
                                    .monospacedDigit()
                                    .foregroundStyle(.secondary)
                                RowChevron()
                            }
                            .contentShape(.rect)
                        }
                        .buttonStyle(.plain)
                        .listRowBackground(Color.panelFill)
                    }
                } header: {
                    SectionLabel(label: "Which one is the group?")
                } footer: {
                    if names.isEmpty {
                        Text("No performer in your library matches.")
                    }
                }
            }
            .listStyle(.insetGrouped)
            .scrollContentBackground(.hidden)
            .washBackground()
            .searchable(text: $query)
            .navigationTitle("New Group")
            .navigationBarTitleDisplayMode(.inline)
            .padNavigationBarOnMac()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", systemImage: "xmark") { dismiss() }
                        .tint(.primary)
                        .keyboardShortcut(.cancelAction)
                }
            }
            .navigationDestination(for: String.self) { group in
                PerformerGroupMembers(group: group, events: store.library, proposed: nil, isPushed: true) { dismiss() }
            }
        }
        .opensFromOutside()
    }

    /// Every name the library's events bill, but the groups already kept, by
    /// how many events bill it.
    private var names: [(name: String, count: Int)] {
        let groups = store.performerGroups
        var counts: [String: Int] = [:]
        for event in store.library {
            for name in Set(event.performers.map(\.name)) where groups.group(named: name) == nil {
                counts[name, default: 0] += 1
            }
        }
        let query = query.trimmingCharacters(in: .whitespaces)
        return counts
            .filter { query.isEmpty || $0.key.localizedStandardContains(query) }
            .sorted { $0.value != $1.value ? $0.value > $1.value : $0.key < $1.key }
            .map { (name: $0.key, count: $0.value) }
    }
}

/// Who is in `group`: the names billed beside it, most often first, those
/// billed beside it on half its bills or more apart at the top as likely
/// members (``PerformerGroups/suggested(_:of:)``), picked as the Record
/// Tickets list picks.
///
/// **A group nobody is in yet opens with its likely members picked** — or
/// who its suggestion named (``proposed``) — so adding one is Done (Shawn);
/// one kept opens on who is in it. Done keeps the pick, and a group picked
/// empty is no group.
struct PerformerGroupMembers: View {
    @Environment(EventStore.self) private var store

    let group: String
    /// Whose bills the names are read from: the library's events, and the
    /// group's own listing as far as its page has read it — each event once.
    let events: [Event]
    /// Who a suggestion said is in it (``PerformerGroups/suggestions(in:)``),
    /// picked as the sheet opens in place of the picker's own guess.
    let proposed: [String]?
    /// Pushed over the list a new group is picked from, whose Cancel stands
    /// at its root; the back button leads there.
    let isPushed: Bool
    let close: () -> Void

    @State private var selection: Set<String> = []
    @State private var held: [String] = []
    /// What was picked as the sheet opened — who is in it, or the guess — so
    /// a Cancel straight away asks nothing.
    @State private var initial: Set<String> = []
    @State private var query = ""
    @State private var isConfirmingDiscard = false

    var body: some View {
        let candidates = self.candidates
        let bills = billCount
        let suggestedNames = Set(guess(from: candidates))
        let suggested = candidates.filter { suggestedNames.contains($0.name) }
        // Who is in it already, or a suggestion named, but not billed beside
        // it here — named on another device, or on bills not read here.
        let listed = Set(candidates.map(\.name))
        var unlisted = Set<String>()
        let kept = (held + (proposed ?? []))
            .filter { !listed.contains($0) && unlisted.insert($0).inserted }
            .map { GroupCandidate(name: $0, together: 0) }
        let others = candidates.filter { !suggestedNames.contains($0.name) } + kept
        List(selection: $selection.listSelection()) {
            Section {
                heading
                    .headRow(EdgeInsets(top: 4, leading: 20, bottom: 12, trailing: 20))
            }
            .listSectionSpacing(0)

            if !filtered(suggested).isEmpty {
                Section {
                    ForEach(filtered(suggested)) { row($0, bills: bills) }
                } header: {
                    SectionLabel(label: "Often Billed Together")
                }
            }
            if !filtered(others).isEmpty {
                Section {
                    ForEach(filtered(others)) { row($0, bills: bills) }
                } header: {
                    SectionLabel(label: "Also Billed With")
                }
            }
            if candidates.isEmpty && kept.isEmpty {
                Section {
                    Text("Nothing in your library bills anyone beside \(group) yet.")
                        .scalingFont(size: 13)
                        .foregroundStyle(.secondary)
                        .listRowBackground(Color.panelFill)
                }
            }
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        // Picking is all this list is for, so it is picking from the start.
        .pickingEditMode(true)
        .washBackground()
        .searchable(text: $query)
        .navigationTitle(Text(verbatim: group))
        .navigationSubtitle(Text("^[\(selection.count) member](inflect: true)"))
        .navigationBarTitleDisplayMode(.inline)
        .padNavigationBarOnMac()
        .toolbar {
            if !isPushed {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", systemImage: "xmark") {
                        if isChanged { isConfirmingDiscard = true } else { close() }
                    }
                    .tint(.primary)
                    .keyboardShortcut(.cancelAction)
                    .confirmationDialog("Discard your changes?", isPresented: $isConfirmingDiscard,
                                        titleVisibility: .visible) {
                        Button("Discard Changes", role: .destructive) { close() }
                        Button("Keep Editing", role: .cancel) {}
                    }
                }
            }
            ToolbarItem(placement: .confirmationAction) {
                Button(role: .confirm) { save(order: (proposed ?? []) + candidates.map(\.name)) }
            }
            if !suggestedNames.isEmpty && !suggestedNames.isSubset(of: selection) {
                ToolbarItem(placement: .bottomBar) {
                    Button("Pick Suggested") {
                        withAnimation(.snappy) { selection.formUnion(suggestedNames) }
                    }
                }
            }
        }
        .interactiveDismissDisabled(isChanged)
        .onAppear {
            held = store.performerGroups.group(named: group)?.members ?? []
            initial = Set(held.isEmpty ? guess(from: self.candidates) : held)
            selection = initial
        }
    }

    private var candidates: [GroupCandidate] {
        store.performerGroups.candidates(for: group, in: events)
    }

    /// Who is likely in it: who its suggestion named, or those billed beside
    /// it on half the bills it shares with anybody.
    private func guess(from candidates: [GroupCandidate]) -> [String] {
        if let proposed { return proposed }
        let shared = PerformerGroups.sharedBills(of: group, in: events)
        return PerformerGroups.suggested(candidates, of: shared).map(\.name)
    }

    /// Whether the sheet opened on a guess rather than on who is in it.
    private var isGuess: Bool { held.isEmpty && !initial.isEmpty }

    private var heading: some View {
        // A group is never in another (``PerformerGroups``): said before a
        // member's own page makes them one by a stray tap.
        let inGroups = store.performerGroups.groups(of: group)
        return VStack(alignment: .leading, spacing: 6) {
            Text("Who is in \(group)?")
                .scalingFont(size: 20, weight: .bold)
            Text("Eventernote doesn't say who is in a group, so pick them from the names billed beside it. Counts of performers then take the group and its members once: by group or by member, as Performer Groups is set.")
                .scalingFont(size: 13)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            if isGuess {
                Text("The names billed beside it most often are picked. Check them, then tap Done.")
                    .scalingFont(size: 13)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if !inGroups.isEmpty {
                Text("\(group) is a member of \(inGroups.formatted(.list(type: .and))). Picking members for it takes it out.")
                    .scalingFont(size: 13)
                    .foregroundStyle(.orange)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func row(_ candidate: GroupCandidate, bills: Int) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(verbatim: candidate.name)
                .scalingFont(size: 15, weight: .medium)
                .lineLimit(1)
            Group {
                if candidate.together > 0 {
                    Text("On \(candidate.together) of its \(bills) bills")
                } else {
                    Text("Not billed beside it in your library")
                }
            }
            .scalingFont(size: 12)
            .monospacedDigit()
            .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, 2)
        .pickedByClickOnMac(true, isPicked: selection.contains(candidate.name)) {
            selection.toggle(candidate.name)
        }
        .listRowBackground(Color.panelFill)
    }

    private func filtered(_ candidates: [GroupCandidate]) -> [GroupCandidate] {
        let query = query.trimmingCharacters(in: .whitespaces)
        guard !query.isEmpty else { return candidates }
        return candidates.filter { $0.name.localizedStandardContains(query) }
    }

    /// How many of the events bill the group: what each name's count is out of.
    private var billCount: Int {
        Set(events.filter { $0.performers.contains { $0.name == group } }.map(\.id)).count
    }

    private var isChanged: Bool { selection != initial }

    /// Keeps the pick: who was in it already in their order, then the rest
    /// most billed beside it first.
    private func save(order: [String]) {
        let picked = held.filter(selection.contains)
            + order.filter { selection.contains($0) && !held.contains($0) }
        let rest = selection.subtracting(picked).sorted()
        store.setMembers(picked + rest, of: group)
        close()
    }
}
