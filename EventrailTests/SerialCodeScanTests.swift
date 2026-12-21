import CoreGraphics
import Foundation
import Testing
@testable import Eventrail

/// What is taken for a serial code in a line read off a slip or pasted, and
/// what is said of the codes found (``SerialCodeText``, ``CodeFinds``). The
/// codes are made up.
struct SerialCodeScanTests {
    static func codes(_ line: String) -> [String] { SerialCodeText.codes(in: line).map(\.code) }

    static func finds(_ codes: [String], held: [String] = []) -> CodeFinds {
        CodeFinds(finds: codes.map {
            CodeFinds.Find(code: $0, picture: 1, doubts: SerialCodeText.Found(code: $0, range: 0..<0).doubts)
        }, held: held)
    }

    // MARK: - In a line

    @Test(arguments: [
        ("A3F9-K27Q-PX4M", ["A3F9-K27Q-PX4M"]),
        ("シリアルナンバー：A3F9-K27Q-PX4M", ["A3F9-K27Q-PX4M"]),
        ("A3F9 - K27Q -PX4M", ["A3F9-K27Q-PX4M"]),
        ("Ａ３Ｆ９－Ｋ２７Ｑ－ＰＸ４Ｍ", ["A3F9-K27Q-PX4M"]),
        ("A3F9K27QPX4M", ["A3F9K27QPX4M"]),
        ("h8wd2lzr6c9t", ["h8wd2lzr6c9t"]),
        ("Q5NB 7YEK 3VJA", ["Q5NB7YEK3VJA"]),
        ("A3F9-K27Q-PX4M H8WD-2LZR-6C9T", ["A3F9-K27Q-PX4M", "H8WD-2LZR-6C9T"]),
        ("DAY1 - A3F9-K27Q-PX4M", ["A3F9-K27Q-PX4M"]),
        ("CD - A3F9-K27Q-PX4M", ["A3F9-K27Q-PX4M"]),
        ("1234567890123456", ["1234567890123456"]),
    ])
    func aCodeIsTakenAsPrinted(line: String, codes: [String]) {
        #expect(Self.codes(line) == codes)
    }

    @Test(arguments: [
        "https://eplus.jp/mygo10th2026/ お問合せ 0570-06-9911",
        "受付期間：2026年11月20日(金)12:00～11月29日(日)23:59",
        "2026-11-20", "2026/11/20 12:00", "03-1234-5678", "09012345678",
        "BRMM-10812 © BanG Dream! Project", "4540774 908123", "4540774908123",
        "info2026@example.com", "#MyGO10thLIVE", "LIVE 2026 TOUR", "TOKYO - 2026", "LIVE - 2026", "SERIAL-NUMBER", "最速先行抽選",
        "A1B2C3", "",
    ])
    func whatElseASlipPrintsIsPassedOver(line: String) {
        #expect(Self.codes(line).isEmpty)
    }

    /// Where it stands is counted in the line's own characters, so the box
    /// drawn round it is the code's.
    @Test func aCodesPlaceIsTheLinesOwn() throws {
        let line = "コード： Ａ3F9 - K27Q です"
        let found = try #require(SerialCodeText.codes(in: line).first)
        #expect(found.code == "A3F9-K27Q")
        #expect(String(Array(line)[found.range]) == "Ａ3F9 - K27Q")
    }

    /// An l or an I read as a bar is the letter again, and worth a look; a
    /// bar beside the code is no part of it.
    @Test func aBarWithinACodeIsALetter() throws {
        let small = try #require(SerialCodeText.codes(in: "h8wd2|zr6c9t").first)
        #expect(small.code == "h8wd2lzr6c9t")
        #expect(small.doubts == [.one])
        let capital = try #require(SerialCodeText.codes(in: "A3F|-K27Q-PX4M").first)
        #expect(capital.code == "A3FI-K27Q-PX4M")
        #expect(capital.doubts == [.one])
        let beside = try #require(SerialCodeText.codes(in: "| A3F9-K27Q-PX4M |").first)
        #expect(beside.code == "A3F9-K27Q-PX4M")
        #expect(beside.doubts.isEmpty)
    }

