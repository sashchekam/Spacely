import SwiftUI

public struct SpacelyMark: View {
    private let compression: CGFloat

    public init(compression: CGFloat = 0) {
        self.compression = compression
    }

    public var body: some View {
        Image("LaunchMark", bundle: .main)
            .renderingMode(.original)
            .resizable()
            .scaledToFit()
            .scaleEffect(x: 1 - 0.10 * compression, y: 1 - 0.40 * compression)
            .accessibilityHidden(true)
    }

    public static var background: Color { Color("LaunchBackground", bundle: .main) }
}

#Preview {
    SpacelyMark()
        .frame(width: 132, height: 132)
        .padding(40)
        .background(SpacelyMark.background)
}
