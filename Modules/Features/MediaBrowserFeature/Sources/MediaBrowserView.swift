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

    private var columns: [GridItem] {
        if horizontalSizeClass == .regular {
            [GridItem(.adaptive(minimum: 140, maximum: 220), spacing: 2)]
        } else {
            Array(repeating: GridItem(.flexible(), spacing: 2), count: 3)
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
                    ThumbnailBadge(badge(for: entry))
                        .padding(6)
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
                .opacity(entry.isRecommended || isSelected ? 1 : 0.5)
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
        .opacity(entry.isRecommended || isSelected ? 1 : 0.6)
        .contextMenu { contextMenu(entry, isSelected: isSelected) }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityLabel(entry))
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
        .accessibilityIdentifier("browser.item.\(entry.id)")
    }

    // MARK: - Подписи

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
            Button {
                store.send(.selectAllButtonTapped)
            } label: {
                if store.isAllSelected {
                    Text("Снять выбор", bundle: .module)
                } else {
                    Text("Выбрать все", bundle: .module)
                }
            }
            .disabled(store.selectAllTargets.isEmpty)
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
    }

    private var bottomBar: some View {
        let estimate = store.selectedEstimate
        // На крупном шрифте кнопка уходит под подпись и растягивается на всю ширину.
        let isStacked = dynamicTypeSize.isAccessibilitySize
        let layout =
            isStacked ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8)) : AnyLayout(HStackLayout(spacing: 12))
        return layout {
            VStack(alignment: .leading, spacing: 2) {
                Text("Выбрано \(store.selection.count)", bundle: .module)
                    .font(.subheadline.weight(.semibold))
                    .monospacedDigit()
                Text("≈ \(estimate.savedBytes.formatted(.byteCount(style: .file))) освободится", bundle: .module)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
                    .contentTransition(.numericText(value: Double(estimate.savedBytes)))
                    .animation(.snappy, value: estimate.savedBytes)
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
