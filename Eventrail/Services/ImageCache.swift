import CryptoKit
import ImageIO
import UIKit
import UniformTypeIdentifiers

/// Event flyers and the linked account's picture, kept on this device once
/// downloaded.
///
/// `AsyncImage` goes through the shared URL cache and nothing else, and the
/// flyer host sends no `Cache-Control` at all — so a flyer scrolled past twice
/// was, often enough, a flyer downloaded twice, and a library of a few hundred
/// rows was a few hundred images fetched again on every visit. So the bytes
/// are written down here the first time, and drawn from here after that.
///
/// **A flyer's address does not change when the flyer does.** The host files
/// each event's artwork under the event's id (`images/events/493541_s.jpg`),
/// so a flyer replaced once the lineup is announced arrives under the same URL
/// as the placeholder it replaces, and a copy kept forever would be the old
/// one forever. What the host does send is an `ETag`. So a copy is drawn with
/// no request at all for ``Freshness/window`` — the six hours everything read
/// from the site keeps — and after that the host is asked whether it has
/// changed: a conditional request whose "no" is no bytes at all rather than
/// the image. A screen refreshed by hand asks again about every flyer on it,
/// however recently — see ``image(for:checkedSince:fit:)``.
///
/// **A copy that has gone stale is still drawn at once.** Asking is done
/// behind it, and the picture changes only if the host sends different
/// bytes — see ``storedImage(for:fit:)``. Waiting on the host first left every
/// flyer a placeholder for as long as the request took each time the window
/// ran out, and for as long as the request took to fail when offline.
///
/// Not the Eventernote site: this host is where the site keeps its images,
/// and is not the one that refuses an app that asks too fast. Everything here
/// is still asked once per image, however many rows want it at once.
actor ImageCache {
    static let shared = ImageCache()

    /// How long a copy nothing has drawn is kept, and how much room all of
    /// them may take between them. Past either, the least recently drawn go
    /// first.
    private static let keep: TimeInterval = 90 * 24 * 60 * 60
    private static let diskLimit = 300 * 1024 * 1024

    /// How large a copy is decoded for where it is drawn.
    ///
    /// A list row draws a flyer no wider than 58 points, and decoded whole a
    /// flyer is the host's picture as sent: 1.4 MB on average and up to
    /// 11 MB (2048 × 1365) among the ones looked at, where a row needs a
    /// third of a megabyte. Whole, the rows of a long list pushed each other
    /// out of memory a few dozen in, and scrolling back read and decoded them
    /// again from the disk.
    nonisolated enum Fit: Sendable {
        /// The picture as the host sent it — the event's page, its larger
        /// copy on a long press, the stub, the Live Activity's poster.
        case whole
        /// Just large enough to fill ``rowBox``.
        case row

        /// What a ``row`` copy fills: the widest row's flyer, 58 by 81
        /// points (5:7), at 3×.
        static let rowBox = CGSize(width: 174, height: 244)
    }

    /// Decoded and ready to draw, for the rows scrolling past now, one cache
    /// for each ``Fit``. Readable from the main actor without a hop, which is
    /// what lets a row that has been drawn before appear already filled in
    /// rather than flashing its placeholder for a frame. `NSCache` is safe to
    /// use from any thread.
    nonisolated(unsafe) private let memory: NSCache<NSURL, UIImage> = {
        let cache = NSCache<NSURL, UIImage>()
        cache.totalCostLimit = 30 * 1024 * 1024
        return cache
    }()
    nonisolated(unsafe) private let rowMemory: NSCache<NSURL, UIImage> = {
        let cache = NSCache<NSURL, UIImage>()
        cache.totalCostLimit = 40 * 1024 * 1024
        return cache
    }()

    private nonisolated func cache(_ fit: Fit) -> NSCache<NSURL, UIImage> {
        switch fit {
        case .whole: memory
        case .row: rowMemory
        }
    }

    /// The bytes a load settled on, and whether its decoded copies may be
    /// kept: not where the cache was cleared while it was on its way.
    private struct Copy: Sendable {
        let data: Data
        let isKept: Bool
    }

    private let directory: URL
    private let session: URLSession
    /// One download per image, however many rows ask for it at once, and
    /// whatever size each will decode it at.
    private var inFlight: [URL: Task<Copy?, Never>] = [:]

    /// One picture at one size.
    private struct Decoding: Hashable {
        let url: URL
        let fit: Fit
    }

    /// The decodes going on now, one for each picture and size however many
    /// rows ask for it at once. One taken out before it is done — the cache
    /// cleared, or another picture landed under the address — is drawn by
    /// whoever waited for it and kept nowhere.
    private var decoding: [Decoding: Task<UIImage?, Never>] = [:]
    /// How many pictures are decoded at once. Off this actor, which does one
    /// thing at a time: decoded here, a screen of flyers scrolled to came in
    /// one by one, the last after all the others. Four, so a fast scroll
    /// leaves cores for everything else and holds few whole pictures at once.
    private static let decodesAtOnce = 4
    private var decodes = 0
    private var waiting: [CheckedContinuation<Void, Never>] = []
    /// When the host last vouched for each image held in memory, so a copy
    /// kept decoded past ``Freshness/window`` is asked about again rather
    /// than drawn for the rest of the launch. Only what this launch settled
    /// is here; anything missing goes to the disk to find out.
    private var validated: [URL: Date] = [:]
    /// Bumped by ``clear()``, so a download that was already on its way when
    /// the cache was emptied does not write itself straight back into it.
    private var epoch = 0

    /// What the host said about a copy when it was last asked.
    private struct Validation: Codable {
        var etag: String?
        var checked: Date
    }

    /// Anywhere else only for the tests.
    init(directory: URL = .cachesDirectory.appending(path: "Eventrail/Images", directoryHint: .isDirectory)) {
        self.directory = directory
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        // The copies are this cache's own; the shared URL cache would only
        // hold every one of them a second time.
        let configuration = URLSessionConfiguration.default
        configuration.urlCache = nil
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        session = URLSession(configuration: configuration)
        Task.detached(priority: .background) { Self.prune(directory) }
    }

    // MARK: - Asking for an image

    /// An image already decoded and in memory, or nil — asked synchronously as
    /// a view is built, so a row drawn before draws filled in.
    nonisolated func memoryImage(for url: URL, fit: Fit = .whole) -> UIImage? {
        cache(fit).object(forKey: url as NSURL)
    }

    /// A copy this device already holds, from memory or from disk, without
    /// asking the host anything — however long ago it was last asked.
    ///
    /// What a view draws first, so a stale flyer is on screen while
    /// ``image(for:checkedSince:fit:)`` asks about it rather than a placeholder.
    func storedImage(for url: URL, fit: Fit = .whole) async -> UIImage? {
        if let image = cache(fit).object(forKey: url as NSURL) { return image }
        let (file, _) = paths(for: url)
        guard let stored = Self.bytes(at: file) else { return nil }
        return await remember(stored, for: url, fit: fit)
    }

    /// An image's file, mapped rather than read in: a flyer runs from a
    /// megabyte to eleven, and a row asks for its file twice as it is first
    /// drawn — once for the picture, once to see whether the host is owed a
    /// question — where the second looks at none of it. Safe since a file
    /// here is only ever replaced whole or taken out, which leaves the one
    /// mapped as it was.
    private static func bytes(at file: URL) -> Data? {
        try? Data(contentsOf: file, options: .mappedIfSafe)
    }

    /// Which of `urls` this device holds a copy of, asking the host nothing.
    func stored(_ urls: some Sequence<URL>) -> Set<URL> {
        Set(urls.filter { FileManager.default.fileExists(atPath: paths(for: $0).image.path) })
    }

    /// The bytes this device holds for `url`, read off the disk and not kept
    /// in memory — for ``SpotlightIndex``, which makes a small copy of every
    /// flyer held and draws none of them.
    func storedData(for url: URL) -> Data? {
        Self.bytes(at: paths(for: url).image)
    }

    /// The image at `url`: from memory, from this device, or downloaded — in
    /// that order, and each downloaded once however many ask.
    ///
    /// A copy the host vouches for again comes back as the very object
    /// already held in memory, so a view can tell "unchanged" from "new" by
    /// identity and leave the picture alone.
    ///
    /// `checkedSince` is when the screen around it was last refreshed by hand.
    /// A copy whose host was last asked before then is asked about again —
    /// which is how a pull resets the six hours on the flyers as well as the
    /// rows — and one asked since is drawn as it is.
    func image(for url: URL, checkedSince: Date? = nil, fit: Fit = .whole) async -> UIImage? {
        if let image = cache(fit).object(forKey: url as NSURL), let checked = validated[url],
           Self.stands(checked, since: checkedSince) {
            return image
        }
        guard let copy = await copy(of: url, checkedSince: checkedSince) else { return nil }
        guard copy.isKept else { return await decodeInTurn(copy.data, fit: fit) }
        if let image = cache(fit).object(forKey: url as NSURL) { return image }
        return await remember(copy.data, for: url, fit: fit)
    }

    /// The image at `url` as a file of its own, the host's bytes as sent,
    /// named `name` with the extension those bytes call for — what Quick Look
    /// and the share sheet are handed, since both go by a file's name and kind
    /// and the copy kept here has neither. Fetched first as
    /// ``image(for:checkedSince:fit:)`` would, and nil where no copy can be had.
    ///
    /// Written into the temporary directory, one folder per image, and
    /// written again each time: the flyer and the name may both have changed.
    func file(for url: URL, named name: String, checkedSince: Date? = nil) async -> URL? {
        _ = await copy(of: url, checkedSince: checkedSince)
        let (stored, _) = paths(for: url)
        guard let data = Self.bytes(at: stored) else { return nil }
        let kind = CGImageSourceCreateWithData(data as CFData, nil)
            .flatMap(CGImageSourceGetType)
            .flatMap { UTType($0 as String) }
        let fileExtension = kind?.preferredFilenameExtension
            ?? (url.pathExtension.isEmpty ? "jpg" : url.pathExtension)
        let folder = URL.temporaryDirectory.appending(path: "Flyers/\(stored.lastPathComponent)", directoryHint: .isDirectory)
        let file = folder.appending(path: Self.fileName(name)).appendingPathExtension(fileExtension)
        do {
            try? FileManager.default.removeItem(at: folder)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try data.write(to: file, options: .atomic)
            return file
        } catch {
            return nil
        }
    }

    /// `name` as a file name: no slash or colon, and short enough in bytes
    /// for the extension to fit after it. Also what a ticket stub's image is
    /// named by — see ``TicketStubImage``.
    static func fileName(_ name: String) -> String {
        var kept = ""
        for character in name.replacing(/[\/:]/, with: "-").trimmingCharacters(in: .whitespacesAndNewlines) {
            guard kept.utf8.count + character.utf8.count <= 200 else { break }
            kept.append(character)
        }
        return kept.isEmpty ? "Flyer" : kept
    }

    /// Throws every copy away, from memory and from this device.
    func clear() {
        epoch += 1
        for task in inFlight.values { task.cancel() }
        inFlight = [:]
        decoding = [:]
        validated = [:]
        memory.removeAllObjects()
        rowMemory.removeAllObjects()
        try? FileManager.default.removeItem(at: directory)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    /// The bytes to draw for `url`, asking the host first where the copy
    /// held has not been vouched for since `checkedSince` — one load per
    /// address however many ask, each decoding what it is handed at its own
    /// size.
    private func copy(of url: URL, checkedSince: Date?) async -> Copy? {
        if let running = inFlight[url] { return await running.value }
        let task = Task { await load(url, checkedSince: checkedSince) }
        inFlight[url] = task
        let copy = await task.value
        // Only this download's own entry: a clear in the meantime may have
        // let a new one start under the same address.
        if inFlight[url] == task { inFlight[url] = nil }
        return copy
    }

    // MARK: - Reading, asking, writing

    /// Asked about within the window, and since any refresh by hand: drawn
    /// as it is.
    private static func stands(_ checked: Date, since checkedSince: Date?) -> Bool {
        Freshness.holds(checked) && checked > checkedSince ?? .distantPast
    }

    private func load(_ url: URL, checkedSince: Date?) async -> Copy? {
        let epoch = epoch
        let (file, sidecar) = paths(for: url)
        let stored = Self.bytes(at: file)
        let validation = (try? Data(contentsOf: sidecar))
            .flatMap { try? JSONDecoder().decode(Validation.self, from: $0) }

        if let stored {
            // Drawn now, so it is the last to go when room is short.
            try? FileManager.default.setAttributes([.modificationDate: Date.now], ofItemAtPath: file.path)
            if let validation, Self.stands(validation.checked, since: checkedSince) {
                validated[url] = validation.checked
                return Copy(data: stored, isKept: true)
            }
        }

        var request = URLRequest(url: url)
        if stored != nil, let etag = validation?.etag {
            request.setValue(etag, forHTTPHeaderField: "If-None-Match")
        }
        do {
            let (data, response) = try await session.data(for: request)
            let http = response as? HTTPURLResponse
            // Cleared while this was on its way: what it brought is drawn for
            // whoever asked, and kept nowhere — the copy held when it was
            // asked for, where the host vouched for that or sent no picture.
            guard epoch == self.epoch else {
                let drawn = http?.statusCode == 200 && Self.isImage(data) ? data : stored
                return drawn.map { Copy(data: $0, isKept: false) }
            }
            // Unchanged, whether the host says so or sends the same bytes
            // again: the copy already drawn stays, rather than being decoded
            // a second time and swapped for an identical picture.
            if let stored, http?.statusCode == 304 || (http?.statusCode == 200 && data == stored) {
                let etag = http?.statusCode == 200 ? http?.value(forHTTPHeaderField: "ETag") : validation?.etag
                write(Validation(etag: etag ?? validation?.etag, checked: .now), to: sidecar)
                validated[url] = .now
                return Copy(data: stored, isKept: true)
            }
            guard http?.statusCode == 200, Self.isImage(data) else {
                // Anything else — a missing flyer, a host having a bad moment —
                // leaves the copy already held, if there is one.
                return stored.map { Copy(data: $0, isKept: true) }
            }
            // Another picture: what was decoded from the old one goes, so
            // whoever asks next decodes this one and is handed a new object.
            memory.removeObject(forKey: url as NSURL)
            rowMemory.removeObject(forKey: url as NSURL)
            for fit in [Fit.whole, .row] { decoding[Decoding(url: url, fit: fit)] = nil }
            try? data.write(to: file, options: .atomic)
            write(Validation(etag: http?.value(forHTTPHeaderField: "ETag"), checked: .now), to: sidecar)
            validated[url] = .now
            return Copy(data: data, isKept: true)
        } catch {
            // Offline: the copy held is the best there is.
            guard epoch == self.epoch else { return nil }
            return stored.map { Copy(data: $0, isKept: true) }
        }
    }

    /// Whether the host's answer is a picture at all, without decoding it.
    private static func isImage(_ data: Data) -> Bool {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return false }
        return CGImageSourceGetType(source) != nil && CGImageSourceGetCount(source) > 0
            && CGImageSourceGetStatusAtIndex(source, 0) == .statusComplete
    }

    /// Decodes the bytes once, ready to draw, and keeps the result in memory.
    /// Decoded here rather than as the row draws, which is what keeps a list
    /// of flyers from stuttering as it scrolls.
    private func remember(_ data: Data, for url: URL, fit: Fit) async -> UIImage? {
        let key = Decoding(url: url, fit: fit)
        let task = decoding[key] ?? Task { await decodeInTurn(data, fit: fit) }
        decoding[key] = task
        let image = await task.value
        // Only the first of those waiting finds it still here, and only
        // where nothing took its place meanwhile.
        if decoding[key] == task {
            decoding[key] = nil
            if let image {
                let cost = image.cgImage.map { $0.bytesPerRow * $0.height } ?? data.count
                cache(fit).setObject(image, forKey: url as NSURL, cost: cost)
            }
        }
        return image
    }

    /// Decodes `data` off this actor once fewer than ``decodesAtOnce`` are
    /// being decoded, in the order asked.
    private func decodeInTurn(_ data: Data, fit: Fit) async -> UIImage? {
        if decodes < Self.decodesAtOnce {
            decodes += 1
        } else {
            // Handed the turn of the one that ends, which stays counted.
            await withCheckedContinuation { waiting.append($0) }
        }
        defer {
            if waiting.isEmpty { decodes -= 1 } else { waiting.removeFirst().resume() }
        }
        return await Self.decodeAside(data, fit: fit)
    }

    @concurrent private static func decodeAside(_ data: Data, fit: Fit) async -> UIImage? {
        decode(data, fit: fit)
    }

    /// The picture in `data`, ready to draw: whole, or for a ``Fit/row`` no
    /// larger than it takes to fill ``Fit/rowBox`` — turned upright, and
    /// never made larger than it was.
    static func decode(_ data: Data, fit: Fit) -> UIImage? {
        if fit == .row, let source = CGImageSourceCreateWithData(data as CFData, nil),
           let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
           let width = (properties[kCGImagePropertyPixelWidth] as? NSNumber)?.doubleValue,
           let height = (properties[kCGImagePropertyPixelHeight] as? NSNumber)?.doubleValue,
           width > 0, height > 0 {
            // Orientations 5 to 8 turn the picture a quarter.
            let isTurned = ((properties[kCGImagePropertyOrientation] as? NSNumber)?.intValue ?? 1) >= 5
            let (across, down) = isTurned ? (height, width) : (width, height)
            // Filled, so the shorter way round covers the box.
            let scale = max(Fit.rowBox.width / across, Fit.rowBox.height / down)
            if scale < 1, let small = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: Int((max(across, down) * scale).rounded(.up)),
                kCGImageSourceShouldCacheImmediately: true,
            ] as CFDictionary) {
                return UIImage(cgImage: small)
            }
        }
        return UIImage(data: data)?.preparingForDisplay() ?? UIImage(data: data)
    }

    private func write(_ validation: Validation, to sidecar: URL) {
        try? JSONEncoder().encode(validation).write(to: sidecar, options: .atomic)
    }

    /// Named by a digest of the address, with what the host said about it
    /// beside it.
    func paths(for url: URL) -> (image: URL, sidecar: URL) {
        let digest = SHA256.hash(data: Data(url.absoluteString.utf8))
            .map { String(format: "%02x", $0) }.joined()
        return (directory.appending(path: digest), directory.appending(path: "\(digest).json"))
    }

    /// Drops what nothing has drawn in ``keep``, then the least recently drawn
    /// until everything fits in ``diskLimit``.
    private static func prune(_ directory: URL) {
        let keys: [URLResourceKey] = [.contentModificationDateKey, .fileSizeKey]
        let files = ((try? FileManager.default.contentsOfDirectory(
            at: directory, includingPropertiesForKeys: keys)) ?? [])
            .filter { $0.pathExtension != "json" }
        var kept: [(file: URL, used: Date, size: Int)] = []
        let settled = Date.now.addingTimeInterval(-keep)
        for file in files {
            let values = try? file.resourceValues(forKeys: Set(keys))
            let used = values?.contentModificationDate ?? .distantPast
            if used < settled {
                remove(file)
            } else {
                kept.append((file, used, values?.fileSize ?? 0))
            }
        }
        var total = kept.reduce(0) { $0 + $1.size }
        for entry in kept.sorted(by: { $0.used < $1.used }) where total > diskLimit {
            remove(entry.file)
            total -= entry.size
        }
    }

    private static func remove(_ file: URL) {
        try? FileManager.default.removeItem(at: file)
        try? FileManager.default.removeItem(at: file.appendingPathExtension("json"))
    }
}
