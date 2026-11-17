import ComposableArchitecture
import DesignSystem
import SpacelyCore
import SwiftUI

/// Сравнение до/после по макету: тёмный экран, кадры с разделителем, у видео — шкала момента,
/// ниже — параметры оригинала и результата.
public struct ComparisonView: View {
    @Bindable
    var store: StoreOf<ComparisonFeature>

    public init(store: StoreOf<ComparisonFeature>) {
        self.store = store
    }

    public var body: some View {
        content
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color.black)
            .environment(\.colorScheme, .dark)
            .navigationTitle(Text("Сравнение", bundle: .module))
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(Color.black, for: .navigationBar)
            .toolbarColorScheme(.dark, for: .navigationBar)
            .task { await store.send(.task).finish() }
    }

    @ViewBuilder
    private var content: some View {
        if store.isMissing {
            ContentUnavailableView {
                Label {
                    Text("Файл не найден", bundle: .module)
                } icon: {
                    Image(systemName: "questionmark.square.dashed")
                }
            } description: {
                Text("Его удалили из галереи или он вне ограниченного доступа.", bundle: .module)
            }
        } else {
            VStack(spacing: 16) {
                frames
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                VStack(spacing: 16) {
                    if let item = store.item, item.kind == .video {
                        timeline(duration: item.duration)
                    }
                    details
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 16)
            }
        }
    }

    // MARK: - Кадры

    @ViewBuilder
    private var frames: some View {
        ZStack {
            if let frames = store.frames {
                ComparisonCanvas(
                    original: frames.original,
                    compressed: frames.compressed,
                    position: $store.position,
                    originalLabel: label(String(localized: "Оригинал", bundle: .module), size: store.item?.fileSize),
                    compressedLabel: compressedLabel
                )
                .opacity(store.isLoading ? 0.5 : 1)
            }
            if store.isLoading {
                ProgressView {
                    Text(loadingText, bundle: .module)
                }
                .progressViewStyle(.circular)
                .tint(.white)
                .padding(16)
                .background(.black.opacity(0.6), in: RoundedRectangle(cornerRadius: 12))
                .accessibilityIdentifier("comparison.loading")
            } else if let message = store.errorMessage {
                VStack(spacing: 12) {
                    Text(verbatim: message)
                        .multilineTextAlignment(.center)
                    Button {
                        store.send(.retryButtonTapped)
                    } label: {
                        Text("Повторить", bundle: .module)
                    }
                    .buttonStyle(.bordered)
                    .accessibilityIdentifier("comparison.retry")
                }
                .padding(24)
            }
        }
    }

    private var loadingText: LocalizedStringKey {
        store.item?.kind == .video ? "Сжимаем фрагмент…" : "Сжимаем фото…"
    }

    private var compressedLabel: String {
        let title = String(localized: "Сжатое", bundle: .module)
        guard let estimate = store.estimate else { return title }
        return "\(title) · ≈ \(estimate.estimatedSize.formatted(.byteCount(style: .file)))"
    }

    private func label(_ title: String, size: Int64?) -> String {
        guard let size else { return title }
        return "\(title) · \(size.formatted(.byteCount(style: .file)))"
    }

    // MARK: - Видео

    private func timeline(duration: TimeInterval) -> some View {
        HStack(spacing: 12) {
            Slider(
                value: $store.time, in: 0...max(duration, 0.1),
                onEditingChanged: { isEditing in
                    if !isEditing {
                        store.send(.timeCommitted)
                    }
                }
            ) {
                Text("Момент видео", bundle: .module)
            }
            .tint(.white)
            .accessibilityValue(Text(verbatim: Self.timecode(store.time)))
            .accessibilityIdentifier("comparison.time")
            Text(verbatim: "\(Self.timecode(store.time)) / \(Self.timecode(duration))")
                .font(.footnote.monospacedDigit())
                .foregroundStyle(.secondary)
        }
    }

    /// «0:58», «1:02:03».
    static func timecode(_ seconds: TimeInterval) -> String {
        Duration.seconds(max(0, seconds).rounded(.down))
            .formatted(.time(pattern: seconds >= 3600 ? .hourMinuteSecond : .minuteSecond))
    }

    // MARK: - Параметры

    private var details: some View {
        VStack(spacing: 0) {
            row(Text("Оригинал", bundle: .module), value: store.originalDescription, highlighted: false)
            Divider()
            row(Text("После сжатия", bundle: .module), value: store.resultDescription, highlighted: true)
        }
        .background(Color(uiColor: .secondarySystemBackground), in: RoundedRectangle(cornerRadius: 14))
    }

    private func row(_ title: Text, value: String?, highlighted: Bool) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack {
                title.foregroundStyle(.secondary)
                Spacer(minLength: 12)
                valueText(value, highlighted: highlighted)
            }
            VStack(alignment: .leading, spacing: 4) {
                title.foregroundStyle(.secondary)
                valueText(value, highlighted: highlighted)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .font(.subheadline)
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .accessibilityElement(children: .combine)
    }

    private func valueText(_ value: String?, highlighted: Bool) -> some View {
        Text(verbatim: value ?? "—")
            .foregroundStyle(highlighted ? Color.accentColor : .primary)
            .fontWeight(highlighted ? .semibold : .regular)
            .multilineTextAlignment(.trailing)
    }
}

#Preview("Видео") {
    NavigationStack {
        ComparisonView(
            store: Store(
                initialState: ComparisonFeature.State(
                    itemID: "preview-video-1", item: MediaItem.previewLibrary.first { $0.kind == .video })
            ) {
                ComparisonFeature()
            } withDependencies: {
                $0.context = .preview
            })
    }
}

#Preview("Фото") {
    NavigationStack {
        ComparisonView(
            store: Store(
                initialState: ComparisonFeature.State(
                    itemID: "preview-photo-jpeg-1", item: MediaItem.previewLibrary.first { $0.photoFormat == .jpeg })
            ) {
                ComparisonFeature()
            } withDependencies: {
                $0.context = .preview
            })
    }
}
