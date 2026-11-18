import Foundation
import SpacelyCore
import os

/// The app writes (`WidgetSnapshotClient.live`), the widget extension reads. One small JSON file, written atomically.
public struct WidgetSnapshotStore: Sendable {
    /// The widget uses the date to detect stale data.
    public struct Record: Codable, Equatable, Sendable {
        public var snapshot: WidgetSnapshot
        public var date: Date
        /// The language chosen in the app, `nil` to follow the system. The widget's process has its own preferences
        /// and doesn't see the app's choice otherwise.
        public var language: AppLanguage?

        public init(snapshot: WidgetSnapshot, date: Date, language: AppLanguage? = nil) {
            self.snapshot = snapshot
            self.date = date
            self.language = language
        }
    }

    /// `nil` without a shared container (the build has no App Group entitlement): writes do nothing, reads return
    /// `nil`, and the widget offers to open the app.
    public let fileURL: URL?

    public init(fileURL: URL?) {
        self.fileURL = fileURL
    }

    /// The Info.plist key with the App Group identifier (`Constants.appGroupInfoKey` in the Tuist manifest), the same
    /// for the app and the extension.
    public static let appGroupInfoKey = "SpacelyAppGroup"

    /// From the current process's Info.plist.
    public static let shared: WidgetSnapshotStore = {
        guard let group = Bundle.main.object(forInfoDictionaryKey: appGroupInfoKey) as? String else {
            logger.error("В Info.plist нет \(appGroupInfoKey, privacy: .public) — снимок для виджетов не хранится")
            return WidgetSnapshotStore(fileURL: nil)
        }
        guard let container = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group) else {
            logger.error("Нет контейнера \(group, privacy: .public) — проверь entitlement App Group")
            return WidgetSnapshotStore(fileURL: nil)
        }
        return WidgetSnapshotStore(fileURL: container.appending(path: "WidgetSnapshot.json"))
    }()

    public func load() -> Record? {
        guard let fileURL, let data = try? Data(contentsOf: fileURL) else { return nil }
        do {
            return try JSONDecoder().decode(Record.self, from: data)
        } catch {
            logger.error("Снимок для виджетов не читается: \(error, privacy: .public)")
            return nil
        }
    }

    public func save(_ record: Record) throws {
        guard let fileURL else { return }
        try JSONEncoder().encode(record).write(to: fileURL, options: .atomic)
    }
}

let logger = Logger(subsystem: "Spacely", category: "WidgetData")
