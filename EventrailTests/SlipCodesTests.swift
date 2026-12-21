import CoreGraphics
import Foundation
import Testing
@testable import Eventrail

/// Which of the codes read on a photo are the slip's (``SlipCodes``), and how
/// readings that differ are settled (``SerialCodeText/settled(_:by:japanese:)``).
///
/// Laid out as the slip in a BanG Dream! single is, with codes made up.
struct SlipCodesTests {
    /// A line `width` by `height` with its upper-left corner at `x`, `y`, the
    /// picture turned by `degrees` about its corner.
    static func place(_ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ height: CGFloat,
                      turned degrees: CGFloat = 0) -> SlipPlace {
        let angle = degrees * .pi / 180
        return SlipPlace(corners: [(x, y), (x + width, y), (x + width, y + height), (x, y + height)].map {
            CGPoint(x: $0.0 * cos(angle) - $0.1 * sin(angle), y: $0.0 * sin(angle) + $0.1 * cos(angle))
        })
    }

    /// A line read as English, with the codes found in it.
    static func latin(_ text: String, _ place: SlipPlace) -> SlipLine {
        SlipLine(text: text, place: place,
                 codes: SerialCodeText.codes(in: text).map { SlipLine.Code(found: $0, place: place) })
    }

    static func slip(code: String = "abc12345", turned degrees: CGFloat = 0) -> (latin: [SlipLine], japanese: [SlipLine]) {
        let title = place(170, 460, 220, 34, turned: degrees)
        let label = place(172, 736, 108, 12, turned: degrees)
        let box = place(366, 726, 187, 23, turned: degrees)
        let small = place(150, 790, 560, 10, turned: degrees)
        return ([latin("2027FMTE", title), latin("DUPI+O-", label), latin(code, box), latin("2595862000", small)],
                [SlipLine(text: "2027年開催予定", place: title), SlipLine(text: "シリアルナンバー", place: label),
                 SlipLine(text: code, place: box),
                 SlipLine(text: "・お申込み内容の変更、取消しは", place: small)])
    }

    static func codes(_ slip: (latin: [SlipLine], japanese: [SlipLine])) -> [String] {
        SlipCodes.codes(latin: slip.latin, japanese: slip.japanese).map(\.found.code)
    }

    // MARK: - The slip's own

    /// The code in the label's box and nothing else, however the slip lies.
    @Test(arguments: [0, 8, -20, 90, 180, -90])
    func theCodeBesideTheLabelIsTheSlips(degrees: CGFloat) {
        #expect(Self.codes(Self.slip(turned: degrees)) == ["abc12345"])
    }

    /// Set wide, it can come back in pieces no one of which is a code.
    @Test func aCodeInPiecesIsPutTogether() {
        var slip = Self.slip()
        slip.latin[2] = Self.latin("abc", Self.place(366, 726, 60, 23))
        slip.latin.append(Self.latin("12345", Self.place(440, 726, 113, 23)))
        #expect(Self.codes(slip) == ["abc12345"])
    }

    /// What stands beside the label is the code even where it does not look
    /// like one, and is to be checked.
    @Test func whatStandsBesideTheLabelIsNotPassedOver() throws {
        var slip = Self.slip(code: "/gjxgzaf")
        #expect(Self.codes(slip) == ["7gjxgzaf"])
        #expect(SlipCodes.codes(latin: slip.latin, japanese: slip.japanese)[0].found.doubts == [.either("7", "1")])
        // Read as Japanese alone.
        slip = Self.slip()
        slip.latin.remove(at: 2)
        #expect(Self.codes(slip) == ["abc12345"])
    }

    /// A second slip whose label was not read keeps its code, being like the
    /// first's.
    @Test func aCodeLikeTheLabelledOneIsKept() {
        var slip = Self.slip()
        slip.latin.append(Self.latin("xyz98765", Self.place(1000, 730, 185, 22)))
        slip.latin.append(Self.latin("DU7AT-BERRNT", Self.place(1000, 500, 185, 22)))
        #expect(Self.codes(slip) == ["abc12345", "xyz98765"])
    }

    /// Some print it under the label.
    @Test func aCodeUnderTheLabelIsTheSlips() {
        let label = Self.place(100, 100, 200, 20)
        let codes = SlipCodes.codes(latin: [Self.latin("A3F9-K27Q-PX4M", Self.place(110, 140, 300, 30)),
                                            Self.latin("ZZ99-ZZ99", Self.place(110, 600, 300, 30))],
                                    japanese: [SlipLine(text: "シリアルコード", place: label)])
        #expect(codes.map(\.found.code) == ["A3F9-K27Q-PX4M"])
    }

    /// With no label on it, every code is shown but those that are Japanese.
    @Test func withoutALabelEveryCodeIsShown() {
        var slip = Self.slip()
        slip.japanese.remove(at: 1)
        #expect(Self.codes(slip) == ["abc12345"])
        slip.latin.append(Self.latin("DU7AT-BERRNT", Self.place(1000, 500, 185, 22)))
        #expect(Self.codes(slip) == ["DU7AT-BERRNT", "abc12345"].sorted { $0 > $1 })
    }

    @Test(arguments: [("シリアルナンバー", true), ("シリアルナンバー：abc12345", true), ("シリアルコード", true),
                      ("・シリアルナンバーは半角英数字8桁です。", false), ("シリアルナンバーに関するお問い合わせは", false),
                      ("最速先行抽選申込券", false), ("受付URL", false)])
    func smallPrintIsNoLabel(text: String, isLabel: Bool) {
        #expect(SlipCodes.isLabel(text) == isLabel)
    }

    // MARK: - Read again

    static func settled(_ code: String, _ readings: String..., japanese: String? = nil) -> SerialCodeText.Found {
        SerialCodeText.settled(SerialCodeText.Found(code: code, range: 0..<0), by: readings, japanese: japanese)
    }

    /// What most readings have is kept, and what they differ on is checked.
    @Test func mostReadingsSettleIt() {
        let found = Self.settled("5ku8gn-a2", "5ku8qn a2", "5ku8qna2")
        #expect(found.code == "5ku8qn-a2")
        #expect(found.doubts == [.either("q", "g")])
        // Of another length, it is not the same code.
        #expect(Self.settled("abc72345", "bc72345", "/serial/abc").doubts.isEmpty)
    }

    /// Read as Japanese, it raises a doubt and changes nothing.
    @Test func japaneseOnlyRaisesADoubt() {
        let found = Self.settled("5ku8gna2", "5ku8gna2", "5ku8gna2", japanese: "5ku8qna2")
        #expect(found.code == "5ku8gna2")
        #expect(found.doubts == [.either("g", "q")])
        #expect(Self.settled("w7a2b4c5", japanese: "W7a2b4C5").doubts.isEmpty)
    }

    /// A code is in one case: a capital O among small letters is a zero.
    @Test func aCodeIsInOneCase() {
        #expect(Self.settled("nOb87wt7").code == "n0b87wt7")
        #expect(Self.settled("V4kbxtud").code == "v4kbxtud")
        #expect(Self.settled("A3F9-K27Q-Px4M").code == "A3F9-K27Q-PX4M")
        #expect(Self.settled("aB3dE5fG").code == "aB3dE5fG")
    }

    /// Everything to check is said.
    @Test func everyDoubtIsSaid() {
        #expect(Self.settled("z0tag298", japanese: "20tag298").doubts == [.either("z", "2"), .zero])
    }
}
