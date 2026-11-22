import DesignSystem
import SpacelyCore
import SwiftUI
import WidgetData
import WidgetKit

/// Same as the app icon's quick actions (`quickActions` in `Project.swift`).
enum WidgetAction: CaseIterable, Identifiable {
    case videos
    case screenshots
    case photos
    case manualSelection

    var id: Self { self }

    var category: MediaCategory? {
        switch self {
        case .videos: .videos
        case .screenshots: .screenshots
        case .photos: .photos
        case .manualSelection: nil
        }
    }

    var url: URL {
        category.map(AppLink.category) ?? AppLink.manualSelection
    }

    var systemImage: String {
        category?.systemImage ?? "plus"
    }

    /// A resource resolves in its own locale rather than the environment's.
    func title(locale: Locale) -> LocalizedStringResource {
        var title = category?.title ?? LocalizedStringResource("Выбрать вручную")
        title.locale = locale
        return title
    }
}

extension Color {
    /// From the shared `App/Shared/Brand.xcassets`. In a widget `.tint` and `Color.accentColor` ignore the extension's
    /// `NSAccentColorName`, so the color is set explicitly.
    static let brand = Color("AccentColor")
}

struct SavingsWidgetView: View {
    let entry: SavingsEntry
    @Environment(\.widgetFamily)
    private var family

    private static let columnSpacing: CGFloat = 14

    var body: some View {
        content
            .tint(.brand)
            .containerBackground(.background, for: .widget)
            // Taps outside the actions open the overview (it shows onboarding or the placeholder itself without
            // access).
            .widgetURL(AppLink.overview)
    }

    @ViewBuilder
    private var content: some View {
        if family == .systemMedium, case .summary(let snapshot, _) = entry.content {
            GeometryReader { proxy in
                HStack(spacing: Self.columnSpacing) {
                    SummaryPanel(entry: entry)
                        .frame(width: (proxy.size.width - Self.columnSpacing) * 0.42)
                    ActionList(snapshot: snapshot)
                }
            }
        } else {
            SummaryPanel(entry: entry)
        }
    }
}

private struct SummaryPanel: View {
    let entry: SavingsEntry

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            BrandBadge()
            Spacer(minLength: 8)
            switch entry.content {
            case .welcome:
                message(
                    Text("Сколько места можно освободить?"),
                    detail: Text("Откройте Spacely")
                )
            case .noAccess:
                message(
                    Text("Нет доступа к фото"),
                    detail: Text("Разрешите доступ в Spacely")
                )
            case .summary(let snapshot, let staleSince):
                summary(snapshot, staleSince: staleSince)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }

    private func message(_ title: Text, detail: Text) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            title
                .font(.subheadline.weight(.semibold))
                .lineLimit(3)
                .minimumScaleFactor(0.8)
            detail
                .font(.caption)
                .foregroundStyle(.tint)
                .widgetAccentable()
        }
        .accessibilityElement(children: .combine)
    }

    private func summary(_ snapshot: WidgetSnapshot, staleSince: Date?) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 0) {
                Text("Можно освободить")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                if snapshot.freeableBytes > 0 {
                    Text("≈ \(snapshot.freeableBytes, format: .byteCount(style: .file))")
                        .font(.system(size: 30, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(.tint)
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                        .widgetAccentable()
                } else {
                    Text("Сжимать нечего")
                        .font(.system(.title3, design: .rounded, weight: .bold))
                        .foregroundStyle(.tint)
                        .lineLimit(2)
                        .minimumScaleFactor(0.8)
                        .widgetAccentable()
                }
            }
            .accessibilityElement(children: .combine)
            if let storage = entry.storage {
                StorageBar(
                    total: storage.totalCapacity, used: storage.usedCapacity,
                    freeable: min(snapshot.freeableBytes, storage.usedCapacity)
                )
                .padding(.top, 8)
            }
            footer(storage: entry.storage, staleSince: staleSince)
                .font(.caption2)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .padding(.top, 4)
        }
    }

    /// A stale snapshot matters more than free space: the numbers may have changed noticeably.
    @ViewBuilder
    private func footer(storage: DeviceStorage?, staleSince: Date?) -> some View {
        if let staleSince {
            Text("Данные на \(staleSince, format: .dateTime.day().month())")
        } else if let storage {
            Text("Свободно \(storage.availableCapacity, format: .byteCount(style: .file))")
        }
    }
}

private struct ActionList: View {
    let snapshot: WidgetSnapshot
    @Environment(\.locale)
    private var locale

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(WidgetAction.allCases) { action in
                Link(destination: action.url) {
                    row(action)
                }
                .frame(maxHeight: .infinity)
            }
        }
    }

    private func row(_ action: WidgetAction) -> some View {
        HStack(spacing: 6) {
            Image(systemName: action.systemImage)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(.tint)
                .frame(width: 26, height: 26)
                // Like `IconBadge` but with the brand color: `accentSoft` would be system blue in a widget.
                .background(Color.brand.opacity(0.14), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                .widgetAccentable()
                .accessibilityHidden(true)
            Text(action.title(locale: locale))
                .font(.footnote.weight(.medium))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            Spacer(minLength: 0)
            if let category = action.category, snapshot.freeableBytes(in: category) > 0 {
                // The amount wins over the title: a narrow widget truncates the category name, not the size.
                Text("≈ \(snapshot.freeableBytes(in: category), format: .byteCount(style: .file))")
                    .font(.footnote)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .fixedSize()
                    .layoutPriority(1)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

private struct BrandBadge: View {
    var body: some View {
        SpacelyMark()
            .padding(4)
            .frame(width: 26, height: 26)
            .background(SpacelyMark.background, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
            .widgetAccentable()
            .accessibilityHidden(true)
    }
}
