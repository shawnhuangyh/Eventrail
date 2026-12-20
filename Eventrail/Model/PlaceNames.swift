import SwiftUI

/// How the parts of Japan are named on screen: the site's areas (関東, and
/// 海外 beside them on Search) and the 47 prefectures.
///
/// As Eventernote spells them, in kanji, in every language but English: a
/// Japanese or Chinese reader reads 関東 and 東京都 as written, and a
/// translation (关东, 日本北部) was a second name for a place the site, every
/// hall's address and every flyer already name one way. In English they are
/// written in English (Kantō, Tokyo) unless the reader asks for the site's
/// spelling — Settings › Locale › Japanese Place Names, offered in English
/// alone, since nowhere else would it change anything.
///
/// Read by every screen that names an area or a prefecture: the Area sheet
/// and the capsules of My Events and Following (``AreaFilter``), Search's
/// Area sheet (``AreaFilterSheet``) and the Venues directory. A view reads it
/// through ``PlaceNaming``.
struct PlaceNames: Equatable {
    /// Whether names are printed as the site spells them.
    let isJapanese: Bool

    /// Per device, as the app's language it answers to is.
    static let storageKey = "japanesePlaceNames"

    /// Whether the app is in English — the one language where the site's
    /// spelling is a choice, and so the one Settings offers it in. A language
    /// the app is not translated into is read in English, and offered it too.
    static var offersChoice: Bool {
        Bundle.main.preferredLocalizations.first.map { $0.hasPrefix("en") } ?? true
    }

    /// `setting` is the reader's answer, which only English reads.
    init(setting: Bool, offersChoice: Bool = PlaceNames.offersChoice) {
        isJapanese = setting || !offersChoice
    }

    /// One of the site's five areas.
    func name(of region: Region) -> Text {
        isJapanese ? Text(verbatim: region.japaneseName) : Text(region.label)
    }

    /// The same as plain text, for what has to measure it before drawing it.
    func spelling(of region: Region) -> String {
        isJapanese ? region.japaneseName : region.englishName
    }

    /// The site's sixth area, abroad.
    var overseas: Text {
        isJapanese ? Text(verbatim: AreaFilter.abroad) : Text("Overseas")
    }

    /// A prefecture, handed over as the site spells it. A name that is not
    /// one of the 47 stands as it came, but for 海外, which the Venues
    /// directory lists as though it were one.
    func spelling(ofPrefecture prefecture: String) -> String {
        guard !isJapanese else { return prefecture }
        if prefecture == AreaFilter.abroad { return "Overseas" }
        return Region.englishName(ofPrefecture: prefecture) ?? prefecture
    }

    func name(ofPrefecture prefecture: String) -> Text {
        Text(verbatim: spelling(ofPrefecture: prefecture))
    }
}

/// ``PlaceNames`` as a view reads them, kept current as the setting changes:
/// `@PlaceNaming private var places`, then `places.name(of: region)`.
@propertyWrapper
struct PlaceNaming: DynamicProperty {
    @AppStorage(PlaceNames.storageKey) private var setting = false

    var wrappedValue: PlaceNames { PlaceNames(setting: setting) }
}
