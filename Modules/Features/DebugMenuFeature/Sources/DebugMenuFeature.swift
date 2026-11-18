import ComposableArchitecture
import Foundation
import SpacelyCore

/// Developer tools. Debug builds open it by shaking the device (`AppFeature.Action.deviceShaken`) or with the
/// `spacely://debug` link.
@Reducer
public struct DebugMenuFeature {
    @ObservableState
    public struct State: Equatable, Sendable {
        public var build: BuildInfo

        public init() {
            @Dependency(\.buildInfo)
            var buildInfo
            self.build = buildInfo.current()
        }
    }

    public enum Action: Sendable {
        case closeButtonTapped
    }

    @Dependency(\.dismiss)
    var dismiss

    public init() { }

    public var body: some ReducerOf<Self> {
        Reduce { _, action in
            switch action {
            case .closeButtonTapped:
                return .run { [dismiss] _ in await dismiss() }
            }
        }
    }
}
