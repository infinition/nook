import Foundation
import CoreGraphics

public enum CornerGeometry {
    public static let approachZoneSize: CGFloat = 76
    public static let triggerCornerSize: CGFloat = 14
    public static let peekCardSize = CGSize(width: 96, height: 68)
    public static let ambientBadgeSize = CGSize(width: 58, height: 34)
    public static let defaultDrawerSize = CGSize(width: 424, height: 576)
    public static let drawerMargin: CGFloat = 14

    /// Computes the invisible sensor hitbox frame anchored to the configured screen corner.
    public static func sensorFrame(
        screenFrame: CGRect,
        corner: TriggerCorner = .bottomRight,
        size: CGFloat = triggerCornerSize
    ) -> CGRect {
        let x = corner.isLeft ? screenFrame.minX : (screenFrame.maxX - size)
        let y = corner.isTop ? (screenFrame.maxY - size) : screenFrame.minY
        return CGRect(x: x, y: y, width: size, height: size)
    }

    /// Computes normalized 0...1 reveal progress as the cursor pushes deeper into the active screen corner.
    /// In macOS AppKit global screen coordinates, origin is bottom-left.
    public static func peekProgress(
        cursor: CGPoint,
        screenFrame: CGRect,
        corner: TriggerCorner = .bottomRight,
        approachRadius: CGFloat = approachZoneSize
    ) -> CGFloat {
        let dx = corner.isLeft
            ? max(0, cursor.x - screenFrame.minX)
            : max(0, screenFrame.maxX - cursor.x)
        let dy = corner.isTop
            ? max(0, screenFrame.maxY - cursor.y)
            : max(0, cursor.y - screenFrame.minY)
        let dist = hypot(dx, dy)
        guard approachRadius > 0 else { return 0 }
        let raw = 1.0 - (dist / approachRadius)
        return min(max(raw, 0.0), 1.0)
    }

    /// Computes the frame of the progressive peeking card for a given progress (0...1) and corner.
    public static func peekPanelFrame(
        progress: CGFloat,
        screenFrame: CGRect,
        corner: TriggerCorner = .bottomRight,
        cardSize: CGSize = peekCardSize
    ) -> CGRect {
        let p = min(max(progress, 0.0), 1.0)
        // Smooth ease-out curve so pushing into the corner feels progressive and weighted.
        let eased = 1.0 - pow(1.0 - p, 2.0)
        let visibleOffsetX = (cardSize.width + 12.0) * eased
        let visibleOffsetY = (cardSize.height + 12.0) * eased
        let x = corner.isLeft
            ? (screenFrame.minX - cardSize.width + visibleOffsetX)
            : (screenFrame.maxX - visibleOffsetX)
        let y = corner.isTop
            ? (screenFrame.maxY - visibleOffsetY)
            : (screenFrame.minY - cardSize.height + visibleOffsetY)
        return CGRect(x: round(x), y: round(y), width: cardSize.width, height: cardSize.height)
    }

    /// Computes the small ambient corner pill frame when unread notifications exist at rest.
    /// For top corners, uses `visibleFrame` when provided so the pill sits cleanly below the menu bar.
    public static func ambientBadgeFrame(
        screenFrame: CGRect,
        visibleFrame: CGRect? = nil,
        corner: TriggerCorner = .bottomRight
    ) -> CGRect {
        let ref = corner.isTop ? (visibleFrame ?? screenFrame) : screenFrame
        let x = corner.isLeft
            ? (ref.minX + 10)
            : (ref.maxX - ambientBadgeSize.width - 10)
        let y = corner.isTop
            ? (ref.maxY - ambientBadgeSize.height - 10)
            : (ref.minY + 10)
        return CGRect(
            x: round(x),
            y: round(y),
            width: ambientBadgeSize.width,
            height: ambientBadgeSize.height
        )
    }

    /// Computes the expanded drawer frame safely clamped inside the screen's `visibleFrame`.
    public static func drawerExpandedFrame(
        visibleFrame: CGRect,
        corner: TriggerCorner = .bottomRight,
        desiredSize: CGSize = defaultDrawerSize,
        margin: CGFloat = drawerMargin
    ) -> CGRect {
        let maxW = max(320, visibleFrame.width - margin * 2)
        let maxH = max(380, visibleFrame.height - margin * 2)
        let w = min(desiredSize.width, maxW)
        let h = min(desiredSize.height, maxH)
        let x = corner.isLeft
            ? (visibleFrame.minX + margin)
            : (visibleFrame.maxX - w - margin)
        let y = corner.isTop
            ? (visibleFrame.maxY - h - margin)
            : (visibleFrame.minY + margin)
        return CGRect(x: round(x), y: round(y), width: round(w), height: round(h))
    }

    /// Starting/ending off-corner offset frame used for smooth slide-in and slide-out drawer animations.
    public static func drawerCollapsedFrame(
        expandedFrame: CGRect,
        corner: TriggerCorner = .bottomRight
    ) -> CGRect {
        let dx: CGFloat = corner.isLeft ? -36 : 36
        let dy: CGFloat = corner.isTop ? 42 : -42
        return CGRect(
            x: expandedFrame.minX + dx,
            y: expandedFrame.minY + dy,
            width: expandedFrame.width,
            height: expandedFrame.height
        )
    }
}
