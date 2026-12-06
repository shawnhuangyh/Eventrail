import Foundation
import SwiftUI

/// The parts of the country Eventernote files its venues under.
///
/// The site's own areas, read off the `area_id` facet its event search offers,
/// so narrowing by area here answers the way narrowing there would. On the
/// Following tab only the grouping is borrowed, because a followed performer's
/// listing takes no area of its own; the Search tab, whose listing does, asks
/// the site for one by ``areaID`` instead — see ``SearchFilter``.
///
/// The whole of that facet, as the `<select name="area_id">` on `/events`
/// spells it, so nobody has to fetch the page again to check a case against it:
///
/// | `area_id` | The site's own name | Here |
/// | --- | --- | --- |
/// | 1 | 関東 | ``kanto`` |
/// | 2 | 関西 | ``kansai`` |
/// | 3 | 東海 | ``tokai`` |
/// | 4 | 北海道・東北・甲信・北陸 | ``north`` |
/// | 5 | 中国・四国・九州・沖縄 | ``west`` |
/// | 6 | 海外 | — |
///
/// Five cases for six areas, and ``prefectures`` covers all 47 of them exactly
/// once. Splitting one further — 北海道 out of ``north``, say — would be free
/// to implement, since the area is worked out here from the prefecture at the
/// head of the address rather than asked of the site; it is not done because
/// an area that is not one of these six would stop answering the way the site
/// answers.
///
/// The sixth, 海外, is deliberately absent. Abroad is a *negative*
/// fact about an address — that no Japanese prefecture is named in it — and
/// this app never turns a field it could not read into one it claims to have.
/// A hall abroad is unplaced, which is the same thing as a hall whose page has
/// not been read yet: neither is put anywhere it might not belong.
enum Region: String, CaseIterable, Identifiable, Hashable {
    /// In the site's own order, which is the order they are offered in.
    case kanto, kansai, tokai, north, west

    var id: Self { self }

    /// Short enough to stand in a chip, which is why the last two are named
    /// rather than spelled out the way the site spells them: ``detail`` carries
    /// the site's own chain of place names, and ``prefectures`` the whole of it.
    var label: LocalizedStringKey {
        switch self {
        case .kanto: "Kantō"
        case .kansai: "Kansai"
        case .tokai: "Tōkai"
        case .north: "Northern Japan"
        case .west: "Western Japan"
        }
    }

    /// The area as the site spells it, from the table above — what every
    /// language but English prints (``PlaceNames``).
    nonisolated var japaneseName: String {
        switch self {
        case .kanto: "関東"
        case .kansai: "関西"
        case .tokai: "東海"
        case .north: "北海道・東北・甲信・北陸"
        case .west: "中国・四国・九州・沖縄"
        }
    }

    /// What the area amounts to, for the reader who has not learnt the site's
    /// groupings by heart.
    var detail: LocalizedStringKey {
        switch self {
        case .kanto: "Tokyo and the six prefectures around it"
        case .kansai: "Osaka, Kyoto, Kobe and around"
        case .tokai: "Nagoya, Shizuoka, Gifu and Mie"
        case .north: "Hokkaidō, Tōhoku, Kōshin and Hokuriku"
        case .west: "Chūgoku, Shikoku, Kyūshū and Okinawa"
        }
    }

    /// The site's own number for the area, from the table above — what its
    /// event search is handed as `area_id`.
    nonisolated var areaID: Int {
        switch self {
        case .kanto: 1
        case .kansai: 2
        case .tokai: 3
        case .north: 4
        case .west: 5
        }
    }

    /// The prefectures the site groups under this area, spelled as Eventernote
    /// spells them — which is also how they are spelled at the head of every
    /// address it publishes, and why ``containing(address:)`` can match on them
    /// without a table of its own.
    /// `nonisolated` because it is a table rather than a fact about the screen:
    /// ``PassportStats`` reads the whole 47 off it from outside the main actor,
    /// and a key path to a main-actor property is an error in Swift 6.
    nonisolated var prefectures: [String] {
        switch self {
        case .kanto:
            ["茨城県", "栃木県", "群馬県", "埼玉県", "千葉県", "東京都", "神奈川県"]
        case .kansai:
            ["滋賀県", "京都府", "大阪府", "兵庫県", "奈良県", "和歌山県"]
        case .tokai:
            ["岐阜県", "静岡県", "愛知県", "三重県"]
        case .north:
            ["北海道", "青森県", "岩手県", "宮城県", "秋田県", "山形県", "福島県",
             "新潟県", "富山県", "石川県", "福井県", "山梨県", "長野県"]
        case .west:
            ["鳥取県", "島根県", "岡山県", "広島県", "山口県",
             "徳島県", "香川県", "愛媛県", "高知県",
             "福岡県", "佐賀県", "長崎県", "熊本県", "大分県", "宮崎県", "鹿児島県", "沖縄県"]
        }
    }

