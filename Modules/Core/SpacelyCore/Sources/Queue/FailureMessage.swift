import Foundation

extension CompressionJob {
    /// Причина ошибки по-человечески — для списка неудач (`failureMessage`).
    public static func failureMessage(for error: any Error) -> String {
        switch error {
        case let error as LibraryError:
            return String(localized: error.failureDescription)
        case let error as CompressionError:
            return String(localized: error.failureDescription)
        default:
            return error.localizedDescription
        }
    }
}

extension LibraryError {
    fileprivate var failureDescription: LocalizedStringResource {
        switch self {
        case .assetNotFound:
            return LocalizedStringResource("Файла больше нет в галерее", bundle: .module)
        case .downloadRequired:
            return LocalizedStringResource("Оригинал не загружен из iCloud", bundle: .module)
        case .loadFailed(let reason):
            return LocalizedStringResource("Не удалось получить оригинал: \(reason)", bundle: .module)
        case .insufficientSpace(let required, let available):
            let requiredText = required.formatted(.byteCount(style: .file))
            let availableText = available.formatted(.byteCount(style: .file))
            return LocalizedStringResource(
                "Не хватает места: нужно ≈ \(requiredText), свободно \(availableText)", bundle: .module)
        case .saveFailed(let reason):
            return LocalizedStringResource("«Фото» не сохранили сжатый файл: \(reason)", bundle: .module)
        case .deletionDeclined:
            return LocalizedStringResource("Удаление оригиналов отменено", bundle: .module)
        case .deletionFailed(let reason):
            return LocalizedStringResource("Не удалось удалить оригиналы: \(reason)", bundle: .module)
        }
    }
}

extension CompressionError {
    fileprivate var failureDescription: LocalizedStringResource {
        switch self {
        case .unreadableSource:
            return LocalizedStringResource("Файл не читается", bundle: .module)
        case .unsupportedFormat:
            return LocalizedStringResource("Формат не поддерживается", bundle: .module)
        case .encodingFailed(let reason):
            return LocalizedStringResource("Ошибка кодирования: \(reason)", bundle: .module)
        case .invalidResult(let reason):
            return LocalizedStringResource("Результат не прошёл проверку: \(reason)", bundle: .module)
        }
    }
}
