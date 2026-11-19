import ComposableArchitecture
import Foundation
import SpacelyCore
import Testing

@testable import SettingsFeature

@MainActor
struct SettingsFeatureTests {
    /// A separate settings storage, so changes don't leak into parallel tests.
    func isolatedState(language: LanguageClient = .testValue) -> SettingsFeature.State {
        withDependencies {
            $0.defaultFileStorage = .inMemory
            $0.language = language
        } operation: {
            SettingsFeature.State()
        }
    }

    func language(current: AppLanguage, selected: AppLanguage? = nil, system: AppLanguage) -> LanguageClient {
        var client = LanguageClient.testValue
        client.current = { current }
        client.selected = { selected }
        client.system = { system }
        return client
    }

    @Test func loadsStatistics() async {
        let statistics = CompressionStatistics(fileCount: 3, savedBytes: 1_000)
        let store = TestStore(initialState: isolatedState()) {
            SettingsFeature()
        } withDependencies: {
            $0.compressionHistory.statistics = { statistics }
            $0.compressionQueue.updates = { .finished }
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
        await store.send(.binding(.set(\.settings.sharesAnalytics, false))) {
            $0.settings.sharesAnalytics = false
            $0.$userSettings.withLock { $0.sharesAnalytics = false }
        }
        #expect(store.state.userSettings.compressionSettings.preset == .maximum)
        #expect(!store.state.userSettings.exclusions.isActive(.lowSavings))
        #expect(!store.state.userSettings.sharesAnalytics)
    }

    @Test func tracksRunningCompression() async {
        let store = TestStore(initialState: isolatedState()) {
            SettingsFeature()
        } withDependencies: {
            $0.compressionHistory.statistics = { throw CancellationError() }
            $0.compressionQueue.updates = {
                AsyncStream { continuation in
                    continuation.yield(CompressionQueueState(status: .running))
                    continuation.yield(CompressionQueueState(status: .finished))
                    continuation.finish()
                }
            }
        }
        await store.send(.task)
        await store.receive(\.queueUpdated) {
            $0.isCompressing = true
        }
        await store.receive(\.queueUpdated) {
            $0.isCompressing = false
        }
    }

    @Test func choosingAnotherLanguageOffersToQuit() async {
        let selections = LockIsolated<[AppLanguage?]>([])
        let quits = LockIsolated(0)
        let store = TestStore(initialState: isolatedState(language: language(current: .russian, system: .russian))) {
            SettingsFeature()
        } withDependencies: {
            $0.language.select = { language in selections.withValue { $0.append(language) } }
            $0.language.quit = { quits.withValue { $0 += 1 } }
        }
        await store.send(.languageSelected(.german)) {
            $0.language = .german
            $0.alert = .quitToChangeLanguage(isCompressing: false)
        }
        #expect(store.state.needsRestart)
        #expect(selections.value == [.german])
        await store.send(.alert(.presented(.quit))) {
            $0.alert = nil
        }
        #expect(quits.value == 1)
    }

    @Test func choosingTheRunningLanguageNeedsNoRestart() async {
        let selections = LockIsolated<[AppLanguage?]>([])
        let store = TestStore(initialState: isolatedState(language: language(current: .english, system: .english))) {
            SettingsFeature()
        } withDependencies: {
            $0.language.select = { language in selections.withValue { $0.append(language) } }
        }
        await store.send(.languageSelected(.english)) {
            $0.language = .english
        }
        await store.send(.languageSelected(nil)) {
            $0.language = nil
        }
        #expect(!store.state.needsRestart)
        #expect(selections.value == [.english, nil])
    }

    @Test func returningToTheSystemLanguageNeedsRestart() async {
        let client = language(current: .german, selected: .german, system: .russian)
        let store = TestStore(initialState: isolatedState(language: client)) {
            SettingsFeature()
        } withDependencies: {
            $0.language.select = { _ in }
        }
        #expect(!store.state.needsRestart)
        await store.send(.languageSelected(nil)) {
            $0.language = nil
            $0.alert = .quitToChangeLanguage(isCompressing: false)
        }
        await store.send(.alert(.dismiss)) {
            $0.alert = nil
        }
        #expect(store.state.needsRestart)
    }

    @Test func quitButtonWarnsOnlyDuringCompression() async {
        let quits = LockIsolated(0)
        var state = isolatedState(language: language(current: .russian, selected: .french, system: .russian))
        state.isCompressing = true
        let store = TestStore(initialState: state) {
            SettingsFeature()
        } withDependencies: {
            $0.language.quit = { quits.withValue { $0 += 1 } }
        }
        await store.send(.quitButtonTapped) {
            $0.alert = .quitToChangeLanguage(isCompressing: true)
        }
        #expect(quits.value == 0)
        await store.send(.alert(.dismiss)) {
            $0.alert = nil
        }
        await store.send(.queueUpdated(isCompressing: false)) {
            $0.isCompressing = false
        }
        await store.send(.quitButtonTapped)
        #expect(quits.value == 1)
    }
}
