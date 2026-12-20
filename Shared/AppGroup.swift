import Foundation

/// The App Group: the one container an app and its extension both read — the
/// iPhone app and its widgets, and on the watch the watch app and its
/// complications.
///
/// A group is a device's own. The phone and the watch name the same one and
/// hold a container each, so nothing written here crosses between them; that
/// is WatchConnectivity's work (``WatchLibrary``).
nonisolated enum AppGroup {
    static let id = "group.moe.shawn.Eventrail"

    /// Nil where the build is not signed for the group.
    static var container: URL? {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: id)
    }
}
