import SwiftUI
import UIKit

/// Индикатор хранилища: «занято / можно освободить / свободно»; часть «можно освободить» — акцентным цветом.
public struct StorageBar: View {
    private let total: Int64
    private let used: Int64
    private let freeable: Int64

    /// - Parameters:
    ///   - total: объём устройства.
    ///   - used: занято (вместе с тем, что можно освободить).
    ///   - freeable: сколько освободит сжатие.
    public init(total: Int64, used: Int64, freeable: Int64) {
        self.total = max(0, total)
        self.used = min(max(0, used), self.total)
        self.freeable = min(max(0, freeable), self.used)
    }

    public var body: some View {
        GeometryReader { proxy in
            let width = proxy.size.width
            HStack(spacing: 2) {
                Rectangle()
                    .fill(Color(uiColor: .systemGray2))
                    .frame(width: width * fraction(used - freeable))
                if freeable > 0 {
                    Rectangle()
                        .fill(.tint)
                        .frame(width: max(2, width * fraction(freeable)))
                }
                Spacer(minLength: 0)
            }
        }
        .frame(height: 10)
        .background(Color(uiColor: .systemGray5))
        .clipShape(Capsule())
        .animation(.snappy, value: freeable)
        .accessibilityElement()
        .accessibilityLabel(Text("Хранилище", bundle: .module))
        .accessibilityValue(
            Text(
                "Занято \(format(used)) из \(format(total)), можно освободить ≈ \(format(freeable))", bundle: .module))
    }

    private func fraction(_ bytes: Int64) -> CGFloat {
        total > 0 ? CGFloat(bytes) / CGFloat(total) : 0
    }

    private func format(_ bytes: Int64) -> String {
        bytes.formatted(.byteCount(style: .file))
    }
}

#Preview {
    StorageBar(total: 128_000_000_000, used: 112_000_000_000, freeable: 8_400_000_000)
        .padding()
}
