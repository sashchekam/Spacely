import ComposableArchitecture
import DesignSystem
import SpacelyCore
import SwiftUI

/// Шторка настроек сжатия по макету: пресеты с прогнозом, «Дополнительно», «Заменить / Копия», прогноз, «Сжать».
/// На iPad открывается в правой колонке рядом со списком.
public struct CompressionSetupView: View {
    @Bindable
    var store: StoreOf<CompressionSetupFeature>

    public init(store: StoreOf<CompressionSetupFeature>) {
        self.store = store
    }

    public var body: some View {
        NavigationStack {
            content
                .background(.screenBackground)
                .navigationTitle(title)
                .navigationBarTitleDisplayMode(.inline)
                .navigationDestination(isPresented: $store.showsAdvanced) {
                    AdvancedSettingsView(store: store)
                }
                .task { await store.send(.task).finish() }
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button {
                            store.send(.cancelButtonTapped)
                        } label: {
                            Label {
                                Text("Закрыть", bundle: .module)
                            } icon: {
                                Image(systemName: "xmark")
                            }
                        }
                        .keyboardShortcut(.cancelAction)
                        .accessibilityIdentifier("compressionSetup.cancel")
                    }
                }
        }
    }

    private var title: Text {
        guard store.items != nil else { return Text("Сжатие", bundle: .module) }
        return Text("Сжатие \(MediaPhrases.count(store.acceptedItems.count, kind: store.kind))", bundle: .module)
    }

    @ViewBuilder
    private var content: some View {
        if store.items == nil {
            ProgressView {
                Text("Подбираем файлы…", bundle: .module)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            ScrollView {
                VStack(alignment: .leading, spacing: 8) {
                    presets
                    advancedRow
                        .padding(.top, 4)
                    saveModePicker
                        .padding(.top, 14)
                    forecast
                        .padding(.top, 12)
                    notes
                        .padding(.top, 4)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
            }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                startButton
            }
        }
    }

    // MARK: - Пресеты

    private var presets: some View {
        VStack(spacing: 8) {
            ForEach(CompressionPreset.allCases, id: \.self) { preset in
                presetCard(preset)
            }
        }
    }

    private func presetCard(_ preset: CompressionPreset) -> some View {
        let isSelected = store.settings.preset == preset
        let output = store.state.estimate(for: preset).estimatedSize
        return Button {
            store.send(.presetTapped(preset), animation: .snappy)
        } label: {
            HStack(spacing: 12) {
                Image(systemName: isSelected ? "largecircle.fill.circle" : "circle")
                    .font(.title3)
                    .foregroundStyle(isSelected ? AnyShapeStyle(.tint) : AnyShapeStyle(Color(uiColor: .systemGray3)))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    // Бейдж «Рекомендуем» переносится под название, если рядом не помещается.
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 6) {
                            presetTitle(preset)
                        }
                        VStack(alignment: .leading, spacing: 2) {
                            presetTitle(preset)
                        }
                    }
                    description(of: preset)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 8)
                Text("≈ \(output.formatted(.byteCount(style: .file)))", bundle: .module)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity, minHeight: 62, alignment: .leading)
            .background(.cardBackground, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(isSelected ? AnyShapeStyle(.tint) : AnyShapeStyle(.clear), lineWidth: 2)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
        .accessibilityIdentifier("compressionSetup.preset.\(preset.rawValue)")
    }

    @ViewBuilder
    private func presetTitle(_ preset: CompressionPreset) -> some View {
        Text(preset.title)
            .font(.headline)
            .fixedSize(horizontal: false, vertical: true)
        if preset == .default {
            Text("Рекомендуем", bundle: .module)
                .font(.caption2.weight(.semibold))
                .foregroundStyle(.tint)
                .padding(.horizontal, 7)
                .padding(.vertical, 1)
                .background(.accentSoft, in: Capsule())
                .fixedSize()
        }
    }

    private func description(of preset: CompressionPreset) -> Text {
        switch (preset, store.hasVideos, store.hasPhotos) {
        case (.highQuality, true, false):
            Text("Исходное разрешение, почти без потерь", bundle: .module)
        case (.highQuality, false, true):
            Text("Исходный размер, качество 85%", bundle: .module)
        case (.highQuality, _, _):
            Text("Исходное разрешение, почти без потерь", bundle: .module)
        case (.balanced, true, false):
            Text("До 1080p, до 60 кадров/с", bundle: .module)
        case (.balanced, false, true):
            Text("До 12 Мп, качество 70%", bundle: .module)
        case (.balanced, _, _):
            Text("Видео до 1080p, фото до 12 Мп", bundle: .module)
        case (.maximum, true, false):
            Text("До 720p, 30 кадров/с", bundle: .module)
        case (.maximum, false, true):
            Text("До 5 Мп, качество 50%", bundle: .module)
        case (.maximum, _, _):
            Text("Видео до 720p, фото до 5 Мп", bundle: .module)
        }
    }

    private var advancedRow: some View {
        Button {
            store.send(.advancedButtonTapped)
        } label: {
            HStack {
                Text("Дополнительно", bundle: .module)
                    .foregroundStyle(.primary)
                Spacer(minLength: 8)
                Text(
                    store.settings.preset == nil
                        ? String(localized: "Свои · \(advancedSummary)", bundle: .module) : advancedSummary
                )
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                Image(systemName: "chevron.forward")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.tertiary)
            }
            .padding(.horizontal, 14)
            .frame(minHeight: 48)
            .background(.cardBackground, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("compressionSetup.advanced")
    }

    /// «HEVC · 1080p · AAC» или «HEIC · 70%».
    private var advancedSummary: String {
        let settings = store.settings
        if store.hasVideos || !store.hasPhotos {
            let audio =
                settings.video.audio == .removed
                ? String(localized: "без звука", bundle: .module) : "AAC"
            return [
                String(localized: settings.video.codec.title), String(localized: settings.video.resolution.title),
                audio,
            ].joined(separator: " · ")
        }
        return "HEIC · \(settings.photo.quality.formatted(.percent.precision(.fractionLength(0))))"
    }

    // MARK: - Оригиналы

    private var saveModePicker: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("После сжатия", bundle: .module)
                .font(.footnote)
                .foregroundStyle(.secondary)
                .padding(.leading, 14)
            Picker(selection: $store.saveMode) {
                ForEach(SaveMode.allCases, id: \.self) { mode in
                    Text(mode.title).tag(mode)
                }
            } label: {
                Text("Что делать с оригиналами", bundle: .module)
            }
            .pickerStyle(.segmented)
            .accessibilityIdentifier("compressionSetup.saveMode")
            Group {
                switch store.saveMode {
                case .replace:
                    Text(
                        "Оригиналы удалятся после сжатия — система один раз спросит подтверждение. С «Фото iCloud» они удалятся и на других устройствах.",
                        bundle: .module)
                case .copy:
                    Text("Оригиналы останутся. Удалить их можно позже на экране результата.", bundle: .module)
                }
            }
            .font(.footnote)
            .foregroundStyle(.secondary)
            .padding(.horizontal, 14)
        }
    }

    // MARK: - Прогноз

    private var forecast: some View {
        let estimate = store.estimate
        return HStack(alignment: .bottom) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Прогноз", bundle: .module)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                Text(
                    "\(estimate.originalSize.formatted(.byteCount(style: .file))) → ≈ \(estimate.estimatedSize.formatted(.byteCount(style: .file)))",
                    bundle: .module
                )
                .font(.system(.title3, design: .rounded, weight: .bold))
                .monospacedDigit()
                .contentTransition(.numericText(value: Double(estimate.estimatedSize)))
            }
            Spacer(minLength: 8)
            VStack(alignment: .trailing, spacing: 2) {
                Group {
                    switch store.saveMode {
                    case .replace: Text("освободится", bundle: .module)
                    case .copy: Text("после удаления оригиналов", bundle: .module)
                    }
                }
                .font(.footnote)
                .foregroundStyle(.secondary)
                Text("≈ \(estimate.savedBytes.formatted(.byteCount(style: .file)))", bundle: .module)
                    .font(.system(.title3, design: .rounded, weight: .bold))
                    .foregroundStyle(.tint)
                    .monospacedDigit()
                    .contentTransition(.numericText(value: Double(estimate.savedBytes)))
            }
        }
        .animation(.snappy, value: estimate)
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .background(.cardBackground, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("compressionSetup.summary")
    }

    // MARK: - Предупреждения

    @ViewBuilder
    private var notes: some View {
        if let message = store.errorMessage {
            note(systemImage: "exclamationmark.triangle", Text(message), isError: true)
                .accessibilityIdentifier("compressionSetup.error")
        }
        if store.items?.isEmpty == true {
            note(systemImage: "checkmark.circle", Text("Здесь нечего сжимать: всё уже оптимально.", bundle: .module))
        }
        if store.hdrToSDRCount > 0 {
            note(
                systemImage: "sun.max",
                Text(
                    "HDR-видео (\(store.hdrToSDRCount)) станут SDR: H.264 не хранит HDR. Выберите HEVC в «Дополнительно», чтобы сохранить HDR.",
                    bundle: .module))
        }
        if store.rawCount > 0 {
            note(
                systemImage: "camera.aperture",
                Text(
                    "RAW-файлы (\(store.rawCount)) станут HEIC: возможности RAW-обработки будут потеряны.",
                    bundle: .module))
        }
        if store.editedCount > 0 {
            note(
                systemImage: "wand.and.stars",
                Text(
                    "Правки из «Фото» (файлов: \(store.editedCount)) сохранятся в сжатой копии, но отменить их будет нельзя.",
                    bundle: .module))
        }
        if store.slowMotionCount > 0 {
            note(
                systemImage: "slowmo",
                Text(
                    "Замедленные видео (\(store.slowMotionCount)) сохранятся с эффектом замедления, но изменить участок замедления будет нельзя.",
                    bundle: .module))
        }
        ForEach(store.state.skipped, id: \.restriction) { skipped in
            note(
                systemImage: "forward",
                Text(
                    "Пропустим \(skipped.count): \(String(localized: skipped.restriction.explanation))", bundle: .module
                ))
        }
        if store.missingCount > 0 {
            note(
                systemImage: "questionmark.circle",
                Text(
                    "Не нашли в галерее: \(store.missingCount). При ограниченном доступе приложение видит только разрешённые файлы.",
                    bundle: .module))
        }
    }

    private func note(systemImage: String, _ text: Text, isError: Bool = false) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Image(systemName: systemImage)
                .foregroundStyle(isError ? AnyShapeStyle(.red) : AnyShapeStyle(.secondary))
                .accessibilityHidden(true)
            text
                .font(.footnote)
                .foregroundStyle(isError ? AnyShapeStyle(.red) : AnyShapeStyle(.secondary))
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 14)
        .padding(.top, 4)
    }

    // MARK: - Сжать

    private var startButton: some View {
        Button {
            store.send(.startButtonTapped)
        } label: {
            Group {
                if store.isStarting {
                    ProgressView()
                } else {
                    Text("Сжать \(MediaPhrases.count(store.acceptedItems.count, kind: store.kind))", bundle: .module)
                }
            }
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(.borderedProminent)
        .controlSize(.large)
        .disabled(!store.canStart)
        .keyboardShortcut(.defaultAction)
        .accessibilityIdentifier("compressionSetup.start")
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .background(.screenBackground)
    }
}

