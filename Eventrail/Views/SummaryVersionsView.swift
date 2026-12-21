import SwiftUI

/// The way onto the 概要 of two versions of an event's page, from the later
/// one's card on its Edit History.
struct SummaryVersionsLink: Hashable {
    let event: Event
    /// ``PageVersion/id`` of each.
    let from: Date
    let to: Date
}

/// The 概要 of one version of an event's page against a later one's, line by
/// line (``SummaryDiff``) — any two of those this device has read, picked over
/// it. Opens on the two its Edit History card stands between.
struct SummaryVersionsView: View {
    @Environment(EventStore.self) private var store

    private let event: Event
    @State private var from: Date
    @State private var to: Date

    init(link: SummaryVersionsLink) {
        event = link.event
        _from = State(initialValue: link.from)
        _to = State(initialValue: link.to)
    }

    var body: some View {
        let versions = store.editHistory(of: event)?.versions ?? []
        let edits = edits(among: versions)
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                pickers(versions)
                if let edits {
                    // Folds opened on one pair are not the next pair's.
                    SummaryDiff(edits: edits)
                        .id([from, to])
                } else {
                    Text("The overview is the same in both versions.")
                        .scalingFont(size: 13)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(16)
                        .panel(cornerRadius: 20)
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 10)
            .padding(.bottom, 24)
        }
        .washBackground()
        .navigationTitle("Overview")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if let edits {
                ToolbarItem(placement: .subtitle) { counts(edits) }
            }
        }
    }

    private func edits(among versions: [PageVersion]) -> SummaryEdits? {
        guard let was = versions.first(where: { $0.id == from }),
              let now = versions.first(where: { $0.id == to }) else { return nil }
        return SummaryEdits(from: was.summary, to: now.summary)
    }

    /// "+3 −1 · 1 line changed": the lines in and out, and how many of them
    /// are one line rewritten.
    private func counts(_ edits: SummaryEdits) -> some View {
        HStack(spacing: 4) {
            SummaryEditCounts(summary: edits)
                .fontWeight(.semibold)
            if edits.rewritten > 0 {
                Text(verbatim: "·")
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
                Text("^[\(edits.rewritten) line](inflect: true) changed")
                    .foregroundStyle(.secondary)
            }
        }
        .font(.system(size: 11.5, weight: .medium))
        .monospacedDigit()
    }

    // MARK: - Which two

    /// From one version to a later one, each a menu of those it can be: From
    /// never reaches To, so the diff always reads forward in time.
    private func pickers(_ versions: [PageVersion]) -> some View {
        HStack(spacing: 8) {
            picker(Text("diff.from"), name: Text("From Version"), tint: .diffRemoved, selection: $from,
                   among: versions.filter { $0.id < to }, latest: versions.last?.id)
            Image(systemName: "arrow.right")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.tertiary)
                .accessibilityHidden(true)
            picker(Text("diff.to"), name: Text("To Version"), tint: .diffAdded, selection: $to,
                   among: versions.filter { $0.id > from }, latest: versions.last?.id)
        }
    }

    private func picker(_ label: Text, name: Text, tint: Color, selection: Binding<Date>,
                        among versions: [PageVersion], latest: Date?) -> some View {
        Menu {
            Picker(selection: selection) {
                // Newest first, as the history lists them.
                ForEach(versions.reversed()) { version in
                    title(of: version.id, latest: latest).tag(version.id)
                }
            } label: {
                name
            }
            .pickerStyle(.inline)
            .labelsHidden()
        } label: {
            VStack(alignment: .leading, spacing: 2) {
                label
                    .textCase(.uppercase)
                    .kerning(0.4)
                    .scalingFont(size: 10, weight: .bold)
                    .foregroundStyle(tint)
                title(of: selection.wrappedValue, latest: latest)
                    .scalingFont(size: 13.5, weight: .semibold)
                    .monospacedDigit()
                    .foregroundStyle(Color.primary)
                    .minimumScaleFactor(0.7)
            }
            .lineLimit(1)
            .padding(.horizontal, 14)
            .padding(.vertical, 6)
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            .contentShape(.rect(cornerRadius: 16, style: .continuous))
        }
        .buttonStyle(.plain)
        .panel(cornerRadius: 16)
        .accessibilityLabel(name)
        .accessibilityValue(title(of: selection.wrappedValue, latest: latest))
    }

    private func title(of version: Date, latest: Date?) -> Text {
        let moment = VersionText.moment(version)
        return version == latest ? Text("\(moment) · \(Text("Latest"))") : Text(verbatim: moment)
    }
}

#if DEBUG
#Preview {
    let store = EventStore.previewWithEdits
    let event = PreviewData.events[0]
    if let versions = store.editHistory(of: event)?.versions, versions.count > 1 {
        NavigationStack {
            SummaryVersionsView(link: SummaryVersionsLink(event: event, from: versions[versions.count - 2].id,
                                                          to: versions[versions.count - 1].id))
        }
        .library(store)
    }
}
#endif
