import Foundation
import MusicKit
import Testing
@testable import Eventrail

/// ``ApplePlaylistLink`` and ``ApplePlaylist``.
struct ApplePlaylistTests {
    private func link(_ text: String) -> ApplePlaylistLink? {
        URL(string: text).flatMap(ApplePlaylistLink.init)
    }

    @Test func aPlaylistsLinkIsRead() throws {
        let shared = try #require(link("https://music.apple.com/jp/playlist/some-live/pl.u-8aAVZ3ACv3dkQX"))
        #expect(shared.id == "pl.u-8aAVZ3ACv3dkQX")
        #expect(shared.storefront == "jp")
        #expect(shared.address(in: "jp").absoluteString
                == "https://api.music.apple.com/v1/catalog/jp/playlists/pl.u-8aAVZ3ACv3dkQX")

        // Named in Japanese, named not at all, and to no country.
        #expect(link("https://music.apple.com/jp/playlist/セットリスト/pl.abc")?.id == "pl.abc")
        #expect(link("https://music.apple.com/JP/playlist/pl.abc")?.storefront == "jp")
        let anywhere = try #require(link("https://music.apple.com/playlist/pl.abc"))
        #expect(anywhere.id == "pl.abc")
        #expect(anywhere.storefront == nil)
        #expect(link("https://geo.music.apple.com/jp/playlist/live/pl.abc")?.id == "pl.abc")
    }

    /// The language it was copied in and who is credited for it are no part of
    /// what is kept.
    @Test func aLinkIsKeptWithoutItsQuery() {
        #expect(link("https://music.apple.com/jp/playlist/live/pl.abc?l=en-US&at=1000#top")?.page.absoluteString
                == "https://music.apple.com/jp/playlist/live/pl.abc")
    }

    @Test(arguments: [
        "https://example.lnk.to/setlist",
        "https://music.apple.com.example.jp/jp/playlist/live/pl.abc",
        "https://notmusic.apple.com/jp/playlist/live/pl.abc",
        "https://music.apple.com/jp/album/live/1615584999?i=1615585008",
        "https://music.apple.com/jp/playlist/live",
        "https://music.apple.com/jp/playlist/live/pl.",
        // In somebody's own library, which nobody else can open.
        "https://music.apple.com/library/playlist/p.abc",
    ])
    func anyOtherPageIsNoPlaylist(_ page: String) {
        #expect(link(page) == nil)
    }

    /// As many apps share one: its name, then its link.
    @Test func aLinkIsFoundAmongWords() {
        let pasted = QRCodeLink.link(typed: "「LIVE」をApple Musicで聴こう https://music.apple.com/jp/playlist/live/pl.abc")
        #expect(pasted.flatMap(ApplePlaylistLink.init)?.id == "pl.abc")
    }

    /// What On This Day opens and Songs Heard counts: the playlists alone, in
    /// the reader's order, and one kept from two countries once.
    @Test func anEventsPlaylistsAreItsSetListsInAppleMusic() throws {
        let pages = [
            "https://example.lnk.to/setlist",
            "https://music.apple.com/jp/playlist/day-1/pl.one",
            "https://music.apple.com/jp/playlist/day-2/pl.two",
            "https://music.apple.com/hk/playlist/day-1/pl.one",
        ]
        let setLists = try pages.enumerated().map { index, page in
            SetList(link: try #require(URL(string: page)), added: Date(timeIntervalSinceReferenceDate: Double(index)))
        }
        #expect(Tracking(setLists: setLists).playlists.map(\.page.absoluteString) == [pages[1], pages[2]])
        #expect(Tracking(setLists: [setLists[0]]).playlists.isEmpty)
        #expect(Tracking().playlists.isEmpty)
    }

    // MARK: - What Apple Music answers

    /// Cut down from the answer in Apple's documentation of Get a Catalog
    /// Playlist, with made-up songs.
    private func answer(cover: Bool = true, more: Bool = false) -> Data {
        func artwork(_ name: String) -> String {
            #""artwork":{"width":1080,"height":1080,"url":"https://example.com/\#(name)/{w}x{h}bb.jpg"}"#
        }
        func song(_ id: String, _ name: String) -> String {
            """
            {"id":"\(id)","type":"songs","href":"/v1/catalog/jp/songs/\(id)","attributes":{
              \(artwork(id)),"artistName":"バンド","url":"https://music.apple.com/jp/album/a/1?i=\(id)",
              "discNumber":1,"genreNames":["アニメ"],"durationInMillis":200000,"releaseDate":"2026-01-01",
              "name":"\(name)","hasLyrics":true,"albumName":"アルバム","trackNumber":1,
              "playParams":{"id":"\(id)","kind":"song"}}}
            """
        }
        return Data("""
        {"data":[{"id":"pl.abc","type":"playlists","href":"/v1/catalog/jp/playlists/pl.abc",
          "attributes":{\(cover ? artwork("cover") + "," : "")"isChart":false,
            "url":"https://music.apple.com/jp/playlist/live/pl.abc","lastModifiedDate":"2026-04-13T19:01:51Z",
            "name":"LIVE セットリスト","playlistType":"external","curatorName":"レーベル",
            "playParams":{"id":"pl.abc","kind":"playlist","versionHash":"0"}},
          "relationships":{"tracks":{"href":"/v1/catalog/jp/playlists/pl.abc/tracks",
            \(more ? #""next":"/v1/catalog/jp/playlists/pl.abc/tracks?offset=100","# : "")
            "data":[\(song("1", "一曲目")),\(song("2", "二曲目")),\(song("1", "一曲目"))]}}}]}
        """.utf8)
    }

    /// In the order they were played, and one played again at the encore twice.
    @Test func songsAreReadInOrder() throws {
        let playlist = ApplePlaylist(try #require(try ApplePlaylist.playlist(in: answer())))
        #expect(playlist.name == "LIVE セットリスト")
        #expect(playlist.curator == "レーベル")
        #expect(playlist.songs.map(\.title) == ["一曲目", "二曲目", "一曲目"])
        #expect(playlist.songs.allSatisfy { $0.artist == "バンド" })
        #expect(playlist.artwork?.url(width: 100, height: 100)?.absoluteString.contains("cover") == true)
    }

    @Test func aPlaylistWithNoCoverTakesItsFirstSongs() throws {
        let playlist = ApplePlaylist(try #require(try ApplePlaylist.playlist(in: answer(cover: false))))
        #expect(playlist.artwork != nil)
        #expect(playlist.artwork == playlist.songs.first?.artwork)
    }

    /// Past a hundred songs the answer says where the rest are.
    @Test func aLongPlaylistSaysThereIsMore() throws {
        #expect(try ApplePlaylist.playlist(in: answer(more: true))?.tracks?.hasNextBatch == true)
        #expect(try ApplePlaylist.playlist(in: answer())?.tracks?.hasNextBatch == false)
    }

    @Test func anAnswerWithNothingInItIsNoPlaylist() throws {
        #expect(try ApplePlaylist.playlist(in: Data(#"{"data":[]}"#.utf8)) == nil)
    }
}
