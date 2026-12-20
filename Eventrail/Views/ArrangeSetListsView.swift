import SwiftUI

/// The order an event's set lists stand in, dragged into by hand (Shawn): from
/// the menu on any of their rows, once there are two (``EventPlanCard``) — the
/// first night's before the second's, or the playlist before the page. Written
/// down as each is dropped (``EventStore/arrangeSetLists(_:on:)``); one added
/// since stands last.
struct ArrangeSetListsView: View {
    @Environment(EventStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    let event: Event

    var body: some View {
        // The record is a kept copy, which draws nothing again by itself: the
        // next drag has to start from where the last one left them.
        _ = store.revision
        let setLists = store.tracking(for: event).setLists
        let details = QRCodeLink.details(of: setLists.map(\.link))
        return NavigationStack {
            List {
                ForEach(Array(zip(setLists, details)), id: \.0.id) { setList, detail in
                    row(setList, detail: detail)
                        .listRowBackground(Color.panelFill)
                }
                .onMove { offsets, destination in
                    var ids = setLists.map(\.id)
                    ids.move(fromOffsets: offsets, toOffset: destination)
                    store.arrangeSetLists(ids, on: event)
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
                        .keyboardShortcut(.cancelAction)
                }
            }
        }
        .presentationDetents([.medium, .large])
        .opensFromOutside()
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