    // MARK: - What is said of them

    /// The same code twice, told apart by nothing but how a photo was read,
    /// is left out and cannot be picked.
    @Test func theSameCodeTwiceIsLeftOut() {
        var finds = Self.finds(["T6PL-5NVF-1XQE", "H8WD-2LZR-6C9T", "T6PL-5NVF-IXQE"])
        #expect(finds.rows.map(\.note) == [nil, nil, .sameAs(1)])
        #expect(finds.picked == ["T6PL-5NVF-1XQE", "H8WD-2LZR-6C9T"])
        finds.pick(true, finds.finds[2].id)
        #expect(finds.picked.count == 2)
    }

    @Test func oneAlreadyOnTheRoundIsLeftOut() {
        let finds = Self.finds(["A3F9-K27Q-PX4M", "H8WD-2LZR-6C9T"], held: ["A3F9-K27Q-PX4M"])
        #expect(finds.rows.map(\.note) == [.held, nil])
        #expect(finds.picked == ["H8WD-2LZR-6C9T"])
    }

    /// One not shaped as most are starts out left out, and can be picked.
    @Test func anOddOneStartsLeftOut() {
        var finds = Self.finds(["A3F9-K27Q-PX4M", "H8WD-2LZR-6C9T", "ABCD123456"])
        #expect(finds.rows.map(\.note) == [nil, nil, .odd])
        #expect(finds.picked.count == 2)
        finds.pick(true, finds.finds[2].id)
        #expect(finds.picked.count == 3)
        // Two of two shapes are neither of them the odd one.
        #expect(Self.finds(["A3F9-K27Q-PX4M", "ABCD123456"]).picked.count == 2)
    }

    /// An O or a zero is worth a look, not a reason to leave it out; written
    /// by the reader, it is settled.
    @Test func aDoubtfulOneIsPickedAndSettledByWritingIt() {
        var finds = Self.finds(["T6PL-5NVF-OXQE", "H8WD-2LZR-6C9T"])
        #expect(finds.rows[0].note == .doubtful([.zero]))
        #expect(finds.rows[0].isPicked)
        finds.write("T6PL-5NVF-0XQE", finds.finds[0].id)
        #expect(finds.rows[0].note == nil)
        #expect(finds.picked[0] == "T6PL-5NVF-0XQE")
    }

    /// What the reader picked or put back stays as more photos are read.
    @Test func theReadersOwnPicksStay() {
        var finds = Self.finds(["A3F9-K27Q-PX4M", "H8WD-2LZR-6C9T"])
        finds.pick(false, finds.finds[0].id)
        finds.finds.append(CodeFinds.Find(code: "Q5NB-7YEK-3VJA", picture: 2))
        #expect(finds.picked == ["H8WD-2LZR-6C9T", "Q5NB-7YEK-3VJA"])
    }

    // MARK: - The part of a picture shown

    /// The codes fill the frame with room round them, never past the
    /// picture's edges where it is large enough.
    @Test func thePictureIsShownAboutItsCodes() {
        let box = [CGPoint(x: 0.1, y: 0.05), CGPoint(x: 0.4, y: 0.05), CGPoint(x: 0.4, y: 0.1), CGPoint(x: 0.1, y: 0.1)]
        let part = CodePicture.focus(on: [box], in: CGSize(width: 1000, height: 2000), aspect: 1.5)
        #expect(part.minX >= 0 && part.minY >= 0 && part.maxX <= 1 && part.maxY <= 1)
        #expect(part.contains(CGRect(x: 0.1, y: 0.05, width: 0.3, height: 0.05)))
        #expect(part.width < 0.6)
        #expect(abs(part.width * 1000 / (part.height * 2000) - 1.5) < 0.001)
    }

    /// With no codes on it, the whole picture, in the middle of the frame.
    @Test func aPictureWithoutCodesIsShownWhole() {
        let part = CodePicture.focus(on: [], in: CGSize(width: 1000, height: 2000), aspect: 1.5)
        #expect(part.minY == 0 && part.height == 1)
        #expect(abs(part.midX - 0.5) < 0.001 && part.width == 3)
    }
}
