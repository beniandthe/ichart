#if canImport(UIKit)
import UIKit

/// One vector contract for canvas controls, native handles and SwiftUI images.
/// Geometry uses a 24-point design grid; callers supply the displayed bounds.
enum EditorManipulationPictograph: CaseIterable, Hashable {
    case moveHorizontal
    case lengthen
    case moveVertical

    var accessibilityLabel: String {
        switch self {
        case .moveHorizontal: "Move"
        case .lengthen: "Lengthen"
        case .moveVertical: "Move Up or Down"
        }
    }

    var accessibilityHint: String {
        switch self {
        case .moveHorizontal: "Drag to move the ending's measure range."
        case .lengthen: "Drag to change the ending's last measure."
        case .moveVertical: "Drag vertically to place this annotation."
        }
    }

    func draw(in frame: CGRect, color: UIColor) {
        guard frame.width > 0, frame.height > 0,
              [frame.minX, frame.minY, frame.width, frame.height].allSatisfy(\.isFinite),
              let context = UIGraphicsGetCurrentContext() else { return }
        let side = min(frame.width, frame.height)
        context.saveGState()
        context.translateBy(x: frame.midX - side / 2, y: frame.midY - side / 2)
        context.scaleBy(x: side / 24, y: side / 24)
        color.setStroke()
        let path = UIBezierPath()
        switch self {
        case .moveHorizontal:
            // Separate opposing arrows: no shared shaft and no vertical arm.
            arrow(path, from: CGPoint(x: 20, y: 7), to: CGPoint(x: 4, y: 7),
                firstHead: CGPoint(x: 8, y: 3), secondHead: CGPoint(x: 8, y: 11))
            arrow(path, from: CGPoint(x: 4, y: 17), to: CGPoint(x: 20, y: 17),
                firstHead: CGPoint(x: 16, y: 13), secondHead: CGPoint(x: 16, y: 21))
        case .lengthen:
            // A single continuous, longer shaft joins both arrowheads.
            path.move(to: CGPoint(x: 2, y: 12))
            path.addLine(to: CGPoint(x: 22, y: 12))
            path.move(to: CGPoint(x: 6, y: 8))
            path.addLine(to: CGPoint(x: 2, y: 12))
            path.addLine(to: CGPoint(x: 6, y: 16))
            path.move(to: CGPoint(x: 18, y: 8))
            path.addLine(to: CGPoint(x: 22, y: 12))
            path.addLine(to: CGPoint(x: 18, y: 16))
        case .moveVertical:
            arrow(path, from: CGPoint(x: 7, y: 20), to: CGPoint(x: 7, y: 4),
                firstHead: CGPoint(x: 3, y: 8), secondHead: CGPoint(x: 11, y: 8))
            arrow(path, from: CGPoint(x: 17, y: 4), to: CGPoint(x: 17, y: 20),
                firstHead: CGPoint(x: 13, y: 16), secondHead: CGPoint(x: 21, y: 16))
        }
        path.lineWidth = 1.8
        path.lineCapStyle = .round
        path.lineJoinStyle = .round
        path.stroke()
        context.restoreGState()
    }

    func image(pointSize: CGFloat = 24) -> UIImage {
        let side = pointSize.isFinite && pointSize > 0 ? pointSize : 24
        let size = CGSize(width: side, height: side)
        return UIGraphicsImageRenderer(size: size).image { _ in
            draw(in: CGRect(origin: .zero, size: size), color: .black)
        }.withRenderingMode(.alwaysTemplate)
    }

    private func arrow(_ path: UIBezierPath, from start: CGPoint, to tip: CGPoint,
        firstHead: CGPoint, secondHead: CGPoint) {
        path.move(to: start)
        path.addLine(to: tip)
        path.move(to: firstHead)
        path.addLine(to: tip)
        path.addLine(to: secondHead)
    }
}
#endif
