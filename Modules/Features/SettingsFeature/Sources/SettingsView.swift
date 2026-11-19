import ComposableArchitecture
import DesignSystem
import SpacelyCore
import SwiftUI

public struct SettingsView: View {
    @Bindable
    var store: StoreOf<SettingsFeature>

    public init(store: StoreOf<SettingsFeature>) {
        self.store = store
    }

    public var body: some View {
        Form {
            Section {
                statistics
            }

            languageSection

            Section {
                Picker(selection: $store.settings.preset) {
                    ForEach(CompressionPreset.allCases, id: \.self) { preset in
                        Text(preset.title).tag(preset)
                    }
                } label: {
                    Text("Пресет", bundle: .module)
                }
                .accessibilityIdentifier("settings.preset")
                Picker(selection: $store.settings.saveMode) {
                    ForEach(SaveMode.allCases, id: \.self) { mode in
                        Text(mode.title).tag(mode)
                    }
                } label: {
                    Text("Сохранение", bundle: .module)
                }
                .accessibilityIdentifier("settings.saveMode")
                Picker(selection: $store.settings.videoCodec) {
                    ForEach(VideoCodec.allCases, id: \.self) { codec in
                        Text(codec.title).tag(codec)
                    }
                } label: {
                    Text("Кодек видео", bundle: .module)
                }
                .accessibilityIdentifier("settings.codec")
            } header: {
                Text("Сжатие по умолчанию", bundle: .module)
            } footer: {
                Text(
                    "Для каждой пачки можно выбрать другой пресет и режим. H.264 — для старых устройств и Android; HDR при этом станет SDR.",
                    bundle: .module)
            }

            Section {
                Toggle(isOn: $store.settings.removesLocation) {
                    Text("Удалять геолокацию", bundle: .module)
                }
                .accessibilityIdentifier("settings.removesLocation")
                Toggle(isOn: $store.settings.keepsLivePhotos) {
                    Text("Сохранять Live Photo", bundle: .module)
                }
                .accessibilityIdentifier("settings.keepsLivePhotos")
            } header: {
                Text("Файлы и приватность", bundle: .module)
            } footer: {
                Text(
                    "Сжатие Live Photo вместе с видео появится в следующем обновлении, пока такие файлы пропускаются. Выключите «Сохранять Live Photo», чтобы сжимать их как обычные фото.",
                    bundle: .module)
            }

            Section {
                ForEach(ExclusionReason.allCases, id: \.self) { reason in
                    Toggle(isOn: exclusion(reason)) {
                        reasonTitle(reason)
                    }
                    .accessibilityIdentifier("settings.exclusion.\(reason.rawValue)")
                }
            } header: {
                Text("Не выбирать автоматически", bundle: .module)
            } footer: {
                Text("Пропущенные файлы не выбираются автоматически, но их можно выбрать вручную.", bundle: .module)
            }

            Section {
                Toggle(isOn: $store.settings.sharesAnalytics) {
                    Text("Отправлять статистику использования", bundle: .module)
                }
                .accessibilityIdentifier("settings.sharesAnalytics")
            } footer: {
                Text(
                    "Какие экраны открываются и сколько места освобождается. Фото, имена файлов и геолокация не отправляются.",
                    bundle: .module)
            }

            Section {
                Label {
                    Text("Всё обрабатывается на устройстве — файлы никуда не отправляются.", bundle: .module)
                } icon: {
                    Image(systemName: "lock")
                        .foregroundStyle(.tint)
                }
                .font(.subheadline)
            }
        }
        .navigationTitle(Text("Настройки", bundle: .module))
        .alert($store.scope(\.$alert, action: \.alert))
        .task { await store.send(.task).finish() }
    }

    private var languageSection: some View {
        Section {
            Picker(selection: languageSelection) {
                Text("Как в системе (\(store.systemLanguage.nativeName))", bundle: .module)
                    .tag(AppLanguage?.none)
                ForEach(AppLanguage.allCases, id: \.self) { language in
                    Text(verbatim: language.nativeName).tag(AppLanguage?.some(language))
                }
            } label: {
                Text("Язык", bundle: .module)
            }
            .accessibilityIdentifier("settings.language")
            if store.needsRestart {
                Button {
                    store.send(.quitButtonTapped)
                } label: {
                    Text("Закрыть Spacely", bundle: .module)
                }
                .accessibilityIdentifier("settings.language.quit")
            }
        } footer: {
            if store.needsRestart {
                Text("Язык сменится, когда вы снова откроете Spacely.", bundle: .module)
            }
        }
    }

    private var languageSelection: Binding<AppLanguage?> {
        Binding {
            store.language
        } set: { language in
            store.send(.languageSelected(language))
        }
    }

    private var statistics: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("Сэкономлено за всё время", bundle: .module)
                .font(.subheadline)
                .foregroundStyle(.secondary)
            SavingsAmount(store.statistics?.savedBytes, style: .compact)
            if let statistics = store.statistics {
                Text("Сжато \(MediaPhrases.count(statistics.fileCount, kind: nil))", bundle: .module)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("settings.statistics")
    }

    private func exclusion(_ reason: ExclusionReason) -> Binding<Bool> {
        Binding {
            store.settings.exclusions.isActive(reason)
        } set: { isActive in
            $store.settings.exclusions.wrappedValue.set(reason, active: isActive)
        }
    }

    private func reasonTitle(_ reason: ExclusionReason) -> Text {
        switch reason {
        case .lowSavings: Text("Экономия меньше 20%", bundle: .module)
        case .slowMotion: Text("Замедленные видео", bundle: .module)
        case .cinematic: Text("Видео с киноэффектом", bundle: .module)
        case .spatial: Text("Пространственные видео", bundle: .module)
        case .sharedAlbum: Text("Файлы из общих альбомов", bundle: .module)
        case .alreadyCompressed: Text("Уже сжатые", bundle: .module)
        }
    }
}

#Preview {
    NavigationStack {
        SettingsView(
            store: Store(initialState: SettingsFeature.State()) {
                SettingsFeature()
            } withDependencies: {
                $0.context = .preview
            })
    }
}
