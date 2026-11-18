import Testing

/// All store tests run serially on one container (`TestContainer` from `TestSupport`): on iOS 17 two containers with
/// the same schema in one process break each other's saves (see `ModelContainer.spacely`).
@Suite(.serialized) struct PersistenceTests { }
