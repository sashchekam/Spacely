import CoreGraphics
import SwiftUI
import UIKit

public struct MediaThumbnail: View {
    private let id: String
    private let load: @Sendable () async -> CGImage?
    @State
    private var image: CGImage?

    /// - Parameters:
    ///   - id: the thumbnail reloads when it changes.
    ///   - load: cancelled when the cell goes off screen.
    public init(id: String, load: @escaping @Sendable () async -> CGImage?) {
        self.id = id
        self.load = load
    }

    public var body: some View {
        Rectangle()
            .fill(Color(uiColor: .secondarySystemFill))
            .overlay {
                if let image {
                    Image(decorative: image, scale: 1)
                        .resizable()
                        .scaledToFill()
                        .transition(.opacity)
                }
            }
            .clipped()
            .task(id: id) {
                let loaded = await load()
                withAnimation(.easeOut(duration: 0.15)) {
                    image = loaded
                }
            }
    }
}
