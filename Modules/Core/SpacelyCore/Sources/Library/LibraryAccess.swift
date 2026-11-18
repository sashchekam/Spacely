import Foundation

/// Доступ к галерее (`PHAuthorizationStatus` для `.readWrite`) глазами домена.
///
/// `rawValue` хранится в снимке для виджетов (`WidgetSnapshot`) — не меняй.
public enum LibraryAccess: String, CaseIterable, Codable, Hashable, Sendable {
    /// Пользователя ещё не спрашивали — показываем онбординг.
    case notDetermined
    /// Полный доступ: сканируется вся галерея.
    case full
    /// Ограниченный доступ: только выбранные файлы, на обзоре — баннер «Разрешите полный доступ».
    case limited
    /// Отказ: экран-заглушка с кнопкой «Открыть Настройки».
    case denied
    /// Доступ запрещён родительским контролем или профилем — пользователь не может его выдать.
    case restricted

    /// Можно ли читать галерею (и запускать сканер).
    public var canRead: Bool { self == .full || self == .limited }
}
