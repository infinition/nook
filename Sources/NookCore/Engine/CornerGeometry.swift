import Foundation
import CoreGraphics

public enum CornerGeometry {
    public static let approachZoneSize: CGFloat = 76
    public static let triggerCornerSize: CGFloat = 14
    public static let peekCardSize = CGSize(width: 96, height: 68)
    public static let ambientBadgeSize = CGSize(width: 58, height: 34)
    public static let defaultDrawerSize = CGSize(width: 424, height: 576)
    public static let drawerMargin: CGFloat = 14

    /// Computes normalized 0...1 reveal progress as the cursor pushes deeper into the bottom-right corner.
    /// In macOS AppKit global screen coordinates, bottom-right is `(screenFrame.maxX, screenFrame.minY)`.
    public static func peekProgress(
        cursor: CGPoint,
        screenFrame: CGRect,
        approachRadius: CGFloat = approachZoneSize
    ) -> CGFloat {
        let dx = max(0, screenFrame.maxX - cursor.x)
        let dy = max(0, cursor.y - screenFrame.minY)
        let dist = hypot(dx, dy)
        guard approachRadius > 0 else { return 0 }
        let raw = 1.0 - (dist / approachRadius)
        return min(max(raw, 0.0), 1.0)
    }

    /// Computes the frame of the progressive bottom-right peeking card for a given progress (0...1).
    public static func peekPanelFrame(
        progress: CGFloat,
        screenFrame: CGRect,
        cardSize: CGSize = peekCardSize
    ) -> CGRect {
        let p = min(max(progress, 0.0), 1.0)
        // Smooth ease-out curve so pushing into the corner feels progressive and weighted.
        let eased = 1.0 - pow(1.0 - p, 2.0)
        let visibleOffsetX = (cardSize.width + 12.0) * eased
        let visibleOffsetY = (cardSize.height + 12.0) * eased
        let x = screenFrame.maxX - visibleOffsetX
        let y = screenFrame.minY - cardSize.height + visibleOffsetY
        return CGRect(x: round(x), y: round(y), width: cardSize.width, height: cardSize.height)
    }

    /// Computes the small ambient corner pill frame when unread notifications exist at rest.
    public static func ambientBadgeFrame(screenFrame: CGRect) -> CGRect {
        CGRect(
            x: round(screenFrame.maxX - ambientBadgeSize.width - 10),
            y: round(screenFrame.minY + 10),
            width: ambientBadgeSize.width,
            height: ambientBadgeSize.height
        )
    }

    /// Computes the expanded drawer frame safely clamped inside the screen's `visibleFrame`.
    public static func drawerExpandedFrame(
        visibleFrame: CGRect,
        desiredSize: CGSize = defaultDrawerSize,
        margin: CGFloat = drawerMargin
    ) -> CGRect {
        let maxW = max(320, visibleFrame.width - margin * 2)
        let maxH = max(380, visibleFrame.height - margin * 2)
        let w = min(desiredSize.width, maxW)
        let h = min(desiredSize.height, maxH)
        let x = visibleFrame.maxX - w - margin
        let y = visibleFrame.minY + margin
        return CGRect(x: round(x), y: round(y), width: round(w), height: round(h))
    }

    /// Starting/ending off-corner offset frame used for smooth slide-in and slide-out drawer animations.
    public static func drawerCollapsedFrame(expandedFrame: CGRect) -> CGRect {
        CGRect(
            x: expandedFrame.minX + 36,
            y: expandedFrame.minY - 42,
            width: expandedFrame.width,
            height: expandedFrame.height
        )
    }
}
