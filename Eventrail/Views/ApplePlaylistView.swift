import MusicKit
import SwiftUI

/// The songs of a set list kept as a playlist in Apple Music, on a sheet over
/// the event's: the playlist's cover and name, then every song in the order it
/// was played. Playing them is Music's, which the button at its foot opens.
///
/// Opened before the reader has said whether Eventrail may read Apple Music —
/// on a second device, or for a playlist out of a QR code — it has them asked.
struct ApplePlaylistView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL

    let link: ApplePlaylistLink

    /// Counted up as the reader asks again.
    @State private var attempt = 0
    @State private var isReading = false

    private var playlists: ApplePlaylists { .shared }

    var body: some View {
        NavigationStack {
            content
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .washBackground()
                .safeAreaInset(edge: .bottom) { foot }
                .navigationTitle("Set List")
                .navigationBarTitleDisplayMode(.inline)
                .padNavigationBarOnMac()
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Close", systemImage: "xmark") { dismiss() }
                            .tint(.primary)
                            .keyboardShortcut(.cancelAction)
                    }
                }
        }
        .opensFromOutside()
        .task(id: attempt) {
            isReading = true
            defer { isReading = false }
            // Says what they answered, where they have been asked.
            await playlists.askForAccess()
            await playlists.read(link)
        }
    }

    @ViewBuilder
    private var content: some View {
        switch playlists.state(of: link) {
        case .read(let playlist):
            page(playlist)
        case .waiting:
            ProgressView()
        case .unavailable:
            if playlists.access != .authorized {
                noAccess
            } else if isReading {
                ProgressView()
            } else {
                notAvailable
            }
        }
    }

    // MARK: - The playlist

    private func page(_ playlist: ApplePlaylist) -> some View {
        ScrollView {
            VStack(spacing: 22) {
                header(playlist)
                LazyVStack(spacing: 0) {
                    ForEach(Array(playlist.songs.enumerated()), id: \.offset) { index, song in
                        row(song, number: index + 1)
                            .overlay(alignment: .top) {
                                if index > 0 { Divider().padding(.leading, 49) }
                            }
                    }
                }
                .padding(.vertical, 4)
                .panel(cornerRadius: 22)
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 24)
        }
    }

    private func header(_ playlist: ApplePlaylist) -> some View {
        VStack(spacing: 14) {
            PlaylistCover(artwork: playlist.artwork, width: 168, cornerRadius: 18)
            VStack(spacing: 4) {
                Text(verbatim: playlist.name)
                    .scalingFont(size: 20, weight: .bold)
                    .textSelection(.enabled)
                if let curator = playlist.curator {
                    Text(verbatim: curator)
                        .scalingFont(size: 14, weight: .medium)
                        .foregroundStyle(.secondary)
                }
                Text("^[\(playlist.songs.count) song](inflect: true)")
                    .scalingFont(size: 13)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
            .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }

    private func row(_ song: ApplePlaylist.Song, number: Int) -> some View {
        HStack(spacing: 11) {
            Text(verbatim: "\(number)")
                .scalingFont(size: 13, weight: .semibold)
                .monospacedDigit()
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .frame(width: 24)
            PlaylistCover(artwork: song.artwork, width: 42, cornerRadius: 8)
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: song.title)
                    .scalingFont(size: 15, weight: .semibold)
                    .lineLimit(2)
                Text(verbatim: song.artist)
                    .scalingFont(size: 12.5)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
        .accessibilityElement(children: .combine)
    }

    // MARK: - Nothing to show

    private var noAccess: some View {
        ContentUnavailableView {
            Label("No Access to Apple Music", systemImage: "music.note.list")
        } description: {
            Text("Eventrail isn't allowed to read Apple Music. You can allow it in Settings.")
        } actions: {
            // A Mac keeps the switch in System Settings, which this can't open.
            if !isMac {
                Button("Open Settings") { openURL(URL(string: UIApplication.openSettingsURLString)!) }
                    .buttonStyle(.bordered)
            }
        }
    }

    private var notAvailable: some View {
        ContentUnavailableView {
            Label("Playlist Not Available", systemImage: "music.note.list")
        } description: {
            Text("It may no longer be shared, or this device may be offline.")
        } actions: {
            Button("Try Again") { attempt += 1 }
                .buttonStyle(.bordered)
        }
    }

    private var foot: some View {
        Link(destination: link.page) {
            Text("Open in Apple Music")
                .font(.system(size: 16, weight: .semibold))
                .frame(maxWidth: .infinity)
                .frame(height: 52)
                .foregroundStyle(.white)
                .background(Color.brandTint, in: .capsule)
                .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 16)
        .padding(.bottom, 8)
    }
}

/// A playlist's cover or a song's, or a note where it has none.
struct PlaylistCover: View {
    let artwork: Artwork?
    let width: CGFloat
    let cornerRadius: CGFloat

    var body: some View {
        Group {
            if let artwork {
                ArtworkImage(artwork, width: width, height: width)
            } else {
                Image(systemName: "music.note.list")
                    .font(.system(size: width * 0.4, weight: .semibold))
                    .foregroundStyle(Color.brandTint)
                    .frame(width: width, height: width)
                    .background(Color.brandTint.opacity(0.09))
            }
        }
        .clipShape(.rect(cornerRadius: cornerRadius, style: .continuous))
        .accessibilityHidden(true)
    }
}
