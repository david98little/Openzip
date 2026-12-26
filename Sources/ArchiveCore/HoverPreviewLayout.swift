import Foundation
import ImageIO

public enum HoverPreviewSide: Sendable {
    case left
    case right
}

public struct HoverPreviewPlacement: Equatable, Sendable {
    public let origin: CGPoint
    public let size: CGSize
    public let side: HoverPreviewSide
}

/// Sizing and pointer-adjacent placement for the read-only hover panel.
/// Coordinates follow AppKit screen space: origin at the bottom-left, y upwards.
public enum HoverPreviewLayout {
    public static let documentCardSize = CGSize(width: 768, height: 540)
    public static let headerHeight: CGFloat = 47
    public static let hairlineHeight: CGFloat = 1
    public static let imageHorizontalPadding: CGFloat = 20
    public static let imageMaximumContentSize = CGSize(width: 900, height: 640)
    public static let minimumImageCardSize = CGSize(width: 340, height: 210)
    public static let pointerGap: CGFloat = 18
    public static let pointerVerticalClearance: CGFloat = 24
    public static let screenMargin: CGFloat = 12

    public static func cardSize(
        for payload: PreviewPayload,
        fileURL: URL,
        screenVisibleSize: CGSize
    ) -> CGSize {
        guard case .image = payload, let pixels = imagePixelSize(at: fileURL) else {
            return documentCardSize
        }
        return imageCardSize(pixelSize: pixels, screenVisibleSize: screenVisibleSize)
    }

    public static func imageCardSize(pixelSize: CGSize, screenVisibleSize: CGSize) -> CGSize {
        guard pixelSize.width.isFinite, pixelSize.height.isFinite, pixelSize.width > 0, pixelSize.height > 0 else {
            return documentCardSize
        }
        let maxContentWidth = max(160, min(imageMaximumContentSize.width, screenVisibleSize.width - 68))
        let maxContentHeight = max(120, min(imageMaximumContentSize.height, screenVisibleSize.height - 100))
        let factor = min(1, maxContentWidth / pixelSize.width, maxContentHeight / pixelSize.height)
        let displayWidth = pixelSize.width * factor
        let displayHeight = pixelSize.height * factor
        let width = max(minimumImageCardSize.width, displayWidth + imageHorizontalPadding)
        let height = max(
            minimumImageCardSize.height,
            headerHeight + hairlineHeight + displayHeight + imageHorizontalPadding
        )
        return CGSize(width: ceil(width), height: ceil(height))
    }

    public static func imagePixelSize(at url: URL) -> CGSize? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = (properties[kCGImagePropertyPixelWidth] as? NSNumber)?.doubleValue,
              let height = (properties[kCGImagePropertyPixelHeight] as? NSNumber)?.doubleValue,
              width > 0, height > 0 else { return nil }
        let orientation = (properties[kCGImagePropertyOrientation] as? NSNumber)?.intValue ?? 1
        return (5...8).contains(orientation)
            ? CGSize(width: height, height: width)
            : CGSize(width: width, height: height)
    }

    public static func placement(
        cardSize: CGSize,
        cursor: CGPoint,
        visibleFrame: CGRect,
        preferredSide: HoverPreviewSide = .right
    ) -> HoverPreviewPlacement {
        let margin = screenMargin
        var width = min(cardSize.width, max(0, visibleFrame.width - margin * 2))
        let height = min(cardSize.height, max(0, visibleFrame.height - margin * 2))
        let minX = visibleFrame.minX + margin
        let maxX = visibleFrame.maxX - margin
        let minY = visibleFrame.minY + margin
        let maxY = visibleFrame.maxY - margin

        let rightX = cursor.x + pointerGap
        let leftX = cursor.x - pointerGap - width
        let rightFits = rightX + width <= maxX
        let leftFits = leftX >= minX
        var side: HoverPreviewSide
        if rightFits && leftFits {
            side = preferredSide
        } else if rightFits {
            side = .right
        } else if leftFits {
            side = .left
        } else {
            // Too wide for either side at its ideal size: hug the screen edge
            // and give up only enough width to stay clear of the pointer.
            let rightRoom = max(0, maxX - rightX)
            let leftRoom = max(0, cursor.x - pointerGap - minX)
            if rightRoom > leftRoom {
                side = .right
                width = min(width, rightRoom)
            } else if leftRoom > rightRoom {
                side = .left
                width = min(width, leftRoom)
            } else {
                side = preferredSide
                width = min(width, max(rightRoom, leftRoom))
            }
        }
        var x = side == .right ? cursor.x + pointerGap : cursor.x - pointerGap - width
        x = min(max(x, minX), max(minX, maxX - width))

        var y = cursor.y - pointerVerticalClearance - height
        if y < minY {
            let abovePointer = cursor.y + pointerGap
            y = abovePointer + height <= maxY ? abovePointer : maxY - height
        }
        if y + height > maxY { y = maxY - height }
        y = min(max(y, minY), max(minY, maxY - height))
        return HoverPreviewPlacement(origin: CGPoint(x: x, y: y), size: CGSize(width: width, height: height), side: side)
    }
}
