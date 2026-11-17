import SwiftUI

/// Знак Spacely: фото на фоне силуэта исходного размера, к нему сходятся стрелки.
///
/// Геометрия — как у иконки и знака экрана запуска (`scripts/app-icon.sh`): единицы холста 1024 × 1024,
/// видимая область — 120…904. Солнце и горы вырезаны насквозь, под ними виден фон.
public struct SpacelyMark: View {
    /// 0 — как на экране запуска; 1 — силуэт сжат до размера фото, стрелки сошлись к центру, оба погасли.
    private let compression: CGFloat

    public init(compression: CGFloat = 0) {
        self.compression = compression
    }

    public var body: some View {
        GeometryReader { proxy in
            let side = min(proxy.size.width, proxy.size.height)
            let scale = side / Self.visibleSide
            let transform = CGAffineTransform(scaleX: scale, y: scale)
                .translatedBy(x: -Self.visibleOrigin, y: -Self.visibleOrigin)
            ZStack {
                ZStack {
                    Self.silhouette.applying(transform)
                        .fill(.white.opacity(0.18))
                        // Силуэт сжимается ровно до фото: 440 / 672.
                        .scaleEffect(1 - (1 - 440 / 672) * compression)
                        .opacity(1 - compression)
                    Self.photo.applying(transform)
                        .fill(.white)
                    Self.cutouts.applying(transform)
                        .fill(.black)
                        .blendMode(.destinationOut)
                }
                .compositingGroup()
                Self.arrows.applying(transform)
                    .fill(.white)
                    .scaleEffect(1 - 0.2 * compression)
                    .opacity(1 - compression)
            }
            .frame(width: side, height: side)
        }
        .aspectRatio(1, contentMode: .fit)
        .accessibilityHidden(true)
    }

    // MARK: - Геометрия (единицы холста иконки)

    private static let visibleOrigin: CGFloat = 120
    private static let visibleSide: CGFloat = 784

    private static let silhouette = Path(
        roundedRect: CGRect(x: 176, y: 176, width: 672, height: 672), cornerRadius: 132)

    private static let photo = Path(
        roundedRect: CGRect(x: 292, y: 292, width: 440, height: 440), cornerRadius: 80)

    /// Солнце и горы.
    private static let cutouts = Path { path in
        path.addEllipse(in: CGRect(x: 604 - 46, y: 404 - 46, width: 92, height: 92))
        path.move(to: CGPoint(x: 292, y: 604))
        path.addLine(to: CGPoint(x: 432, y: 476))
        path.addLine(to: CGPoint(x: 540, y: 584))
        path.addLine(to: CGPoint(x: 612, y: 524))
        path.addLine(to: CGPoint(x: 732, y: 636))
        path.addLine(to: CGPoint(x: 732, y: 652))
        path.addQuadCurve(to: CGPoint(x: 652, y: 732), control: CGPoint(x: 732, y: 732))
        path.addLine(to: CGPoint(x: 372, y: 732))
        path.addQuadCurve(to: CGPoint(x: 292, y: 652), control: CGPoint(x: 292, y: 732))
        path.closeSubpath()
    }

    /// Четыре стрелки из углов к центру — контур обводки толщиной 46.
    private static let arrows: Path = {
        var corner = Path()
        corner.move(to: CGPoint(x: 196, y: 196))
        corner.addLine(to: CGPoint(x: 256, y: 256))
        corner.move(to: CGPoint(x: 256, y: 186))
        corner.addLine(to: CGPoint(x: 256, y: 256))
        corner.addLine(to: CGPoint(x: 186, y: 256))
        var arrows = Path()
        for quarter in 0..<4 {
            let rotation = CGAffineTransform(translationX: 512, y: 512)
                .rotated(by: CGFloat(quarter) * .pi / 2)
                .translatedBy(x: -512, y: -512)
            arrows.addPath(corner, transform: rotation)
        }
        return arrows.strokedPath(StrokeStyle(lineWidth: 46, lineCap: .round, lineJoin: .round))
    }()
}

#Preview {
    SpacelyMark()
        .frame(width: 132, height: 132)
        .padding(40)
        .background(Color(red: 0x0A / 255, green: 0x7D / 255, blue: 0x70 / 255))
}