/// «Дополнительно»: кодек, разрешение, битрейт, частота кадров, звук, качество фото — с живым прогнозом.
private struct AdvancedSettingsView: View {
    @Bindable
    var store: StoreOf<CompressionSetupFeature>

    var body: some View {
        Form {
            if store.hasVideos || !store.hasPhotos {
                videoSection
            }
            if store.hasPhotos || !store.hasVideos {
                photoSection
            }
            Section {
                Toggle(isOn: $store.settings.removesLocation) {
                    Text("Удалять геолокацию", bundle: .module)
                }
                if store.hasPhotos {
                    Toggle(isOn: $store.settings.keepsLivePhotos) {
                        Text("Сохранять Live Photo", bundle: .module)
                    }
                }
            } footer: {
                if store.hasPhotos {
                    Text(
                        "Пока Live Photo со включённым «Сохранять Live Photo» пропускаются; выключите, чтобы сжать их как обычные фото.",
                        bundle: .module)
                }
            }
            Section {
                Button {
                    store.send(.resetAdvancedButtonTapped, animation: .default)
                } label: {
                    Text("Сбросить", bundle: .module)
                }
                .accessibilityIdentifier("compressionSetup.advanced.reset")
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            forecast
        }
        .navigationTitle(Text("Дополнительно", bundle: .module))
        .navigationBarTitleDisplayMode(.inline)
    }

    private var videoSection: some View {
        Section {
            Picker(selection: $store.settings.video.codec) {
                ForEach(VideoCodec.allCases, id: \.self) { codec in
                    Text(codec.title).tag(codec)
                }
            } label: {
                Text("Кодек", bundle: .module)
            }
            .accessibilityIdentifier("compressionSetup.advanced.codec")
            Picker(selection: $store.settings.video.resolution) {
                ForEach(VideoResolutionLimit.allCases, id: \.self) { resolution in
                    Text(resolution.title).tag(resolution)
                }
            } label: {
                Text("Разрешение", bundle: .module)
            }
            Picker(selection: $store.settings.video.frameRate) {
                ForEach(FrameRateLimit.allCases, id: \.self) { frameRate in
                    Text(frameRate.title).tag(frameRate)
                }
            } label: {
                Text("Частота кадров", bundle: .module)
            }
            bitrate
            Picker(selection: $store.settings.video.audio) {
                ForEach(audioOptions, id: \.self) { audio in
                    audioTitle(audio).tag(audio)
                }
            } label: {
                Text("Звук", bundle: .module)
            }
        } header: {
            Text("Видео", bundle: .module)
        } footer: {
            Text(
                "H.264 — для старых устройств и Android; HDR при этом станет SDR. Разрешение и частота кадров не бывают выше исходных.",
                bundle: .module)
        }
    }

    private var isRelativeBitrate: Binding<Bool> {
        Binding {
            if case .fractionOfSource = store.settings.video.bitrate { return true }
            return false
        } set: { relative in
            $store.settings.video.bitrate.wrappedValue = relative ? .fractionOfSource(0.6) : .bitsPerSecond(5_000_000)
        }
    }

    @ViewBuilder
    private var bitrate: some View {
        Picker(selection: isRelativeBitrate) {
            Text("Доля исходного", bundle: .module).tag(true)
            Text("Фиксированный", bundle: .module).tag(false)
        } label: {
            Text("Битрейт", bundle: .module)
        }
        switch store.settings.video.bitrate {
        case .fractionOfSource(let fraction):
            VStack(alignment: .leading) {
                LabeledContent {
                    Text(fraction.formatted(.percent.precision(.fractionLength(0))))
                        .monospacedDigit()
                } label: {
                    Text("Качество", bundle: .module)
                }
                Slider(
                    value: Binding {
                        fraction
                    } set: {
                        $store.settings.video.bitrate.wrappedValue = .fractionOfSource(($0 * 20).rounded() / 20)
                    },
                    in: 0.2...0.9
                ) {
                    Text("Доля битрейта исходника", bundle: .module)
                }
            }
        case .bitsPerSecond(let bitsPerSecond):
            VStack(alignment: .leading) {
                LabeledContent {
                    Text(
                        "\((Double(bitsPerSecond) / 1_000_000).formatted(.number.precision(.fractionLength(0...1)))) Мбит/с",
                        bundle: .module
                    )
                    .monospacedDigit()
                } label: {
                    Text("Качество", bundle: .module)
                }
                Slider(
                    value: Binding {
                        Double(bitsPerSecond) / 1_000_000
                    } set: {
                        $store.settings.video.bitrate.wrappedValue = .bitsPerSecond(Int(($0 * 2).rounded() * 500_000))
                    },
                    in: 1...40
                ) {
                    Text("Битрейт, Мбит/с", bundle: .module)
                }
            }
        }
    }

    private var audioOptions: [AudioSetting] {
        var options: [AudioSetting] = [256_000, 192_000, 128_000, 96_000, 64_000].map { .aac(bitsPerSecond: $0) }
        let current = store.settings.video.audio
        if current != .removed, !options.contains(current) {
            options.insert(current, at: 0)
        }
        return options + [.removed]
    }

    private func audioTitle(_ audio: AudioSetting) -> Text {
        switch audio {
        case .aac(let bitsPerSecond):
            Text("AAC \(bitsPerSecond / 1000) кбит/с", bundle: .module)
        case .removed:
            Text("Удалить звук", bundle: .module)
        }
    }

    private var photoSection: some View {
        Section {
            VStack(alignment: .leading) {
                LabeledContent {
                    Text(store.settings.photo.quality.formatted(.percent.precision(.fractionLength(0))))
                        .monospacedDigit()
                } label: {
                    Text("Качество HEIC", bundle: .module)
                }
                Slider(
                    value: Binding {
                        store.settings.photo.quality
                    } set: {
                        $store.settings.photo.quality.wrappedValue = ($0 * 20).rounded() / 20
                    },
                    in: 0.3...0.95
                ) {
                    Text("Качество HEIC", bundle: .module)
                }
            }
            Picker(selection: $store.settings.photo.maxLongSide) {
                Text("Исходный", bundle: .module).tag(Int?.none)
                ForEach([6048, 4032, 3024, 2560, 2048, 1920], id: \.self) { side in
                    Text("До \(side) px", bundle: .module).tag(Int?.some(side))
                }
            } label: {
                Text("Длинная сторона", bundle: .module)
            }
        } header: {
            Text("Фото", bundle: .module)
        } footer: {
            Text(
                "Фото сохраняются в HEIC. Скриншоты сохраняют исходное разрешение и качество не ниже 80%, чтобы текст оставался чётким.",
                bundle: .module)
        }
    }

    private var forecast: some View {
        let estimate = store.estimate
        return HStack {
            Text("Прогноз", bundle: .module)
                .foregroundStyle(.secondary)
            Spacer()
            Text(
                "\(estimate.originalSize.formatted(.byteCount(style: .file))) → ≈ \(estimate.estimatedSize.formatted(.byteCount(style: .file)))",
                bundle: .module
            )
            .font(.headline)
            .monospacedDigit()
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
        .background(.bar)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("compressionSetup.advanced.forecast")
    }
}

#Preview {
    CompressionSetupView(
        store: Store(initialState: CompressionSetupFeature.State(category: .videos)) {
            CompressionSetupFeature()
        } withDependencies: {
            $0.context = .preview
        })
}
