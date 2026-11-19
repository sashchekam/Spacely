import os

/// The app's unified log categories. Read them with `scripts/sim.sh oslog` or in Console with
/// `subsystem:Spacely`; the widget extension logs to the same subsystem.
///
/// Only `notice` and above reach the on-disk store (and a sysdiagnose from a device); `info` stays in memory and
/// `debug` is captured only while someone streams the log. Strings are `<private>` unless marked `.public`.
extension Logger {
    public static let subsystem = "Spacely"

    /// Deep links, routes and quick actions.
    public static let navigation = Logger(subsystem: subsystem, category: "Navigation")
    /// The SwiftData container.
    public static let storage = Logger(subsystem: subsystem, category: "Storage")
    public static let scanner = Logger(subsystem: subsystem, category: "LibraryScanner")
    /// The queue and its background activity.
    public static let queue = Logger(subsystem: subsystem, category: "CompressionQueue")
    public static let videoCompressor = Logger(subsystem: subsystem, category: "VideoCompressor")
    public static let comparison = Logger(subsystem: subsystem, category: "Comparison")
    public static let libraryWriter = Logger(subsystem: subsystem, category: "LibraryWriter")
    public static let widget = Logger(subsystem: subsystem, category: "Widget")
    /// Fetching Firebase Remote Config and checking its values.
    public static let remoteConfig = Logger(subsystem: subsystem, category: "RemoteConfig")
    /// Every analytics event (`debug`), sent or not, and changes of consent.
    public static let analytics = Logger(subsystem: subsystem, category: "Analytics")
}
