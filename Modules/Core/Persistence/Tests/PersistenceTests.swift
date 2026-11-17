import Testing

/// Все тесты хранилища идут последовательно на одном контейнере (`TestContainer` из `TestSupport`):
/// на iOS 17 два контейнера с одной схемой в одном процессе ломают друг другу сохранение
/// (см. `ModelContainer.spacely`).
@Suite(.serialized) struct PersistenceTests { }
