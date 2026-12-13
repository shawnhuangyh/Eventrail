import Foundation
import OSLog
import WatchConnectivity
import WidgetKit

/// The library as the phone last sent it.
///
/// Kept in a file as it arrives, so the app opens on the last copy at once —
/// with the phone out of reach, or before WatchConnectivity has handed over
/// anything newer. The copy can be days old: ``moments(at:)`` drops an event
/// whose day is over without waiting for the phone to say so.
///
/// The file is in the App Group's container (``WatchLibrary/file``), where
/// the complications read it, and they are asked to draw again only where
/// what they draw has changed.
@MainActor @Observable
final class WatchLibraryStore: NSObject {
    /// Nil until the phone has sent anything at all.
    private(set) var library: WatchLibrary?

    @ObservationIgnored private let session: WCSession? = WCSession.isSupported() ? .default : nil

    private static let log = Logger(subsystem: "moe.shawn.Eventrail", category: "watch")

    init(library: WatchLibrary? = WatchLibraryStore.read()) {
        self.library = library
        super.init()
        session?.delegate = self
        session?.activate()
    }

    var showsLocalTime: Bool { library?.showsLocalTime ?? false }

    /// Where each event still to come stands at `now`, soonest first — each
    /// worked out once, where the list worked it out to filter by, again for
    /// the moments it redraws at, and again for each card.
    func moments(at now: Date) -> [EventMoment] {
        (library?.events ?? []).lazy
            .map { EventMoment($0, showsLocalTime: self.showsLocalTime, at: now) }
            .filter(\.isListed)
    }

    func event(id: WatchEvent.ID) -> WatchEvent? {
        library?.events.first { $0.id == id }
    }

    private func take(_ data: Data?) {
        guard let data else { return }
        do {
            let library = try JSONDecoder().decode(WatchLibrary.self, from: data)
            guard library != self.library, library.isNewer(than: self.library) else { return }
            let redraws = !library.drawsComplications(as: self.library)
            self.library = library
            Self.write(data)
            if redraws { Self.redrawComplications() }
            Task { await FlyerCache.shared.keep(only: Set(library.events.map(\.id))) }
        } catch {
            Self.log.error("The phone's library could not be read: \(error.localizedDescription, privacy: .public)")
        }
    }

    /// Waits, woken in the background with a copy on its way, until it has
    /// been taken in: the system suspends the app again as this returns, and
    /// a copy not yet written by then would not reach the complications until
    /// the app was next opened.
    func receive() async {
        guard let session else { return }
        let patience = ContinuousClock.now + .seconds(10)
        while session.activationState != .activated || session.hasContentPending, ContinuousClock.now < patience {
            try? await Task.sleep(for: .milliseconds(100))
            if Task.isCancelled { return }
        }
        // What the session handed over last is taken in by a task of its own,
        // queued on this actor before this one came back to it.
        await Task.yield()
    }

    private static func redrawComplications() {
        WidgetCenter.shared.reloadTimelines(ofKind: WatchComplication.kind)
        WidgetCenter.shared.invalidateRelevance(ofKind: WatchComplication.kind)
    }

    // MARK: - The copy on disk

    private static var file: URL { WatchLibrary.file ?? oldFile }

    /// Where the copy was kept before there were complications to read it, in
    /// the app's own container — and still is in a build not signed for the
    /// App Group.
    private static var oldFile: URL {
        URL.applicationSupportDirectory.appending(path: "library.json", directoryHint: .notDirectory)
    }

    static func read() -> WatchLibrary? {
        if let library = WatchLibrary.read() { return library }
        guard let data = try? Data(contentsOf: oldFile),
              let library = try? JSONDecoder().decode(WatchLibrary.self, from: data)
        else { return nil }
        // Moved over the first time this build opens: the phone has nothing
        // new to send, so nothing else would write it there.
        if let file = WatchLibrary.file, write(data, to: file) {
            try? FileManager.default.removeItem(at: oldFile)
            redrawComplications()
        }
        return library
    }

    @discardableResult
    private static func write(_ data: Data, to file: URL = file) -> Bool {
        do {
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(),
                                                    withIntermediateDirectories: true)
            try data.write(to: file, options: .atomic)
            return true
        } catch {
            log.error("The library could not be kept: \(error.localizedDescription, privacy: .public)")
            return false
        }
    }
}

extension WatchLibraryStore: WCSessionDelegate {
    /// Whatever the phone sent while the app was not running is waiting here.
    nonisolated func session(_ session: WCSession,
                             activationDidCompleteWith activationState: WCSessionActivationState,
                             error: (any Error)?) {
        let data = session.receivedApplicationContext[WatchLibrary.contextKey] as? Data
        Task { @MainActor in self.take(data) }
    }

    nonisolated func session(_ session: WCSession, didReceiveApplicationContext applicationContext: [String: Any]) {
        let data = applicationContext[WatchLibrary.contextKey] as? Data
        Task { @MainActor in self.take(data) }
    }

    /// The same copy, sent ahead for a complication — see `WatchLink`.
    nonisolated func session(_ session: WCSession, didReceiveUserInfo userInfo: [String: Any]) {
        let data = userInfo[WatchLibrary.contextKey] as? Data
        Task { @MainActor in self.take(data) }
    }
}
