import SwiftUI

/// `AsyncImage`, drawn through ``ImageCache`` so an image downloaded once is
/// never downloaded again for as long as it has not changed.
///
/// Starts filled in wherever the image is already decoded in memory, so a row
/// scrolled back into view does not flash its placeholder for a frame first.
///
/// Otherwise draws the copy this device holds before anything is asked, and
/// only then asks whether it is still current — so a flyer whose six hours
/// ran out is not a placeholder while the host is asked about it, and the
/// picture changes only when the host sends a different one.
///
/// Reads ``EnvironmentValues/imagesCheckedSince``, so a screen refreshed by
/// hand has every flyer on it asked about again as it draws.
struct CachedImage<Content: View, Placeholder: View>: View {
    let url: URL?
    /// How large it is decoded — see ``ImageCache/Fit``.
    var fit: ImageCache.Fit = .whole
    @ViewBuilder let content: (Image) -> Content
    @ViewBuilder let placeholder: () -> Placeholder

    @Environment(\.imagesCheckedSince) private var checkedSince

    @State private var image: UIImage?
    /// Which address ``image`` is a picture of, so a view handed a different
    /// one drops the old picture rather than showing it under the new address.
    @State private var shownURL: URL?

    init(url: URL?, fit: ImageCache.Fit = .whole,
         @ViewBuilder content: @escaping (Image) -> Content,
         @ViewBuilder placeholder: @escaping () -> Placeholder) {
        self.url = url
        self.fit = fit
        self.content = content
        self.placeholder = placeholder
        _image = State(initialValue: url.flatMap { ImageCache.shared.memoryImage(for: $0, fit: fit) })
        _shownURL = State(initialValue: url)
    }

    /// What the image is loaded for: the address, and the last refresh by
    /// hand it has to be at least as fresh as.
    private struct Load: Equatable {
        let url: URL?
        let checkedSince: Date?
    }

    /// The picture for ``url``: the one loaded for it, else — until the task
    /// below catches up with a new address — whatever memory holds for that
    /// one. Never the last address's picture for the frame in between.
    private var shown: UIImage? {
        if shownURL == url { return image }
        return url.flatMap { ImageCache.shared.memoryImage(for: $0, fit: fit) }
    }

    var body: some View {
        Group {
            if let shown {
                content(Image(uiImage: shown))
            } else {
                placeholder()
            }
        }
        .task(id: Load(url: url, checkedSince: checkedSince)) {
            guard let url else {
                image = nil
                return
            }
            if shownURL != url {
                image = ImageCache.shared.memoryImage(for: url, fit: fit)
                shownURL = url
            }
            // The copy held, stale or not, before anybody is asked. Nothing is
            // drawn once the view has moved on to another image: the load for
            // the one before, landing late, drew the old flyer over the new.
            if image == nil, let stored = await ImageCache.shared.storedImage(for: url, fit: fit),
               !Task.isCancelled {
                image = stored
            }
            // Kept rather than blanked while a new copy of the same image is
            // on its way, and kept when none comes: the old flyer beats a
            // placeholder. Set only when it is a different picture, so an
            // image the host vouched for again is not drawn a second time.
            if let loaded = await ImageCache.shared.image(for: url, checkedSince: checkedSince, fit: fit),
               !Task.isCancelled, loaded !== image {
                image = loaded
            }
        }
    }
}
