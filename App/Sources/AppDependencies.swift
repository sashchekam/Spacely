import ComposableArchitecture

/// Composition root: здесь живые реализации из Core-модулей подставляются в клиенты зависимостей,
/// объявленные в SpacelyCore. Фичи видят только интерфейсы.
enum AppDependencies {
    static func prepare(_ options: LaunchOptions) {
        prepareDependencies { values in
            #if DEBUG
                if options.useMocks {
                    // Все клиенты отдают previewValue — фейковые данные без доступа к галерее.
                    values.context = .preview
                    return
                }
            #endif
            // Живые реализации появятся вместе с клиентами (этапы 1–5), например:
            // values.photoLibrary = .live()
            _ = values
        }
    }
}
