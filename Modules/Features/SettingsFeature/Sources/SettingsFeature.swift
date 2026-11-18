import ComposableArchitecture
import Foundation
import SpacelyCore

/// Changes are saved to `@Shared(.userSettings)` right away; the overview and lists recompute totals themselves.
///
/// The language is saved right away too, but iOS applies it only at launch: after a change the screen offers to close
/// the app.
@Reducer
public struct SettingsFeature {
    @ObservableState
    public struct State: Equatable, Sendable {
        /// Controls bind to this copy; every change goes to `userSettings`.
        public var settings: UserSettings
        @Shared(.userSettings)
        public var userSettings
        /// `nil` until loaded.
        public var statistics: CompressionStatistics?
        /// `nil`: as in the system.
        public var language: AppLanguage?
        public var currentLanguage: AppLanguage
        public var systemLanguage: AppLanguage
        /// A batch is running or paused: closing the app interrupts it.
        public var isCompressing = false
        @Presents
        public var alert: AlertState<Action.Alert>?

        public init(statistics: CompressionStatistics? = nil) {
            @Shared(.userSettings)
            var userSettings
            @Dependency(\.language)
            var language
            self.settings = userSettings
            self.statistics = statistics
            self.language = language.selected()
            self.currentLanguage = language.current()
            self.systemLanguage = language.system()
        }

        /// The chosen language differs from the one the app is running in.
        public var needsRestart: Bool {
            (language ?? systemLanguage) != currentLanguage
        }
    }

    public enum Action: BindableAction, Sendable {
        case binding(BindingAction<State>)
        case task
        case statisticsLoaded(CompressionStatistics)
        case queueUpdated(isCompressing: Bool)
        case languageSelected(AppLanguage?)
        case quitButtonTapped
        case alert(PresentationAction<Alert>)

        public enum Alert: Equatable, Sendable {
            case quit
        }
    }

    @Dependency(\.compressionHistory)
    var compressionHistory
    @Dependency(\.compressionQueue)
    var compressionQueue
    @Dependency(\.language)
    var language

    public init() { }

    public var body: some ReducerOf<Self> {
        BindingReducer()
            .onChange(of: \.settings) { _, settings in
                Reduce { state, _ in
                    state.$userSettings.withLock { $0 = settings }
                    return .none
                }
            }
        Reduce { state, action in
            switch action {
            case .binding:
                return .none
            case .task:
                return .merge(
                    .run { [compressionHistory] send in
                        if let statistics = try? await compressionHistory.statistics() {
                            await send(.statisticsLoaded(statistics))
                        }
                    },
                    .run { [compressionQueue] send in
                        for await queue in compressionQueue.updates() {
                            await send(.queueUpdated(isCompressing: queue.isCompressing))
                        }
                    }
                )
            case .statisticsLoaded(let statistics):
                state.statistics = statistics
                return .none
            case .queueUpdated(let isCompressing):
                state.isCompressing = isCompressing
                return .none
            case .languageSelected(let selected):
                guard selected != state.language else { return .none }
                state.language = selected
                if state.needsRestart {
                    state.alert = .quitToChangeLanguage(isCompressing: state.isCompressing)
                }
                return .run { [language] _ in language.select(selected) }
            case .quitButtonTapped:
                guard !state.isCompressing else {
                    state.alert = .quitToChangeLanguage(isCompressing: true)
                    return .none
                }
                return .run { [language] _ in language.quit() }
            case .alert(.presented(.quit)):
                return .run { [language] _ in language.quit() }
            case .alert:
                return .none
            }
        }
        .ifLet(\.$alert, action: \.alert)
    }
}

extension AlertState where Action == SettingsFeature.Action.Alert {
    static func quitToChangeLanguage(isCompressing: Bool) -> Self {
        AlertState {
            TextState("Язык сменится после перезапуска", bundle: .module)
        } actions: {
            ButtonState(action: .quit) {
                TextState("Закрыть Spacely", bundle: .module)
            }
            ButtonState(role: .cancel) {
                TextState("Позже", bundle: .module)
            }
        } message: {
            if isCompressing {
                TextState(
                    "Закройте Spacely и откройте снова. Сжатие прервётся: готовые файлы сохранятся, остальные можно будет продолжить.",
                    bundle: .module)
            } else {
                TextState("Закройте Spacely и откройте снова.", bundle: .module)
            }
        }
    }
}

extension CompressionQueueState {
    fileprivate var isCompressing: Bool {
        switch status {
        case .running, .paused: true
        case .idle, .finished: false
        }
    }
}
