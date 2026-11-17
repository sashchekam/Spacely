import ComposableArchitecture
import Foundation
import SpacelyCore
import Testing

@testable import SettingsFeature

@MainActor
struct SettingsFeatureTests {
    /// Состояние со своим хранилищем настроек: изменения не попадают в параллельные тесты.
    func isolatedState() -> SettingsFeature.State {
        withDependencies {
            $0.defaultFileStorage = .inMemory
        } operation: {
            SettingsFeature.State()
        }
    }

    @Test func loadsStatistics() async {
        let statistics = CompressionStatistics(fileCount: 3, savedBytes: 1_000)
        let store = TestStore(initialState: isolatedState()) {
            SettingsFeature()
        } withDependencies: {
            $0.compressionHistory.statistics = { statistics }
        }
        await store.send(.task)
        await store.receive(\.statisticsLoaded) {
            $0.statistics = statistics
        }
    }

    @Test func changesAreSavedToUserSettings() async {
        let store = TestStore(initialState: isolatedState()) { SettingsFeature() }
        await store.send(.binding(.set(\.settings.preset, .maximum))) {
            $0.settings.preset = .maximum
            $0.$userSettings.withLock { $0.preset = .maximum }
        }
        var exclusions = ExclusionSettings.default
        exclusions.set(.lowSavings, active: false)
        await store.send(.binding(.set(\.settings.exclusions, exclusions))) {
            $0.settings.exclusions = exclusions
            $0.$userSettings.withLock { $0.exclusions = exclusions }
        }
        #expect(store.state.userSettings.compressionSettings.preset == .maximum)
        #expect(!store.state.userSettings.exclusions.isActive(.lowSavings))
    }
}
