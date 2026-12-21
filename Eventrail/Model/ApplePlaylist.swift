import Foundation
import MusicKit

/// A ``SetList``'s link, where it is one to a public playlist in Apple Music.
///
/// Told by the address alone, so nothing about a set list is kept but its link:
/// one pasted by the reader and one out of a QR code read the same.
nonisolated struct ApplePlaylistLink: Hashable, Identifiable, Sendable {
    /// The playlist's own name for itself (`pl.…`), the same in every country.
    let id: String
    /// The country whose catalog the link is to, as a link writes it (`jp`).
    /// Nil where it names none.
    let storefront: String?
    /// The link with nothing after its path: one copied from Music can carry
    /// the language it was copied in and who is credited for it.
    let page: URL

    /// Nil for any other page, Apple Music's among them: an album, or a
    /// playlist in somebody's own library (`p.…`), which nobody else can open.
    init?(_ link: URL) {
        guard let host = link.host()?.lowercased(),
              host == "music.apple.com" || host.hasSuffix(".music.apple.com")
        else { return nil }
        let path = link.pathComponents.filter { $0 != "/" }
        guard let kind = path.firstIndex(of: "playlist"), kind <= 1, path.count > kind + 1,
              let id = path.last, id.hasPrefix("pl."), id.count > 3,
              id.unicodeScalars.allSatisfy(Self.idCharacters.contains),
              var parts = URLComponents(url: link, resolvingAgainstBaseURL: false)
        else { return nil }
        parts.query = nil
        parts.fragment = nil
        guard let page = parts.url else { return nil }
        let country = kind == 1 ? path[0].lowercased() : ""
        self.id = id
        self.page = page
        storefront = country.count == 2 && country.allSatisfy { $0.isASCII && $0.isLetter } ? country : nil
    }

    private static let idCharacters = CharacterSet(
        charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789.-_")

    /// Where Apple Music's catalog for `storefront` answers for the playlist,
    /// its songs along with it. Asked through MusicKit only.
    func address(in storefront: String) -> URL {
        URL(string: "https://api.music.apple.com/v1/catalog/\(storefront)/playlists/\(id)")!
    }
}

nonisolated extension Tracking {
    /// The set lists that are playlists in Apple Music, in the reader's order.
    /// One pasted twice, in two countries say, is one playlist.
    var playlists: [ApplePlaylistLink] {
        var held: Set<String> = []
        return setLists
            .compactMap { ApplePlaylistLink($0.link) }
            .filter { held.insert($0.id).inserted }
    }
}

/// A playlist as Apple Music has it: what ``ApplePlaylistView`` shows, and what
/// the Passport counts songs over (``HeardSongs``).
nonisolated struct ApplePlaylist: Sendable {
    nonisolated struct Song: Sendable {
        let title: String
        let artist: String
        let artwork: Artwork?
        /// Its page in Apple Music.
        let page: URL?
        /// The recording's own number, the same in every country's catalog —
        /// where a title and an artist may be written in another language.
        let recording: String?
        /// What it is told apart from other songs by, whichever version this
        /// one is (``SongName/key(title:artist:)``).
        let key: String

        init(title: String, artist: String, artwork: Artwork? = nil, page: URL? = nil, recording: String? = nil) {
            self.title = title
            self.artist = artist
            self.artwork = artwork
            self.page = page
            self.recording = recording
            key = SongName.key(title: title, artist: artist)
        }
    }

    let name: String
    let curator: String?
    let artwork: Artwork?
    /// In the playlist's order, which is the order they were played in. One
    /// played twice is in it twice.
    let songs: [Song]
}

nonisolated extension ApplePlaylist {
    /// `tracks` in place of the playlist's own, which are only its first
    /// hundred.
    init(_ playlist: Playlist, tracks: MusicItemCollection<Track>? = nil) {
        let songs = (tracks ?? playlist.tracks ?? []).map {
            Song(title: $0.title, artist: $0.artistName, artwork: $0.artwork, page: $0.url, recording: $0.isrc)
        }
        // One somebody made for themselves may have no cover of its own.
        self.init(name: playlist.name, curator: playlist.curatorName,
                  artwork: playlist.artwork ?? songs.lazy.compactMap(\.artwork).first, songs: songs)
    }

    /// The playlist in an answer from ``ApplePlaylistLink/address(in:)``, which
    /// is a collection whole: its `data` alone does not decode as one.
    static func playlist(in answer: Data) throws -> Playlist? {
        try JSONDecoder().decode(MusicItemCollection<Playlist>.self, from: answer).first
    }
}
