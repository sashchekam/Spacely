import ComposableArchitecture
import DesignSystem
import SpacelyCore
import SwiftUI

public struct MediaBrowserView: View {
    @Bindable
    var store: StoreOf<MediaBrowserFeature>
    @Environment(\.horizontalSizeClass)
    private var horizontalSizeClass
    @Environment(\.dynamicTypeSize)
    private var dynamicTypeSize
    @Environment(\.isCompressionPanelVisible)
    private var isCompressionPanelVisible
    @Dependency(\.thumbnails)
    private var thumbnails

    public init(store: StoreOf<MediaBrowserFeature>) {
        self.store = store
    }

    public var body: some View {
        content
            .navigationTitle(Text(store.category.title))
            .task { await store.send(.task).finish() }
            .toolbar { toolbar }
            .modifier(BottomBar { bottomBar })
            .sensoryFeedback(.warning, trigger: store.limitHitCount)
            .onChange(of: store.limitHitCount) {
                AccessibilityNotification.Announcement(limitHint).post()
            }
    }

    /// «Не больше 10 файлов за раз» — помещается в одну строку нижней панели.
    private var limitHint: String {
        String(localized: "Не больше \(CompressionRules.maxBatchSize) файлов за раз", bundle: .module)
    }

    /// Приглушённое превью: файл не рекомендуется или выбор уже заполнен (как в системном `PhotosPicker`).
    private func isDimmed(_ entry: MediaBrowserFeature.Entry, isSelected: Bool) -> Bool {
        !isSelected && (!entry.isRecommended || store.isSelectionFull)
    }

