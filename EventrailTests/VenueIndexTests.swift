import Testing
@testable import Eventrail

struct VenueIndexTests {
    private func label(of name: String) -> String {
        VenueIndex.Reader().filing(of: name).label
    }

    /// Kana by the row of its first kana, katakana as hiragana, voiced and
    /// small kana with their own.
    @Test(arguments: [
        ("アニメイト池袋本店", "あ"),
        ("ヴィレッジヴァンガード", "あ"),
        ("あうるすぽっと", "あ"),
        ("ガイナックスシアター", "か"),
        ("ヶ丘ホール", "か"),
        ("ぴあアリーナMM", "は"),
        ("ｻﾝｼｬｲﾝ劇場", "さ"),
        ("ヲタクの店", "わ"),
    ])
    func filesKanaByItsRow(name: String, row: String) {
        #expect(label(of: name) == row)
    }

    /// Kanji by how the dictionary reads the first word.
    @Test(arguments: [
        ("東京ドーム", "た"),
        ("日本武道館", "な"),
        ("中野サンプラザホール", "な"),
        ("青山劇場", "あ"),
        // An edition in brackets is read past: the hall is looked for by name.
        ("[初代]渋谷公会堂(閉館)", "さ"),
    ])
    func filesKanjiByItsReading(name: String, row: String) {
        #expect(label(of: name) == row)
    }

    /// Latin by its capital, whatever its case, width or accent; another
    /// script by the letter the system writes it with.
    @Test(arguments: [
        ("Zepp Haneda", "Z"),
        ("astra live", "A"),
        ("ＬＩＱＵＩＤＲＯＯＭ", "L"),
        ("Élysée Montmartre", "E"),
        ("서울 드래곤시티 호텔", "S"),
    ])
    func filesLettersByTheirCapital(name: String, letter: String) {
        #expect(label(of: name) == letter)
    }

    /// The site's placeholders, figures and symbols go under #.
    @Test(arguments: ["!_東京都内某所", "82品川店", "@RISHE(アットリッシュ)", "#HiveShibuya", ""])
    func filesTheRestElsewhere(name: String) {
        #expect(label(of: name) == VenueIndex.elsewhere)
    }

    /// Sections as Contacts orders them in Japanese — the kana rows, then the
    /// letters, then # — and the halls in each by reading, kana and kanji
    /// together.
    @Test func ordersSectionsAndHallsAsContactsDoes() {
        let names = ["!_東京都内某所", "Zepp Haneda", "中野サンプラザ", "アニメイト", "青山劇場", "あうるすぽっと",
                     "BLUE NOTE TOKYO", "なかのZERO 大ホール"]
        let index = VenueIndex(places: names.enumerated().map { PlaceListing(id: $0.offset, name: $0.element) })
        #expect(index.sections.map(\.label) == ["あ", "な", "B", "Z", "#"])
        #expect(index.sections.first?.places.map(\.name) == ["あうるすぽっと", "青山劇場", "アニメイト"])
        #expect(index.sections.count(where: { !$0.places.isEmpty }) == 5)
        #expect(index.sections.flatMap(\.places).count == names.count)
    }

    /// A search finds a hall by any part of its name, folded as My Events'
    /// search folds, or by the reading it is filed by — a kanji name by its
    /// first word in kana — keeping only the sections with a hall left.
    @Test func narrowsToTheHallsASearchFinds() {
        let names = ["中野サンプラザ", "アニメイト", "青山劇場", "あうるすぽっと", "Zepp Haneda", "なかのZERO 大ホール"]
        let index = VenueIndex(places: names.enumerated().map { PlaceListing(id: $0.offset, name: $0.element) })
        func found(_ query: String) -> [String] {
            index.sections(matching: LibrarySearch(query)).flatMap(\.places).map(\.name)
        }
        #expect(found("").count == names.count)
        #expect(found("サンプラザ") == ["中野サンプラザ"])
        #expect(found("あにめいと") == ["アニメイト"])
        #expect(found("ｚｅｐｐ") == ["Zepp Haneda"])
        #expect(found("あおやま") == ["青山劇場"])
        #expect(Set(found("なかの")) == ["中野サンプラザ", "なかのZERO 大ホール"])
        #expect(found("なかの ホール") == ["なかのZERO 大ホール"])
        #expect(index.sections(matching: LibrarySearch("zepp")).map(\.label) == ["Z"])
        #expect(found("武道館").isEmpty)
    }
}
