import DesignSystem
import SpacelyCore
import SwiftUI

/// Shown in place of the total until there is one: the total appears once instead of numbers growing with each batch of
/// files.
struct LibraryAnalysisView: View {
    enum Style {
        case card
        case sidebar
    }

    let phase: LibraryScan.Phase?
    var style: Style = .card

    @ScaledMetric(relativeTo: .title3)
    private var markSide: CGFloat = 52

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: style == .card ? 14 : 10) {
                AnalyzingMark()
                    .frame(width: markSide * scale, height: markSide * scale)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Анализируем галерею", bundle: .module)
                        .font(style == .card ? .title3.bold() : .headline)
                        .foregroundStyle(.primary)
                    Text("Ищем, что можно сжать", bundle: .module)
                        .font(style == .card ? .subheadline : .footnote)
                        .foregroundStyle(.secondary)
                }
                .fixedSize(horizontal: false, vertical: true)
            }
            ScanProgressBar(fraction: fraction)
                .padding(.top, style == .card ? 18 : 12)
            HStack(alignment: .firstTextBaseline) {
                status
                Spacer(minLength: 8)
                if let fraction, case .scanning = phase {
                    Text(fraction.formatted(.percent.precision(.fractionLength(0))))
                        .contentTransition(.numericText(value: fraction))
                }
            }
            .font(.footnote)
            .foregroundStyle(.secondary)
            .monospacedDigit()
            .padding(.top, 8)
            .animation(.snappy, value: phase)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.updatesFrequently)
        .accessibilityIdentifier("overview.analysis")
    }

    private var scale: CGFloat {
        style == .card ? 1 : 0.77
    }

    /// Scanning: by files; data read and totals being computed: full; the scanner hasn't started yet (listing files or
    /// reading the cache): unknown.
    private var fraction: Double? {
        switch phase {
        case nil: nil
        case .scanning: phase?.fractionCompleted
        case .updating, .upToDate: 1
        }
    }

    private var status: Text {
        switch phase {
        case nil:
            Text("Собираем список фото и видео…", bundle: .module)
        case .scanning(let processed, let total):
            Text("Просмотрено \(processed.formatted()) из \(total.formatted())", bundle: .module)
        case .updating, .upToDate:
            Text("Считаем, сколько можно освободить…", bundle: .module)
        }
    }
}

#Preview {
    VStack(spacing: 16) {
        LibraryAnalysisView(phase: nil)
            .card(padding: 20, cornerRadius: 22)
        LibraryAnalysisView(phase: .scanning(processed: 1_240, total: 8_532))
            .card(padding: 20, cornerRadius: 22)
        LibraryAnalysisView(phase: .scanning(processed: 1_240, total: 8_532), style: .sidebar)
            .padding()
    }
    .padding(16)
    .background(.screenBackground)
}