    @ViewBuilder
    private var content: some View {
        if let entries = store.entries {
            if entries.isEmpty {
                ContentUnavailableView {
                    Label {
                        Text("Нет файлов", bundle: .module)
                    } icon: {
                        Image(systemName: store.category.systemImage)
                    }
                } description: {
                    Text("В этой категории пока ничего нет.", bundle: .module)
                }
            } else if store.visibleEntries.isEmpty {
                ContentUnavailableView {
                    Label {
                        Text("Ничего не найдено", bundle: .module)
                    } icon: {
                        Image(systemName: "line.3.horizontal.decrease.circle")
                    }
                } actions: {
                    Button {
                        store.filter = .all
                    } label: {
                        Text("Показать все", bundle: .module)
                    }
                }
            } else if dynamicTypeSize.isAccessibilitySize {
                list
            } else {
                grid
            }
        } else {
            ProgressView {
                Text("Ищем файлы…", bundle: .module)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    // MARK: - Сетка

    /// Compact-ширина — выбранное число колонок. Это iPhone и iPad: там список стоит в средней колонке
    /// `NavigationSplitView`, а она всегда compact. В regular-ширине сетка адаптивная, и выбор задаёт размер
    /// превью: 140–220 pt при трёх колонках, мельче пропорционально при четырёх и пяти.
    private var columns: [GridItem] {
        let count = store.columns.rawValue
        if horizontalSizeClass == .regular {
            let scale = CGFloat(GridColumns.default.rawValue) / CGFloat(count)
            return [GridItem(.adaptive(minimum: 140 * scale, maximum: 220 * scale), spacing: 2)]
        } else {
            return Array(repeating: GridItem(.flexible(), spacing: 2), count: count)
        }
    }

    private var grid: some View {
        ScrollView {
            header
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
            LazyVGrid(columns: columns, spacing: 2) {
                ForEach(store.visibleEntries) { entry in
                    cell(entry)
                }
            }
        }
    }

    private var header: some View {
        Text(
            "\(MediaPhrases.count(store.entries?.count ?? 0, kind: store.category.kind)) · ≈ \(store.recommendedSavings.formatted(.byteCount(style: .file))) можно освободить",
            bundle: .module
        )
        .font(.footnote)
        .foregroundStyle(.secondary)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityIdentifier("browser.header")
    }

    private func cell(_ entry: MediaBrowserFeature.Entry) -> some View {
        let isSelected = store.selection.contains(entry.id)
        return Button {
            store.send(.itemTapped(id: entry.id))
        } label: {
            Color.clear
                .aspectRatio(1, contentMode: .fit)
                .overlay {
                    MediaThumbnail(id: entry.id) { [thumbnails] in
                        await thumbnails.image(entry.id, CGSize(width: 400, height: 400))
                    }
                }
                .overlay(alignment: .topLeading) {
                    gridBadge(for: entry)
                        .padding(isNarrowGrid ? 4 : 6)
                }
                .overlay(alignment: .bottomLeading) {
                    if entry.item.kind == .video {
                        Text(MediaPhrases.duration(entry.item.duration))
                            .font(.caption.weight(.semibold))
                            .monospacedDigit()
                            .foregroundStyle(.white)
                            .shadow(color: .black.opacity(0.6), radius: 2)
                            .padding(7)
                    }
                }
                .overlay(alignment: .bottomTrailing) {
                    if entry.isSelectable {
                        SelectionIndicator(isSelected: isSelected)
                            .padding(6)
                    }
                }
                .overlay {
                    if isSelected, horizontalSizeClass == .regular {
                        Rectangle().strokeBorder(.tint, lineWidth: 3)
                    }
                }
                .opacity(isDimmed(entry, isSelected: isSelected) ? 0.5 : 1)
                .clipped()
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .hoverEffect(.highlight)
        .contextMenu { contextMenu(entry, isSelected: isSelected) }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityLabel(entry))
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
        .accessibilityIdentifier("browser.item.\(entry.id)")
    }

    @ViewBuilder
    private func contextMenu(_ entry: MediaBrowserFeature.Entry, isSelected: Bool) -> some View {
        if entry.isSelectable {
            Button {
                store.send(.itemTapped(id: entry.id))
            } label: {
                if isSelected {
                    Label {
                        Text("Снять выбор", bundle: .module)
                    } icon: {
                        Image(systemName: "circle")
                    }
                } else {
                    Label {
                        Text("Выбрать", bundle: .module)
                    } icon: {
                        Image(systemName: "checkmark.circle")
                    }
                }
            }
            Button {
                store.send(.compareMenuTapped(id: entry.id))
            } label: {
                Label {
                    Text("Сравнить", bundle: .module)
                } icon: {
                    Image(systemName: "rectangle.split.2x1")
                }
            }
        }
    }

    // MARK: - Список для крупного шрифта

    private var list: some View {
        List {
            Section {
                ForEach(store.visibleEntries) { entry in
                    row(entry)
                }
            } header: {
                header
            }
        }
        .listStyle(.plain)
    }

    private func row(_ entry: MediaBrowserFeature.Entry) -> some View {
        let isSelected = store.selection.contains(entry.id)
        return Button {
            store.send(.itemTapped(id: entry.id))
        } label: {
            HStack(spacing: 12) {
                MediaThumbnail(id: entry.id) { [thumbnails] in
                    await thumbnails.image(entry.id, CGSize(width: 200, height: 200))
                }
                .frame(width: 64, height: 64)
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                VStack(alignment: .leading, spacing: 4) {
                    Text(title(for: entry.item))
                        .font(.headline)
                    Text(badge(for: entry))
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 8)
                if entry.isSelectable {
                    SelectionIndicator(isSelected: isSelected)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .opacity(isDimmed(entry, isSelected: isSelected) ? 0.6 : 1)
        .contextMenu { contextMenu(entry, isSelected: isSelected) }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityLabel(entry))
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
        .accessibilityIdentifier("browser.item.\(entry.id)")
    }

    // MARK: - Подписи

    /// Узкие ячейки — 4–5 колонок (в адаптивной сетке — 5): «1,2 ГБ → ≈ 180 МБ» и длинные причины там
    /// обрезались бы. Решается для всей сетки сразу, чтобы соседние превью подписывались одинаково.
    private var isNarrowGrid: Bool {
        horizontalSizeClass == .regular ? store.columns == .five : store.columns != .three
    }

    /// В узкой сетке — «≈ −1 ГБ» (и у «Не стоит сжимать»: видно, что экономия мала) или значок причины.
    private func gridBadge(for entry: MediaBrowserFeature.Entry) -> ThumbnailBadge {
        guard isNarrowGrid else { return ThumbnailBadge(badge(for: entry)) }
        guard entry.restriction == nil, let estimate = entry.estimate else {
            return ThumbnailBadge(systemImage: "nosign")
        }
        if let symbol = entry.primaryReason?.badgeSymbol {
            return ThumbnailBadge(systemImage: symbol)
        }
        return ThumbnailBadge(
            String(localized: "≈ −\(estimate.savedBytes.formatted(.byteCount(style: .file)))", bundle: .module))
    }

    private func badge(for entry: MediaBrowserFeature.Entry) -> String {
        if let restriction = entry.restriction {
            return String(localized: restriction.title)
        }
        guard let estimate = entry.estimate else { return String(localized: "Не сжимается", bundle: .module) }
        if let reason = entry.primaryReason {
            return String(localized: reason.title)
        }
        return String(
            localized:
                "\(estimate.originalSize.formatted(.byteCount(style: .file))) → ≈ \(estimate.estimatedSize.formatted(.byteCount(style: .file)))",
            bundle: .module)
    }

    private func title(for item: MediaItem) -> String {
        guard item.kind == .video else { return MediaPhrases.kindTitle(item.kind) }
        return "\(MediaPhrases.kindTitle(item.kind)) · \(MediaPhrases.duration(item.duration))"
    }

    /// «Видео, 3 мин 12 с, 1,2 ГБ, можно сэкономить ≈ 1 ГБ».
    private func accessibilityLabel(_ entry: MediaBrowserFeature.Entry) -> String {
        let description = MediaPhrases.accessibilityDescription(of: entry.item)
        if let restriction = entry.restriction {
            return "\(description), \(String(localized: restriction.title))"
        }
        guard let estimate = entry.estimate else {
            return "\(description), \(String(localized: "не сжимается", bundle: .module))"
        }
        let saving = String(
            localized: "можно сэкономить ≈ \(estimate.savedBytes.formatted(.byteCount(style: .file)))", bundle: .module)
        if let reason = entry.primaryReason {
            return "\(description), \(String(localized: reason.title)), \(saving)"
        }
        return "\(description), \(saving)"
    }

    // MARK: - Панели

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        ToolbarItem(placement: .primaryAction) {
            let action = store.selectAllAction
            Button {
                store.send(.selectAllButtonTapped)
            } label: {
                switch action {
                case .select(_, isAll: false):
                    Text("Выбрать \(CompressionRules.maxBatchSize)", bundle: .module)
                case .deselect:
                    Text("Снять выбор", bundle: .module)
                case .select(_, isAll: true), .unavailable:
                    Text("Выбрать все", bundle: .module)
                }
            }
            .disabled(action == .unavailable)
            .keyboardShortcut("a", modifiers: .command)
            .accessibilityIdentifier("browser.selectAll")
        }
        ToolbarItem(placement: .secondaryAction) {
            Menu {
                Picker(selection: $store.sort) {
                    ForEach(MediaBrowserFeature.Sort.allCases, id: \.self) { sort in
                        Text(sort.title).tag(sort)
                    }
                } label: {
                    Text("Сортировка", bundle: .module)
                }
                Picker(selection: $store.filter) {
                    ForEach(MediaBrowserFeature.Filter.allCases, id: \.self) { filter in
                        Text(filter.title).tag(filter)
                    }
                } label: {
                    Text("Показать", bundle: .module)
                }
            } label: {
                Label {
                    Text("Сортировка и фильтр", bundle: .module)
                } icon: {
                    Image(systemName: "line.3.horizontal.decrease.circle")
                }
            }
            .accessibilityIdentifier("browser.sortFilter")
        }
        // В списке для крупного шрифта колонок нет.
        if !dynamicTypeSize.isAccessibilitySize {
            ToolbarItem(placement: .secondaryAction) {
                columnsPicker
            }
        }
    }

    /// Подменю «Колонки» рядом с «Сортировкой и фильтром»: выбор сохраняется в настройках.
    private var columnsPicker: some View {
        Picker(selection: $store.columns.sending(\.columnsChanged)) {
            ForEach(GridColumns.allCases, id: \.self) { columns in
                Text(columns.title).tag(columns)
            }
        } label: {
            Label {
                Text("Колонки", bundle: .module)
            } icon: {
                Image(systemName: "square.grid.3x3")
            }
        }
        .pickerStyle(.menu)
        .accessibilityIdentifier("browser.columns")
    }

    private var bottomBar: some View {
        let estimate = store.selectedEstimate
        // На крупном шрифте кнопка уходит под подпись и растягивается на всю ширину.
        let isStacked = dynamicTypeSize.isAccessibilitySize
        let layout =
            isStacked ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8)) : AnyLayout(HStackLayout(spacing: 12))
        return layout {
            VStack(alignment: .leading, spacing: 2) {
                Group {
                    if store.selection.isEmpty {
                        Text("Ничего не выбрано", bundle: .module)
                    } else {
                        Text("Выбрано \(store.selection.count) из \(CompressionRules.maxBatchSize)", bundle: .module)
                    }
                }
                .font(.subheadline.weight(.semibold))
                .monospacedDigit()
                Group {
                    if store.isLimitHintVisible {
                        Label {
                            Text(limitHint)
                        } icon: {
                            Image(systemName: "exclamationmark.circle.fill")
                                .foregroundStyle(.orange)
                        }
                        .transition(.opacity)
                    } else if store.selection.isEmpty {
                        Text(
                            "Можно выбрать до \(CompressionRules.maxBatchSize) файлов", bundle: .module)
                    } else {
                        Text(
                            "≈ \(estimate.savedBytes.formatted(.byteCount(style: .file))) освободится",
                            bundle: .module
                        )
                        .monospacedDigit()
                        .contentTransition(.numericText(value: Double(estimate.savedBytes)))
                        .animation(.snappy, value: estimate.savedBytes)
                    }
                }
                .font(.footnote)
                .foregroundStyle(.secondary)
                .animation(.default, value: store.isLimitHintVisible)
            }
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("browser.selectionSummary")
            if !isStacked {
                Spacer(minLength: 8)
            }
            if !isCompressionPanelVisible {
                Button {
                    store.send(.compressButtonTapped)
                } label: {
                    Text("Сжать", bundle: .module)
                        .lineLimit(1)
                        .padding(.horizontal, 12)
                        .frame(maxWidth: isStacked ? .infinity : nil)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .disabled(store.selection.isEmpty)
                .keyboardShortcut(.defaultAction)
                .accessibilityIdentifier("browser.compress")
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        // Панель не должна закрывать полэкрана: дальше accessibility2 шрифт в ней не растёт.
        .dynamicTypeSize(...DynamicTypeSize.accessibility2)
    }
}

/// Нижняя панель: на iOS 26 — системная (с эффектом края прокрутки), раньше — на материале панели.
private struct BottomBar<Bar: View>: ViewModifier {
    @ViewBuilder
    let bar: () -> Bar

    func body(content: Content) -> some View {
        if #available(iOS 26, *) {
            content.safeAreaBar(edge: .bottom) { bar() }
        } else {
            content.safeAreaInset(edge: .bottom, spacing: 0) {
                bar()
                    .background(.bar)
                    .overlay(alignment: .top) { Divider() }
            }
        }
    }
}

extension ExclusionReason {
    /// Значок причины на превью в узкой сетке; `nil` — вместо значка показывается экономия.
    fileprivate var badgeSymbol: String? {
        switch self {
        case .lowSavings: nil
        case .slowMotion: "slowmo"
        case .cinematic: "film"
        case .spatial: "visionpro"
        case .sharedAlbum: "person.2.fill"
        case .alreadyCompressed: "rectangle.compress.vertical"
        }
    }
}

extension GridColumns {
    /// «4 колонки» — пункт меню.
    fileprivate var title: LocalizedStringResource {
        switch self {
        case .three: LocalizedStringResource("3 колонки", bundle: .module)
        case .four: LocalizedStringResource("4 колонки", bundle: .module)
        case .five: LocalizedStringResource("5 колонок", bundle: .module)
        }
    }
}

extension MediaCategory {
    /// Тип файлов категории для подписи «47 видео».
    fileprivate var kind: MediaKind? {
        switch self {
        case .videos, .largeVideos: .video
        case .raw, .screenshots, .photos: .photo
        }
    }
}

#Preview {
    NavigationStack {
        MediaBrowserView(
            store: Store(initialState: MediaBrowserFeature.State(category: .videos)) {
                MediaBrowserFeature()
            } withDependencies: {
                $0.context = .preview
            })
    }
}
