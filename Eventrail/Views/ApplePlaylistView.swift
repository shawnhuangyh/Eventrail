import MusicKit
import SwiftUI

/// The songs of a set list kept as a playlist in Apple Music, on a sheet over
/// the event's (``SetListPage``), each opening the events it was heard at.
/// Playing them is Music's, which the button at its foot opens.
///
/// Opened before the reader has said whether Eventrail may read Apple Music —
/// on a second device, or for a playlist out of a QR code — it has them asked.
struct ApplePlaylistView: View {
    @Environment(EventStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL

    let event: Event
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
                .safeAreaInset(edge: .bottom) {
                    // At the foot of the songs, where there are any.
                    if playlists.playlist(at: link) == nil {
                        OpenInAppleMusic(page: link.page)
                            .padding(.horizontal, 16)
                            .padding(.bottom, 8)
                    }
                }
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
                .venueDestination()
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
            SetListsReader(events: heardBy) { reading in
                SetListPage(event: event, link: link, playlist: playlist, reading: reading)
            }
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

    /// The events whose set lists say where else the reader heard these songs:
    /// every one they went to, those since this one too, so that a song opens
    /// the same history here as on the Passport. None where they did not go to
    /// this one, and its songs are only listed.
    private var heardBy: [Event] {
        guard store.hasAttended(event) else { return [] }
        return store.library.past.filter(store.hasAttended)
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
}

/// A set list's songs, in the order they were played: the playlist's cover and
/// name over them, and — where the reader went — how many they had never heard
/// live before, which those are, and which time it was for each of the rest.
///
/// Numbered as Songs Heard counts (``HeardSongs``): one played again at the
/// encore is the next time, and an event with no set list kept says nothing.
/// A song counted opens what its row there does (``AttendedHistoryView``).
private struct SetListPage: View {
    /// Which clock the day is printed on — see ``TimeDisplay``.
    @AppStorage(TimeDisplay.storageKey) private var timeDisplay = TimeDisplay.venue

    let event: Event
    let link: ApplePlaylistLink
    let playlist: ApplePlaylist
    let reading: SetListsReading

    @State private var showsFirstsOnly = false

    /// Each song as it was counted, once every set list it is counted over has
    /// been read: with an earlier one still to come, a song the reader knows
    /// would pass for a new one.
    private var hearings: [KeptSetLists.Hearing]? {
        guard !reading.isReading,
              let hearings = reading.setLists.hearings(on: link, at: event, in: reading.heard),
              hearings.count == playlist.songs.count
        else { return nil }
        return hearings
    }

    var body: some View {
        let hearings = self.hearings
        let times = hearings?.map(\.time)
        let firsts = times?.count { $0 == 1 } ?? 0
        // Nothing to pick between where they were all new, or none was.
        let offersFirsts = firsts > 0 && firsts < playlist.songs.count
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                header
                if times != nil || reading.isReading {
                    tally(firsts: times == nil ? nil : firsts, picks: offersFirsts)
                }
                songs(hearings, firstsOnly: showsFirstsOnly && offersFirsts)
                OpenInAppleMusic(page: link.page)
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 24)
        }
        .animation(.snappy, value: times)
    }

    private var header: some View {
        HStack(spacing: 14) {
            PlaylistCover(artwork: playlist.artwork, width: 84, cornerRadius: 14)
                .shadow(color: .black.opacity(0.12), radius: 9, y: 6)
            VStack(alignment: .leading, spacing: 4) {
                Text(verbatim: playlist.name)
                    .scalingFont(size: 17, weight: .bold)
                    .textSelection(.enabled)
                Text(verbatim: "\(event.shown(on: timeDisplay).dayLine) · \(event.venue)")
                    .scalingFont(size: 12.5)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .accessibilityElement(children: .combine)
    }

    // MARK: - How much of it was new

    /// How many songs there are, and how many of them were new: two tiles
    /// that also pick which are listed, where there is a choice. `firsts` is
    /// nil while the songs are being counted.
    private func tally(firsts: Int?, picks: Bool) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                TallyTile(symbol: "music.note.list", label: Text("Songs"),
                          isOn: picks && !showsFirstsOnly,
                          pick: picks ? { show(firstsOnly: false) } : nil) {
                    Text(playlist.songs.count.formatted())
                }
                TallyTile(symbol: "sparkles", label: Text("First heard here"),
                          isOn: picks && showsFirstsOnly, isTinted: true,
                          pick: picks ? { show(firstsOnly: true) } : nil) {
                    if let firsts {
                        Text(verbatim: firsts > 0 ? "+\(firsts.formatted())" : firsts.formatted())
                            .contentTransition(.numericText())
                    } else {
                        ProgressView()
                            .controlSize(.small)
                    }
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            if !reading.isReading, reading.unread > 0 {
                Text("^[\(reading.unread) set list](inflect: true) couldn't be read")
                    .scalingFont(size: 12)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 4)
            }
        }
    }

    private func show(firstsOnly: Bool) {
        withAnimation(.snappy) { showsFirstsOnly = firstsOnly }
    }

    // MARK: - The songs

