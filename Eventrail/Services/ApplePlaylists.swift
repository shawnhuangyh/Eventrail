import Foundation
import MusicKit
import Observation
import os

/// The playlists in Apple Music that events' set lists link to.
///
/// Read as the reader opens an event that has one, and only once they have
/// allowed it: the system asks as they add a playlist or first open one, never
/// before. What comes back is held in memory and never written down — the
/// record keeps the link alone (``SetList``).
@Observable
final class ApplePlaylists {
    static let shared = ApplePlaylists()

    enum State {
        case read(ApplePlaylist)
        /// Not read yet, or not allowed to be until the reader is asked.
        case waiting
        /// Could not be read the last time, or the reader said no.
        case unavailable
    }

    private static let log = Logger(subsystem: "moe.shawn.Eventrail", category: "playlists")
    /// How long one read stands: a promoter may still be filling it in.
    private static let window: TimeInterval = 60 * 60
    /// More than any show plays, so a playlist of everything is not read whole.
    private nonisolated static let mostSongs = 300

    /// Whether the reader lets the app read Apple Music.
    private(set) var access = MusicAuthorization.currentStatus

    private var known: [ApplePlaylistLink: (playlist: ApplePlaylist, read: Date)] = [:]
    private var unanswered: Set<ApplePlaylistLink> = []

    private init() {}

    func state(of link: ApplePlaylistLink) -> State {
        if let held = known[link] { return .read(held.playlist) }
        switch access {
        case .authorized: return unanswered.contains(link) ? .unavailable : .waiting
        case .notDetermined: return .waiting
        default: return .unavailable
        }
    }

    /// The playlist, where it has been read.
    func playlist(at link: ApplePlaylistLink) -> ApplePlaylist? { known[link]?.playlist }

    /// Has the system ask the reader, where it never has.
    func askForAccess() async {
        access = await MusicAuthorization.request()
    }

    /// Reads a playlist, unless it was read a moment ago. One that cannot be
    /// read again stays as it was.
    func read(_ link: ApplePlaylistLink) async {
        // Settings may have changed it since.
        let allowed = MusicAuthorization.currentStatus
        if allowed != access { access = allowed }
        guard access == .authorized else { return }
        if let held = known[link], held.read.addingTimeInterval(Self.window) > .now { return }
        do {
            let playlist = try await Self.ask(for: link)
            unanswered.remove(link)
            known[link] = (playlist, .now)
        } catch {
            // A page closed while it was asking says nothing about the answer.
            guard !Task.isCancelled else { return }
            Self.log.error("playlist → \(error, privacy: .public)")
            unanswered.insert(link)
        }
    }

    /// Asks the catalog the link is to rather than the reader's own country's,
    /// which may leave out songs that are not sold there.
    @concurrent
    private nonisolated static func ask(for link: ApplePlaylistLink) async throws -> ApplePlaylist {
        let storefront = if let named = link.storefront { named } else { try await MusicDataRequest.currentCountryCode }
        let request = MusicDataRequest(urlRequest: URLRequest(url: link.address(in: storefront)))
        guard let playlist = try ApplePlaylist.playlist(in: try await request.response().data) else {
            throw URLError(.resourceUnavailable)
        }
        var tracks = playlist.tracks ?? []
        while tracks.hasNextBatch, tracks.count < mostSongs, let more = try await tracks.nextBatch() {
            tracks += more
        }
        return ApplePlaylist(playlist, tracks: tracks)
    }
}
