import SwiftUI

/// The order an event's set lists stand in, dragged into by hand (Shawn): from
/// the menu on any of their rows, once there are two of a kind
/// (``EventPlanCard``) — the first night's before the second's. The playlists
/// and the pages are listed apart, as on the card, each in its own order.
/// Written down as each is dropped (``EventStore/arrangeSetLists(_:on:)``),
/// the playlists first; one added since stands last.
struct ArrangeSetListsView: View {
    @Environment(EventStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    let event: Event

    var body: some View {
        // The record is a kept copy, which draws nothing again by itself: the
        // next drag has to start from where the last one left them.
        _ = store.revision
        let setLists = store.tracking(for: event).setLists
        let details = Dictionary(zip(setLists.map(\.id), QRCodeLink.details(of: setLists.map(\.link))),
                                 uniquingKeysWith: { first, _ in first })
        let playlists = setLists.filter { ApplePlaylistLink($0.link) != nil }
        let pages = setLists.filter { ApplePlaylistLink($0.link) == nil }
        return NavigationStack {
            List {
                if !playlists.isEmpty {
                    Section {
                        rows(playlists, details: details) { store.arrangeSetLists($0 + pages.map(\.id), on: event) }
                    } header: {
                        Text(verbatim: "Apple Music")
                    }
                }
                if !pages.isEmpty {
                    Section("Links") {
                        rows(pages, details: details) { store.arrangeSetLists(playlists.map(\.id) + $0, on: event) }
                    }
                }
            }
            .listStyle(.insetGrouped)
            .scrollContentBackground(.hidden)
            .washBackground()
            // Always arranging: there is nothing else to do with these rows.
            .environment(\.editMode, .constant(.active))
            .navigationTitle("Arrange Set Lists")
            .navigationBarTitleDisplayMode(.inline)
            .padNavigationBarOnMac()
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done", systemImage: "checkmark") { dismiss() }
                        .tint(.solidTint)
                        .keyboardShortcut(.cancelAction)
                }
            }
        }
        .presentationDetents([.medium, .large])
        .opensFromOutside()
    }

    /// One kind's rows, dragged among themselves: `arrange` is handed their
    /// new order.
    private func rows(_ setLists: [SetList], details: [SetList.ID: String],
                      arrange: @escaping ([SetList.ID]) -> Void) -> some View {
        ForEach(setLists, id: \.id) { setList in
            row(setList, detail: details[setList.id] ?? "")
                .listRowBackground(Color.panelFill)
        }
        .onMove { offsets, destination in
            var ids = setLists.map(\.id)
            ids.move(fromOffsets: offsets, toOffset: destination)
            arrange(ids)
        }
    }

    /// A playlist by its own name, where that has been read. A page has none,
    /// and goes without the number its row has on the event's sheet, which
    /// says only where it stands.
    private func row(_ setList: SetList, detail: String) -> some View {
        let link = ApplePlaylistLink(setList.link)
        let playlist = link.flatMap { ApplePlaylists.shared.playlist(at: $0) }
        return HStack(spacing: 12) {
            PlaylistCover(artwork: playlist?.artwork, width: 40, cornerRadius: 8)
            VStack(alignment: .leading, spacing: 2) {
                Group {
                    if let playlist {
                        Text(verbatim: playlist.name)
                    } else if link != nil {
                        Text("Apple Music Playlist")
                    } else {
                        Text("Set List")
                    }
                }
                .scalingFont(size: 15, weight: .semibold)
                .lineLimit(2)
                Group {
                    if let playlist {
                        Text("Apple Music · ^[\(playlist.songs.count) song](inflect: true)")
                    } else {
                        Text(verbatim: detail)
                    }
                }
                .scalingFont(size: 12)
                .monospacedDigit()
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .truncationMode(.middle)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .accessibilityElement(children: .combine)
    }
}

/// What an event's Set List opens over its sheet.
enum SetListSheet: Hashable, Identifiable {
    /// A playlist's songs (``ApplePlaylistView``).
    case songs(ApplePlaylistLink)
    /// The order they stand in (``ArrangeSetListsView``).
    case order

    var id: Self { self }
}
