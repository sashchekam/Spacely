import Foundation
import SpacelyCore
import os

/// Снимок для виджетов в общем контейнере App Group: приложение пишет (`WidgetSnapshotClient.live`),
/// расширение виджетов читает. Один маленький JSON-файл, запись атомарная.
public struct WidgetSnapshotStore: Sendable {
    /// Снимок и время, когда приложение его посчитало: по нему виджет замечает устаревшие данные.
    public struct Record: Codable, Equatable, Sendable {
        public var snapshot: WidgetSnapshot
        public var date: Date

        public init(snapshot: WidgetSnapshot, date: Date) {
            self.snapshot = snapshot
            self.date = date
        }
    }

    /// `nil` — общего контейнера нет (у сборки нет entitlement App Group): запись ничего не делает,
    /// чтение возвращает `nil`, и виджет предлагает открыть приложение.
    public let fileURL: URL?

    public init(fileURL: URL?) {
        self.fileURL = fileURL
    }

    /// Ключ Info.plist с идентификатором App Group (`Constants.appGroupInfoKey` в манифесте Tuist) —
    /// одинаковый у приложения и расширения.
    public static let appGroupInfoKey = "SpacelyAppGroup"

    /// Файл в контейнере App Group из Info.plist текущего процесса.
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
