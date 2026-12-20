import Foundation
import Observation
import Synchronization

/// How the five rounds a sale runs (``LotteryRound``) and the three seat
/// classes (``SeatClass``) are named on screen: as the ticket and the
/// promoter's notice print them — 最速先行抽選, プレイガイド先行, S席, 一般席 —
/// in every language but English (Shawn: a Chinese reader reads the
/// Japanese as written, and a translation such as 一轮抽选 was a second name
/// for what every notice names one way), and in English as English (First
/// Lottery, S Seat) unless the reader asks for the printed names —
/// Settings › Locale › Japanese Ticket Names, offered in English alone, as
/// Japanese Place Names is (``PlaceNames``). A round or class the reader
/// named or typed is always as written.
///
/// One answer for the whole app, read wherever a round or a class is named
/// — a view, a notification, the widgets' copy — so it is held here rather
/// than in each view, and observed: a view that names one redraws as the
/// answer changes, through whatever helper it named it with.
nonisolated final class TicketNames: Observable, Sendable {
    static let shared = TicketNames()

    /// Per device, as Japanese Place Names is.
    static let storageKey = "japaneseTicketNames"

    /// Whether the app is in English — the one language where the printed
    /// names are a choice. A language the app is not translated into reads
    /// in English, and is offered it too.
    static let offersChoice = Bundle.main.preferredLocalizations.first.map { $0.hasPrefix("en") } ?? true

    private let registrar = ObservationRegistrar()
    private let setting: Mutex<Bool>

    private init() {
        setting = Mutex(UserDefaults.standard.bool(forKey: Self.storageKey))
    }

    /// The reader's answer, which only English reads.
    var isOn: Bool {
        get {
            registrar.access(self, keyPath: \.isOn)
            return setting.withLock { $0 }
        }
        set {
            registrar.withMutation(of: self, keyPath: \.isOn) {
                setting.withLock { $0 = newValue }
            }
            UserDefaults.standard.set(newValue, forKey: Self.storageKey)
        }
    }

    /// Whether names are printed as the ticket prints them.
    var isJapanese: Bool { isOn || !Self.offersChoice }
}
