import CoreGraphics
import Litext

/// Shared geometry for drawn list markers (bullets, circled numbers, checkboxes) so mixed lists align.
enum ListMarkerLayout {
    static let indent: CGFloat = 24
    static let size: CGFloat = 16
    static let spacing: CGFloat = 8

    /// Marker square centered on `font.capHeight` rather than typographic line bounds.
    static func column(lineOrigin: CGPoint, font: UIFont) -> CGRect {
        let center = CGPoint(x: lineOrigin.x - spacing - size / 2, y: lineOrigin.y + font.capHeight / 2)
        return CGRect(x: center.x - size / 2, y: center.y - size / 2, width: size, height: size)
    }

    /// Scales `imageSize` to fill `size` along its longer side without distorting aspect ratio.
    static func fittedSize(for imageSize: CGSize) -> CGSize {
        guard imageSize.width > 0, imageSize.height > 0 else { return CGSize(width: size, height: size) }
        let scale = min(size / imageSize.width, size / imageSize.height)
        return CGSize(width: imageSize.width * scale, height: imageSize.height * scale)
    }

    static func fit(imageSize: CGSize, in column: CGRect) -> CGRect {
        let fitted = fittedSize(for: imageSize)
        return CGRect(x: column.midX - fitted.width / 2, y: column.midY - fitted.height / 2, width: fitted.width, height: fitted.height)
    }
}
