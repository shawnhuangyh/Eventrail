import Testing
import UIKit
@testable import Eventrail

/// How large ``ImageCache`` decodes a flyer for where it is drawn.
struct ImageCacheTests {
    /// A plain picture of `width` by `height` pixels, as PNG bytes.
    private func picture(_ width: Int, _ height: Int) -> Data {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: CGSize(width: width, height: height), format: format)
            .pngData { context in
                UIColor.systemTeal.setFill()
                context.fill(CGRect(x: 0, y: 0, width: width, height: height))
            }
    }

    private func pixels(_ image: UIImage?) -> (width: Int, height: Int)? {
        image?.cgImage.map { ($0.width, $0.height) }
    }

    @Test func aRowDecodesAFlyerJustLargeEnoughToFillIt() throws {
        // The largest flyer looked at: filled into a 5:7 row, its height is
        // what has to cover the box.
        let wide = try #require(pixels(ImageCache.decode(picture(2048, 1365), fit: .row)))
        #expect(wide.height >= Int(ImageCache.Fit.rowBox.height))
        #expect(wide.height <= Int(ImageCache.Fit.rowBox.height) + 1)
        #expect(wide.width >= Int(ImageCache.Fit.rowBox.width))

        // Taller than the box's shape: its width covers it.
        let tall = try #require(pixels(ImageCache.decode(picture(1000, 2000), fit: .row)))
        #expect(tall.width >= Int(ImageCache.Fit.rowBox.width))
        #expect(tall.width <= Int(ImageCache.Fit.rowBox.width) + 1)
        #expect(tall.height >= Int(ImageCache.Fit.rowBox.height))
    }

    @Test func aFlyerIsNeverDecodedLargerThanItIs() throws {
        let small = try #require(pixels(ImageCache.decode(picture(120, 90), fit: .row)))
        #expect(small.width == 120 && small.height == 90)

        let whole = try #require(pixels(ImageCache.decode(picture(2048, 1365), fit: .whole)))
        #expect(whole.width == 2048 && whole.height == 1365)
    }

    @Test func somethingThatIsNotAPictureDecodesToNothing() {
        #expect(ImageCache.decode(Data("<html>Not here</html>".utf8), fit: .row) == nil)
        #expect(ImageCache.decode(Data("<html>Not here</html>".utf8), fit: .whole) == nil)
    }

    /// A cache of its own holding `pictures` on disk, none of them decoded.
    private func cache(holding pictures: [URL: Data]) async throws -> ImageCache {
        let directory = URL.temporaryDirectory.appending(path: "images-\(UUID().uuidString)", directoryHint: .isDirectory)
        let cache = ImageCache(directory: directory)
        for (url, data) in pictures { try data.write(to: await cache.paths(for: url).image) }
        return cache
    }

    private func address(_ n: Int) -> URL { URL(string: "https://example.com/\(n).jpg")! }

    @Test func aFlyerManyRowsAskForAtOnceIsDecodedOnce() async throws {
        let url = address(1)
        let cache = try await cache(holding: [url: picture(1000, 1414)])
        let asks = (0 ..< 12).map { _ in Task.detached { await cache.storedImage(for: url, fit: .row) } }
        var images: [UIImage?] = []
        for ask in asks { images.append(await ask.value) }
        let first = try #require(images.first ?? nil)
        #expect(images.allSatisfy { $0 === first })
        #expect(cache.memoryImage(for: url, fit: .row) === first)
        // The whole picture is another decode, at its own size.
        #expect(pixels(await cache.storedImage(for: url))?.width == 1000)
    }

    /// More than are decoded at once: each gets its turn.
    @Test func everyFlyerAskedForAtOnceComes() async throws {
        let urls = (0 ..< 20).map(address)
        let cache = try await cache(holding: Dictionary(uniqueKeysWithValues: urls.map { ($0, picture(400, 560)) }))
        let asks = urls.map { url in Task.detached { await cache.storedImage(for: url, fit: .row) } }
        for ask in asks { #expect(await ask.value != nil) }
        #expect(urls.allSatisfy { cache.memoryImage(for: $0, fit: .row) != nil })
    }

    /// Whichever comes first, nothing decoded for a cleared cache is kept.
    @Test func aFlyerStillBeingDecodedIsNotKeptOnceTheCacheIsCleared() async throws {
        let url = address(1)
        for _ in 0 ..< 5 {
            let cache = try await cache(holding: [url: picture(2000, 2828)])
            async let drawn = cache.storedImage(for: url)
            async let cleared: Void = cache.clear()
            _ = await (drawn, cleared)
            #expect(cache.memoryImage(for: url) == nil)
        }
    }
}