    /// The area an address Eventernote published falls in.
    ///
    /// A Japanese address opens with its prefecture and a venue page prints the
    /// whole of it, so the name at the front settles the area. An address that
    /// names none — a hall abroad, or a line that turned out to be something
    /// other than an address — belongs to no area rather than to a guessed one.
    /// `nonisolated` for the reason ``prefectures`` is: ``JapanAddresses``
    /// asks it from off the main actor.
    ///
    /// Past a postal code at its head (``droppingPostalCode(_:)``): an address
    /// kept by a build that left one there — after 〒 and a space — is read as
    /// the hall's prefecture, not as an address abroad.
    nonisolated static func containing(address: String) -> Region? {
        prefecture(inAddress: address).flatMap(containing(prefecture:))
    }

    /// The area the site files a prefecture under, spelled as ``prefectures``
    /// spells it.
    nonisolated static func containing(prefecture: String) -> Region? {
        regionOfPrefecture[prefecture]
    }

    /// Each prefecture's area, for ``containing(prefecture:)``.
    nonisolated private static let regionOfPrefecture: [String: Region] = Dictionary(
        uniqueKeysWithValues: allCases.flatMap { region in region.prefectures.map { ($0, region) } })

    /// The prefecture an address Eventernote published opens with, spelled as
    /// ``prefectures`` spells it — nil where it names none, for the reason
    /// ``containing(address:)`` gives. Past a postal code at its head.
    ///
    /// Asked of every event on a list held to an area each time it is drawn,
    /// so the head of the address is looked up rather than every prefecture
    /// compared against it: each name is three characters or four (神奈川県),
    /// and none of three is the start of one of four.
    nonisolated static func prefecture(inAddress address: String) -> String? {
        let address = droppingPostalCode(address)
        for length in [3, 4] {
            let head = String(address.prefix(length))
            if allPrefectures.contains(head) { return head }
        }
        return nil
    }

    /// A prefecture's name in English — what an English reader sees unless
    /// they ask for the site's spelling (``PlaceNames``). Without 都, 府 or
    /// 県, as English names them, and with the long vowels the areas' own
    /// names mark (Hyōgo, Kōchi, Ōita), but for the three English already
    /// spells without: Tokyo, Kyoto and Osaka. Nil for a name that is not one
    /// of the 47.
    nonisolated static func englishName(ofPrefecture prefecture: String) -> String? {
        englishNames[prefecture]
    }

    nonisolated private static let englishNames: [String: String] = [
        "茨城県": "Ibaraki", "栃木県": "Tochigi", "群馬県": "Gunma", "埼玉県": "Saitama",
        "千葉県": "Chiba", "東京都": "Tokyo", "神奈川県": "Kanagawa",
        "滋賀県": "Shiga", "京都府": "Kyoto", "大阪府": "Osaka", "兵庫県": "Hyōgo",
        "奈良県": "Nara", "和歌山県": "Wakayama",
        "岐阜県": "Gifu", "静岡県": "Shizuoka", "愛知県": "Aichi", "三重県": "Mie",
        "北海道": "Hokkaidō", "青森県": "Aomori", "岩手県": "Iwate", "宮城県": "Miyagi",
        "秋田県": "Akita", "山形県": "Yamagata", "福島県": "Fukushima", "新潟県": "Niigata",
        "富山県": "Toyama", "石川県": "Ishikawa", "福井県": "Fukui", "山梨県": "Yamanashi",
        "長野県": "Nagano",
        "鳥取県": "Tottori", "島根県": "Shimane", "岡山県": "Okayama", "広島県": "Hiroshima",
        "山口県": "Yamaguchi", "徳島県": "Tokushima", "香川県": "Kagawa", "愛媛県": "Ehime",
        "高知県": "Kōchi", "福岡県": "Fukuoka", "佐賀県": "Saga", "長崎県": "Nagasaki",
        "熊本県": "Kumamoto", "大分県": "Ōita", "宮崎県": "Miyazaki", "鹿児島県": "Kagoshima",
        "沖縄県": "Okinawa",
    ]

    /// The 47, read flat — what ``prefecture(inAddress:)`` looks an
    /// address's head up in.
    nonisolated private static let allPrefectures = Set(allCases.flatMap(\.prefectures))

    /// `address` without the Japanese postal code at its head, trimmed — three
    /// figures and four, after a 〒 or none, a space or a dash of any width
    /// between — and nothing else: not the figures an address abroad opens
    /// with, as 1600 Main St does.
    nonisolated static func droppingPostalCode(_ address: String) -> String {
        var address = address.trimmingCharacters(in: .whitespacesAndNewlines)
        // Only an address opening with 〒 or a figure is searched: this is
        // asked of every date on Following each time the area filter counts.
        guard let first = address.first, first == "〒" || first.isNumber else { return address }
        if let code = address.prefixMatch(of: /〒?\s*[0-9０-９]{3}\s*[-－‐‑–—−ー]?\s*[0-9０-９]{4}(?![0-9０-９])/) {
            address = String(address[code.range.upperBound...]).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return address
    }
}
