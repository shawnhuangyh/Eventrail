import Foundation
import MusicKit
import Observation
import os

/// The playlists in Apple Music that events' set lists link to.
///
/// Read as the reader opens an event that has one, On This Day on a day one
/// comes round, or the Passport or My Events' Past, which count the songs on
/// all of them (``HeardSongs``) — and only once they have allowed it: the system asks as they add a playlist,
/// first open one or tap Allow Access on the Passport, never before. What
/// comes back is held in memory and never written down — the record keeps the
/// link alone (``SetList``).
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
    /// The same where songs are counted, over every one at once: those shows
    /// are over, and their playlists all but settled.
    private static let countingWindow: TimeInterval = 24 * 60 * 60
    /// How many are asked for at a time to count on.
    private static let abreast = 4
    /// More than any show plays, so a playlist of everything is not read whole.
    private nonisolated static let mostSongs = 300

    /// Whether the reader lets the app read Apple Music.
    private(set) var access = MusicAuthorization.currentStatus

    /// Counted up as a playlist comes in, for whoever keeps what it worked out
    /// from them.
    private(set) var revision = 0

    private var known: [ApplePlaylistLink: (playlist: ApplePlaylist, read: Date)] = [:]
    private var unanswered: Set<ApplePlaylistLink> = []
    /// The ones Apple Music says are not there, rather than ones it could not
    /// be asked about.
    private var missing: Set<ApplePlaylistLink> = []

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

    /// Whether Apple Music has said what the playlist holds, or that there is
    /// no such playlist.
    func hasAnswer(for link: ApplePlaylistLink) -> Bool { known[link] != nil || missing.contains(link) }

    /// Has the system ask the reader, where it never has.
    func askForAccess() async {
        access = await MusicAuthorization.request()
    }

    /// Reads a playlist, unless it was read a moment ago. One that cannot be
    /// read again stays as it was.
    func read(_ link: ApplePlaylistLink) async {
        await read(link, within: Self.window)
    }

    /// Reads the playlists songs are counted on, a few at a time, and
    /// no further once Apple Music says it has been asked too much.
    func read(all links: [ApplePlaylistLink]) async {
        var due = links[...]
        await withTaskGroup(of: Bool.self) { group in
            for link in due.prefix(Self.abreast) {
                group.addTask { await self.read(link, within: Self.countingWindow) }
            }
            due = due.dropFirst(Self.abreast)
            for await isWelcome in group {
                guard isWelcome, !Task.isCancelled else { due = []; continue }
                if let link = due.popFirst() {
                    group.addTask { await self.read(link, within: Self.countingWindow) }
                }
            }
        }
    }

    /// Reads a playlist, unless it was read within `window`. False where Apple
    /// Music wants to be asked nothing more for now.
    @discardableResult
    private func read(_ link: ApplePlaylistLink, within window: TimeInterval) async -> Bool {
        // Settings may have changed it since.
        let allowed = MusicAuthorization.currentStatus
        if allowed != access { access = allowed }
        guard access == .authorized else { return false }
        if let held = known[link], held.read.addingTimeInterval(window) > .now { return true }
        do {
            let playlist = try await Self.ask(for: link)
            unanswered.remove(link)
            missing.remove(link)
            known[link] = (playlist, .now)
            revision += 1
            return true
        } catch {
            // A page closed while it was asking says nothing about the answer.
            guard !Task.isCancelled else { return false }
            Self.log.error("playlist → \(error, privacy: .public)")
            unanswered.insert(link)
            let status = (error as? MusicDataRequest.Error)?.status
            if status == 404 || (error as? URLError)?.code == .resourceUnavailable { missing.insert(link) }
            return status != 429 && status != 503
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
