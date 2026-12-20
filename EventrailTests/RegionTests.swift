import Testing
@testable import Eventrail

struct RegionTests {
    @Test func coversAll47PrefecturesExactlyOnce() {
        let all = Region.allCases.flatMap(\.prefectures)
        #expect(all.count == 47)
        #expect(Set(all).count == 47)
    }

    @Test(arguments: [
        ("東京都千代田区北の丸公園2-3", Region.kanto),
        ("神奈川県横浜市西区みなとみらい6-2-14", .kanto),
        ("大阪府大阪市中央区大阪城3-1", .kansai),
        ("愛知県名古屋市東区大幸南1-1-1", .tokai),
        ("北海道札幌市豊平区羊ケ丘1", .north),
        ("  福岡県福岡市中央区地行浜2-2-2", .west),
        ("沖縄県沖縄市八重島3-1-1", .west),
    ])
    func placesAnAddressByItsPrefecture(address: String, region: Region) {
        #expect(Region.containing(address: address) == region)
    }

    @Test(arguments: [
        "台北市信義區忠孝東路四段515號",
        "8,028席",
        "",
        // A prefecture that is not at the head of the line is not the hall's.
        "Hall near 東京都",
    ])
    func leavesAnythingElseUnplaced(address: String) {
        #expect(Region.containing(address: address) == nil)
    }

    /// A postal code at the head — however it is spaced and dashed, and as
    /// a build that left one there kept it — is not where the address is.
    @Test(arguments: [
        "〒100-0005 東京都千代田区丸の内",
        "〒 100-0005 東京都千代田区丸の内",
        "〒100－0005東京都千代田区丸の内",
        "100-0005 東京都千代田区丸の内",
    ])
    func readsPastAPostalCodeAtTheHead(address: String) {
        #expect(Region.containing(address: address) == .kanto)
    }

    @Test(arguments: [
        ("東京都千代田区北の丸公園2-3", "東京都"),
        ("神奈川県横浜市西区みなとみらい6-2-14", "神奈川県"),
        ("京都府京都市左京区岡崎成勝寺町", "京都府"),
        ("鹿児島県鹿児島市与次郎2-4-15", "鹿児島県"),
        ("〒060-0001 北海道札幌市中央区北1条西", "北海道"),
    ])
    func readsThePrefectureAtTheHead(address: String, prefecture: String) {
        #expect(Region.prefecture(inAddress: address) == prefecture)
    }

    @Test func readsNoPrefectureWhereNoneLeads() {
        #expect(Region.prefecture(inAddress: "台北市信義區忠孝東路四段515號") == nil)
        #expect(Region.prefecture(inAddress: "Hall near 東京都") == nil)
        #expect(Region.prefecture(inAddress: "") == nil)
    }

    /// Every prefecture is filed under the one area that lists it.
    @Test func filesEveryPrefectureUnderItsArea() {
        for region in Region.allCases {
            for prefecture in region.prefectures {
                #expect(Region.containing(prefecture: prefecture) == region)
            }
        }
        #expect(Region.containing(prefecture: "台北市") == nil)
    }

    /// Only a postal code: the figures an address abroad opens with stay.
    @Test func dropsAPostalCodeAndNothingElse() {
        #expect(Region.droppingPostalCode("〒 100-0005 東京都千代田区") == "東京都千代田区")
        #expect(Region.droppingPostalCode("1600 Amphitheatre Parkway, Mountain View")
                == "1600 Amphitheatre Parkway, Mountain View")
        #expect(Region.droppingPostalCode("台北市信義區忠孝東路四段515號") == "台北市信義區忠孝東路四段515號")
    }
}

struct VenueRegionsTests {
    /// A hall's page that published an address naming no prefecture is a
    /// hall abroad, filed under 海外 as the site's directory files one; one
    /// whose page published nothing is still nowhere.
    @Test func anAddressNamingNoPrefectureIsAbroad() {
        let regions = VenueRegions(placed: [
            "Legacy MaX": "台北市中正區八德路一段1號",
            "Kアリーナ横浜": "神奈川県横浜市西区みなとみらい6-2-14",
            "名前だけの会場": "",
        ])
        #expect(regions.prefecture(of: Fixtures.event(venue: "Legacy MaX")) == AreaFilter.abroad)
        #expect(regions.prefecture(of: Fixtures.event(venue: "Kアリーナ横浜")) == "神奈川県")
        #expect(regions.prefecture(of: Fixtures.event(venue: "名前だけの会場")) == nil)
        #expect(regions.prefecture(of: Fixtures.event(venue: "誰も知らない会場")) == nil)
        #expect(regions.prefecture(of: Fixtures.event(venue: "誰も知らない会場",
                                                      venueAddress: "1600 Pennsylvania Ave NW, Washington")) == AreaFilter.abroad)
    }

    /// Halls abroad are counted apart from what nothing has placed.
    @Test func abroadIsTalliedApartFromNotPlaced() {
        let regions = VenueRegions(placed: ["Legacy MaX": "台北市中正區八德路一段1號"])
        let tally = regions.tally([Fixtures.event(id: "1", venue: "Legacy MaX"), Fixtures.event(id: "2", venue: "未知")])
        #expect(tally[AreaFilter.abroad] == 1)
        #expect(tally[String?.none] == 1)
    }
}

struct PlaceNamesTests {
    /// Every language but English prints the site's spelling, whatever the
    /// switch — which only English offers.
    @Test func onlyEnglishHasAChoice() {
        #expect(PlaceNames(setting: false, offersChoice: false).isJapanese)
        #expect(PlaceNames(setting: true, offersChoice: false).isJapanese)
        #expect(!PlaceNames(setting: false, offersChoice: true).isJapanese)
        #expect(PlaceNames(setting: true, offersChoice: true).isJapanese)
    }

    @Test func aPrefectureIsSpelledAsAsked() {
        let english = PlaceNames(setting: false, offersChoice: true)
        let japanese = PlaceNames(setting: true, offersChoice: true)
        #expect(english.spelling(ofPrefecture: "東京都") == "Tokyo")
        #expect(english.spelling(ofPrefecture: "兵庫県") == "Hyōgo")
        #expect(japanese.spelling(ofPrefecture: "兵庫県") == "兵庫県")
        // The Venues directory's 海外, and anything else the site lists.
        #expect(english.spelling(ofPrefecture: "海外") == "Overseas")
        #expect(japanese.spelling(ofPrefecture: "海外") == "海外")
        #expect(english.spelling(ofPrefecture: "台北市") == "台北市")
    }

    /// All 47 have an English name, and no two share one.
    @Test func everyPrefectureHasItsOwnEnglishName() {
        let names = Region.allCases.flatMap(\.prefectures).compactMap(Region.englishName(ofPrefecture:))
        #expect(names.count == 47)
        #expect(Set(names).count == 47)
    }

    /// As the `area_id` facet spells them.
    @Test func areasAreSpelledAsTheSiteSpellsThem() {
        #expect(Region.allCases.map(\.japaneseName)
                == ["関東", "関西", "東海", "北海道・東北・甲信・北陸", "中国・四国・九州・沖縄"])
    }
}