    private func songs(_ hearings: [KeptSetLists.Hearing]?, firstsOnly: Bool) -> some View {
        let rows = Array(playlist.songs.enumerated()).filter { !firstsOnly || hearings?[$0.offset].time == 1 }
        return LazyVStack(spacing: 0) {
            ForEach(rows, id: \.offset) { index, song in
                let isTop = index == rows.first?.offset
                link(song, number: index + 1, hearing: hearings?[index],
                     inset: EdgeInsets(top: isTop ? 13 : 9, leading: 14,
                                       bottom: index == rows.last?.offset ? 13 : 9, trailing: 14))
                    .overlay(alignment: .top) {
                        // From the cover on, under the numbers' column.
                        if !isTop { Divider().padding(.leading, 49) }
                    }
            }
        }
        // A new song's wash runs to the card's edge, and round its corners.
        .clipShape(.rect(cornerRadius: 22, style: .continuous))
        .panel(cornerRadius: 22)
    }

    /// A song's row, opening the events it was heard at once it has been
    /// counted: until then, and where the reader did not go, there are none.
    @ViewBuilder
    private func link(_ song: ApplePlaylist.Song, number: Int, hearing: KeptSetLists.Hearing?,
                      inset: EdgeInsets) -> some View {
        if let hearing {
            NavigationLink(value: AttendedLink(hearing.song, scope: .allTime)) {
                row(song, number: number, time: hearing.time, inset: inset)
            }
            .buttonStyle(.plain)
            .accessibilityHint("Shows the events you went to")
        } else {
            row(song, number: number, time: nil, inset: inset)
        }
    }

    private func row(_ song: ApplePlaylist.Song, number: Int, time: Int?, inset: EdgeInsets) -> some View {
        let isFirst = time == 1
        return HStack(spacing: 11) {
            Text(verbatim: "\(number)")
                .scalingFont(size: 13, weight: .semibold)
                .monospacedDigit()
                .foregroundStyle(isFirst ? AnyShapeStyle(Color.brandTint) : AnyShapeStyle(.secondary))
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .frame(width: 24)
            PlaylistCover(artwork: song.artwork, width: 44, cornerRadius: 8)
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
            if isFirst {
                FirstHeardTag(label: Text("First", comment: "On a set list's song: the first time the reader heard it live."))
            } else if let time {
                Self.nth(time)
                    .scalingFont(size: 12, weight: .medium)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .fixedSize()
            }
            if time != nil { RowChevron() }
        }
        .padding(inset)
        .background(isFirst ? Color.brandTint.opacity(0.07) : .clear)
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
    }

    /// 2nd time, 3rd time: English alone has four endings, and every other
    /// language the app speaks has one word for them all.
    private static func nth(_ time: Int) -> Text {
        switch (time % 10, time % 100) {
        case (_, 11...13): Text("\(time)th time")
        case (1, _): Text("\(time)st time")
        case (2, _): Text("\(time)nd time")
        case (3, _): Text("\(time)rd time")
        default: Text("\(time)th time")
        }
    }
}

/// One of a set list's two counts, over its songs: filled where it is the one
/// they are listed by, and a button where there is a choice of two.
private struct TallyTile<Value: View>: View {
    let symbol: String
    let label: Text
    let isOn: Bool
    /// Coloured as a song first heard is: the count of those.
    var isTinted = false
    /// Nil where there is nothing to pick between.
    let pick: (() -> Void)?
    @ViewBuilder let value: Value

    var body: some View {
        if let pick {
            Button(action: pick) { face }
                .buttonStyle(.plain)
                .accessibilityAddTraits(isOn ? .isSelected : [])
        } else {
            face
        }
    }

    private var face: some View {
        HStack(spacing: 11) {
            Image(systemName: symbol)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(isOn ? Color.white : Color.brandTint)
                .frame(width: 34, height: 34)
                .background(isOn ? Color.white.opacity(0.18) : Color.brandTint.opacity(0.12), in: .circle)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                value
                    .font(.system(size: 20, weight: .bold))
                    .monospacedDigit()
                    .foregroundStyle(isOn ? Color.white : isTinted ? Color.firstHeard : Color.primary)
                    .tint(isOn ? Color.white : nil)
                    .frame(height: 24)
                label
                    .font(.system(size: 11.5, weight: .semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    .foregroundStyle(isOn ? AnyShapeStyle(Color.white.opacity(0.85)) : AnyShapeStyle(.secondary))
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .frame(maxHeight: .infinity)
        .background {
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(Color.firstHeard)
                .opacity(isOn ? 1 : 0)
        }
        .panel(cornerRadius: 20)
        .contentShape(.rect(cornerRadius: 20, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}

private struct OpenInAppleMusic: View {
    let page: URL

    var body: some View {
        Link(destination: page) {
            HStack(spacing: 8) {
                Image(systemName: "play.fill")
                    .font(.system(size: 14))
                    .accessibilityHidden(true)
                Text("Open in Apple Music")
                    .font(.system(size: 16, weight: .semibold))
            }
            .frame(maxWidth: .infinity)
            .frame(height: 50)
            .foregroundStyle(.white)
            .background(Color.appleMusic, in: .capsule)
            .contentShape(.capsule)
        }
        .buttonStyle(.plain)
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
