import ComposableArchitecture
import DesignSystem
import PhotosUI
import SpacelyCore
import SwiftUI

public struct OverviewView: View {
    public enum Layout: Sendable {
        case standalone
        case sidebar
    }

    @Bindable
    var store: StoreOf<OverviewFeature>
    private let layout: Layout
    @State
    private var pickedItems: [PhotosPickerItem] = []

    public init(store: StoreOf<OverviewFeature>, layout: Layout = .standalone) {
        self.store = store
        self.layout = layout
    }

    public var body: some View {
        Group {
            switch layout {
            case .standalone: standalone
            case .sidebar: sidebar
            }
        }
        .navigationTitle(Text("Обзор", bundle: .module))
        .task { await store.send(.task).finish() }
        .photosPicker(
            isPresented: $store.isPickerPresented,
            selection: $pickedItems,
            maxSelectionCount: CompressionRules.maxBatchSize,
            matching: .any(of: [.images, .videos]),
            photoLibrary: .shared()
        )
        .onChange(of: pickedItems) { _, items in
            guard !items.isEmpty else { return }
            store.send(.manualSelectionPicked(items.compactMap(\.itemIdentifier)))
            pickedItems = []
        }
    }

    // MARK: - iPhone

    private var standalone: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                if let access = store.access, !access.canRead, access != .notDetermined {
                    NoAccessView(access: access) { store.send(.openSystemSettingsButtonTapped) }
                        .padding(.top, 40)
                } else {
                    // At launch the splash background shrinks into the total card, then the content appears step by
                    // step.
                    if let queue = store.queue {
                        QueueCard(queue: queue, store: store)
                            .launchRevealContent(step: 1)
                    }
                    summaryCard
                        .launchRevealContent(step: 1)
                        .card(padding: 20, cornerRadius: 22)
                        .launchRevealTarget(.overviewSummary, cornerRadius: 22)
                    if store.access == .limited {
                        limitedAccessBanner
                            .launchRevealContent(step: 2)
                    }
                    Text("Категории", bundle: .module)
                        .font(.title3.bold())
                        .padding(.top, 12)
                        .accessibilityAddTraits(.isHeader)
                        .launchRevealContent(step: 2)
                    categoryGrid
                        .launchRevealContent(step: 2)
                    pickManuallyButton
                        .padding(.top, 12)
                        .launchRevealContent(step: 3)
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 24)
            // The end of the analysis is one smooth change: the card resizes, totals and categories fade in.
            .animation(.smooth(duration: 0.5), value: store.isAnalyzingLibrary)
        }
        .background(.screenBackground)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button {
                    store.send(.settingsButtonTapped)
                } label: {
                    Label {
                        Text("Настройки", bundle: .module)
                    } icon: {
                        Image(systemName: "gearshape")
                    }
                }
                .accessibilityIdentifier("overview.settings")
            }
        }
    }

    /// One card, since the splash transitions into it at launch.
    private var summaryCard: some View {
        // ZStack: during the transition both versions overlap instead of stacking.
        ZStack(alignment: .topLeading) {
            if store.isAnalyzingLibrary {
                LibraryAnalysisView(phase: store.scanPhase)
                    .transition(.loadedContentOut)
            } else {
                hero
                    .transition(.loadedContentIn)
            }
        }
    }

    private var hero: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Можно освободить", bundle: .module)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            freeableAmount
            if let storage = store.storage {
                StorageBar(
                    total: storage.totalCapacity, used: storage.usedCapacity,
                    freeable: store.summary?.selected.savedBytes ?? 0
                )
                .padding(.top, 10)
                ViewThatFits(in: .horizontal) {
                    HStack {
                        usedText(storage)
                        Spacer()
                        freeText(storage)
                    }
                    VStack(alignment: .leading) {
                        usedText(storage)
                        freeText(storage)
                    }
                }
                .font(.footnote)
                .foregroundStyle(.secondary)
                .padding(.top, 2)
            }
            scanStatus
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var freeableAmount: some View {
        let bytes = store.summary?.selected.savedBytes
        let amount = bytes.map { $0.formatted(.byteCount(style: .file)) } ?? "—"
        return SavingsAmount(bytes)
            .accessibilityLabel(Text("Можно освободить ≈ \(amount)", bundle: .module))
            .accessibilityIdentifier("overview.freeable")
    }

    private func usedText(_ storage: DeviceStorage) -> Text {
        Text(
            "Занято \(storage.usedCapacity.formatted(.byteCount(style: .file))) из \(storage.totalCapacity.formatted(.byteCount(style: .file)))",
            bundle: .module)
    }

    private func freeText(_ storage: DeviceStorage) -> Text {
        Text("Свободно \(storage.availableCapacity.formatted(.byteCount(style: .file)))", bundle: .module)
    }

    /// A rescan with totals ready (stale cache): the totals stay with progress below them. Without totals,
    /// `LibraryAnalysisView`.
    @ViewBuilder
    private var scanStatus: some View {
        if case .scanning(let processed, let total) = store.scanPhase {
            ProgressView(value: Double(processed), total: Double(max(total, 1))) {
                Text("Ищем, что сжать: \(processed) из \(total)", bundle: .module)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
            .padding(.top, 10)
            .accessibilityIdentifier("overview.scanProgress")
        }
    }

    private var limitedAccessBanner: some View {
        InfoBanner(message: Text("Разрешите полный доступ, чтобы найти всё, что можно сжать", bundle: .module)) {
            HStack(spacing: 16) {
                Button {
                    store.send(.openSystemSettingsButtonTapped)
                } label: {
                    Text("Открыть Настройки", bundle: .module)
                }
                .accessibilityIdentifier("overview.limited.settings")
                Button {
                    store.send(.selectMorePhotosButtonTapped)
                } label: {
                    Text("Выбрать фото", bundle: .module)
                }
                .accessibilityIdentifier("overview.limited.select")
            }
        }
    }

    @Environment(\.dynamicTypeSize)
    private var dynamicTypeSize

    private var categoryGrid: some View {
        let columns = Array(
            repeating: GridItem(.flexible(), spacing: 12, alignment: .top),
            count: dynamicTypeSize.isAccessibilitySize ? 1 : 2)
        return VStack(spacing: 12) {
            LazyVGrid(columns: columns, spacing: 12) {
                ForEach(OverviewFeature.State.mainCategories, id: \.self) { category in
                    Button {
                        store.send(.categoryTapped(category))
                    } label: {
                        CategoryCard(
                            title: Text(category.title),
                            systemImage: category.systemImage,
                            amount: amount(for: category),
                            detail: detail(for: category),
                            isLoading: store.isAnalyzingLibrary
                        )
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("overview.category.\(category.rawValue)")
                }
            }
            if let large = store.summary?[.largeVideos], large.itemCount > 0 {
                largeVideosCard(large)
            }
        }
    }

    private func largeVideosCard(_ summary: CategorySummary) -> some View {
        Button {
            store.send(.categoryTapped(.largeVideos))
        } label: {
            HStack(spacing: 12) {
                IconBadge(systemImage: MediaCategory.largeVideos.systemImage)
                VStack(alignment: .leading, spacing: 2) {
                    Text(MediaCategory.largeVideos.title)
                        .font(.headline)
                    Text("Больше 500 МБ · \(MediaPhrases.count(summary.itemCount, kind: .video))", bundle: .module)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 8)
                if let amount = amount(for: .largeVideos) {
                    Text(amount)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.tint)
                        .monospacedDigit()
                }
                Image(systemName: "chevron.forward")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.tertiary)
                    .accessibilityHidden(true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .card(padding: 14, cornerRadius: 18)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("overview.category.\(MediaCategory.largeVideos.rawValue)")
    }

    private func amount(for category: MediaCategory) -> String? {
        guard let summary = store.summary?[category], summary.selected.savedBytes > 0 else { return nil }
        return String(
            localized: "≈ \(summary.selected.savedBytes.formatted(.byteCount(style: .file)))", bundle: .module)
    }

    private func detail(for category: MediaCategory) -> String {
        guard let summary = store.summary?[category] else {
            return String(localized: "Считаем…", bundle: .module)
        }
        guard summary.itemCount > 0 else { return String(localized: "Нет файлов", bundle: .module) }
        return MediaPhrases.count(summary.itemCount, kind: nil)
    }

    private var pickManuallyButton: some View {
        Button {
            store.send(.pickManuallyButtonTapped)
        } label: {
            Label {
                Text("Выбрать вручную", bundle: .module)
            } icon: {
                Image(systemName: "plus")
            }
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(.bordered)
        .controlSize(.large)
        .disabled(store.access?.canRead != true)
        .accessibilityIdentifier("overview.pickManually")
    }

    // MARK: - iPad: sidebar

    private var sidebar: some View {
        List(selection: sidebarSelection) {
            Section {
                ZStack(alignment: .topLeading) {
                    if store.isAnalyzingLibrary {
                        LibraryAnalysisView(phase: store.scanPhase, style: .sidebar)
                            .transition(.loadedContentOut)
                    } else {
                        sidebarSummary
                            .transition(.loadedContentIn)
                    }
                }
                .animation(.smooth(duration: 0.5), value: store.isAnalyzingLibrary)
                .launchRevealContent(step: 1)
                .padding(.vertical, 6)
                .launchRevealTarget(.overviewSummary, cornerRadius: 12)
                .selectionDisabled()

                if let queue = store.queue {
                    QueueCard(queue: queue, store: store)
                        .listRowInsets(EdgeInsets(top: 4, leading: 0, bottom: 4, trailing: 0))
                        .listRowBackground(Color.clear)
                        .selectionDisabled()
                }
                if let access = store.access, !access.canRead, access != .notDetermined {
                    NoAccessView(access: access) { store.send(.openSystemSettingsButtonTapped) }
                        .selectionDisabled()
                } else if store.access == .limited {
                    limitedAccessBanner
                        .listRowInsets(EdgeInsets(top: 4, leading: 0, bottom: 4, trailing: 0))
                        .listRowBackground(Color.clear)
                        .selectionDisabled()
                }
            }

            Section {
                ForEach(sidebarCategories, id: \.self) { category in
                    sidebarRow(category)
                        .launchRevealContent(step: 2)
                        .tag(OverviewFeature.Selection.category(category))
                        .accessibilityIdentifier("overview.category.\(category.rawValue)")
                }
            } header: {
                Text("Категории", bundle: .module)
            }

            Section {
                Button {
                    store.send(.pickManuallyButtonTapped)
                } label: {
                    Label {
                        Text("Выбрать вручную", bundle: .module)
                    } icon: {
                        Image(systemName: "plus.circle")
                    }
                }
                .disabled(store.access?.canRead != true)
                .selectionDisabled()
                .accessibilityIdentifier("overview.pickManually")

                Label {
                    Text("Настройки", bundle: .module)
                } icon: {
                    Image(systemName: "gearshape")
                }
                .tag(OverviewFeature.Selection.settings)
                .accessibilityIdentifier("overview.settings")
            }
        }
        .listStyle(.sidebar)
    }

    private var sidebarSummary: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Можно освободить", bundle: .module)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            freeableAmount
            if let storage = store.storage {
                StorageBar(
                    total: storage.totalCapacity, used: storage.usedCapacity,
                    freeable: store.summary?.selected.savedBytes ?? 0
                )
                .padding(.top, 8)
                Text(
                    "Занято \(storage.usedCapacity.formatted(.byteCount(style: .file))) · свободно \(storage.availableCapacity.formatted(.byteCount(style: .file)))",
                    bundle: .module
                )
                .font(.footnote)
                .foregroundStyle(.secondary)
            }
            scanStatus
        }
    }

    private var sidebarCategories: [MediaCategory] {
        var categories = OverviewFeature.State.mainCategories
        if let large = store.summary?[.largeVideos], large.itemCount > 0 {
            categories.insert(.largeVideos, at: 1)
        }
        return categories
    }

    private func sidebarRow(_ category: MediaCategory) -> some View {
        LabeledContent {
            if store.isAnalyzingLibrary {
                Text(verbatim: "≈ 000 МБ")
                    .redacted(reason: .placeholder)
                    .shimmering()
                    .accessibilityHidden(true)
            } else if let amount = amount(for: category) {
                Text(amount)
                    .monospacedDigit()
            }
        } label: {
            Label {
                Text(category.title)
            } icon: {
                Image(systemName: category.systemImage)
            }
        }
    }

    /// The selection follows the open screen (`AppFeature`); a tap reports the intent.
    private var sidebarSelection: Binding<OverviewFeature.Selection?> {
        Binding {
            store.selection
        } set: { selection in
            switch selection {
            case .category(let category): store.send(.categoryTapped(category))
            case .settings: store.send(.settingsButtonTapped)
            case nil: break
            }
        }
    }
}

private struct QueueCard: View {
    let queue: OverviewFeature.QueueSummary
    let store: StoreOf<OverviewFeature>

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Button {
                store.send(.compressionRowTapped)
            } label: {
                HStack(spacing: 12) {
                    IconBadge(systemImage: systemImage, size: 32)
                    VStack(alignment: .leading, spacing: 2) {
                        title
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.primary)
                        if let subtitle {
                            subtitle
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                    }
                    Spacer(minLength: 8)
                    Image(systemName: "chevron.forward")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(.tertiary)
                        .accessibilityHidden(true)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("overview.compression")

            if queue.status == .running {
                ProgressView(value: queue.fractionCompleted)
                    .accessibilityHidden(true)
            }
            if queue.status == .paused(.interrupted) {
                Button {
                    store.send(.resumeCompressionButtonTapped)
                } label: {
                    Text("Продолжить", bundle: .module)
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .accessibilityIdentifier("overview.compression.resume")
            }
        }
        .card(padding: 14, cornerRadius: 18)
    }

    private var systemImage: String {
        switch queue.status {
        case .paused(.interrupted): "exclamationmark.arrow.circlepath"
        case .paused(.overheated): "thermometer.high"
        case .paused: "pause.circle"
        case .finished: "checkmark.circle"
        case .idle, .running: "arrow.down.circle"
        }
    }

    private var title: Text {
        switch queue.status {
        case .paused(.interrupted):
            Text("Сжатие прервано: готово \(queue.finishedCount) из \(queue.totalCount)", bundle: .module)
        case .paused:
            Text("Пауза: готово \(queue.finishedCount) из \(queue.totalCount)", bundle: .module)
        case .finished:
            Text("Сжатие завершено", bundle: .module)
        case .idle, .running:
            Text("Сжатие: готово \(queue.finishedCount) из \(queue.totalCount)", bundle: .module)
        }
    }

    private var subtitle: Text? {
        switch queue.status {
        case .paused(.interrupted):
            Text("Готовые файлы сохранены. Продолжить?", bundle: .module)
        case .paused(.overheated):
            Text("Устройство перегрелось — продолжим, когда остынет", bundle: .module)
        case .paused(.backgroundTimeExpired):
            Text("Продолжим, когда приложение будет открыто", bundle: .module)
        case .finished:
            Text("Посмотреть результат", bundle: .module)
        case .idle, .running:
            nil
        }
    }
}

private struct NoAccessView: View {
    let access: LibraryAccess
    let openSettings: () -> Void

    var body: some View {
        ContentUnavailableView {
            Label {
                Text("Нет доступа к фото", bundle: .module)
                    .accessibilityIdentifier("overview.noAccess")
            } icon: {
                Image(systemName: "photo.badge.exclamationmark")
            }
        } description: {
            if access == .restricted {
                Text("Доступ к фото запрещён ограничениями устройства.", bundle: .module)
            } else {
                Text(
                    "Spacely ищет тяжёлые видео и фото и сжимает их на устройстве. Разрешите доступ к фото в Настройках.",
                    bundle: .module)
            }
        } actions: {
            if access == .denied {
                Button(action: openSettings) {
                    Text("Открыть Настройки", bundle: .module)
                }
                .buttonStyle(.borderedProminent)
                .accessibilityIdentifier("overview.openSettings")
            }
        }
    }
}

#Preview("Обзор") {
    NavigationStack {
        OverviewView(
            store: Store(initialState: OverviewFeature.State()) {
                OverviewFeature()
            } withDependencies: {
                $0.context = .preview
            })
    }
}

#Preview("Ограниченный доступ") {
    NavigationStack {
        OverviewView(
            store: Store(initialState: OverviewFeature.State()) {
                OverviewFeature()
            } withDependencies: {
                $0.context = .preview
                $0.photoLibrary.authorizationStatus = { .limited }
            })
    }
}
