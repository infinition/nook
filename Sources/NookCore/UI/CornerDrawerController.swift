import AppKit
import SwiftUI

@MainActor
public final class CornerDrawerController: NSObject {
    private unowned let coordinator: NookCoordinator

    private var sensorPanel: CornerSensorPanel?
    private var sensorView: CornerSensorView?
    private var peekPanel: CornerFloatingPanel?
    private var peekView: CornerPeekCardView?
    private var drawerPanel: CornerFloatingPanel?

    private var dwellWorkItem: DispatchWorkItem?
    private var globalClickMonitor: Any?
    private var localKeyMonitor: Any?
    private var screenObserver: NSObjectProtocol?

    private var isPeeking = false
    private var isDrawerVisible = false
    private var currentBadgeCount = 0

    public init(coordinator: NookCoordinator) {
        self.coordinator = coordinator
        super.init()
    }

    public func install() {
        setupSensorPanel()
        setupPeekPanel()
        installScreenObserver()
        refreshConfiguration()
    }

    public func uninstall() {
        cancelDwell()
        removeDrawerMonitors()
        if let obs = screenObserver {
            NotificationCenter.default.removeObserver(obs)
            screenObserver = nil
        }
        drawerPanel?.orderOut(nil)
        drawerPanel?.contentViewController = nil
        drawerPanel = nil

        peekPanel?.orderOut(nil)
        peekPanel = nil
        peekView = nil

        sensorPanel?.orderOut(nil)
        sensorPanel = nil
        sensorView = nil
    }

    public func refreshConfiguration() {
        repositionCornerPanels()
        updateCornerVisibility()
    }

    public func updateBadgeCount(_ count: Int) {
        currentBadgeCount = count
        peekView?.update(badgeCount: count, isAmbientOnly: !isPeeking)
        updateCornerVisibility()
    }

    // MARK: - Open & Close Drawer With Smooth Bottom-Right Corner Animation

    public func openDrawer() {
        guard !isDrawerVisible else { return }
        cancelDwell()
        isPeeking = false
        hidePeekPanelImmediately()

        let screen = targetScreen()
        let expandedFrame = CornerGeometry.drawerExpandedFrame(visibleFrame: screen.visibleFrame)
        let startFrame = CornerGeometry.drawerCollapsedFrame(expandedFrame: expandedFrame)

        let panel = drawerPanel ?? makeDrawerPanel(frame: expandedFrame)
        let hosting = NSHostingController(rootView: NookDrawerView(coordinator: coordinator))
        panel.contentViewController = hosting
        panel.setFrame(startFrame, display: false)
        panel.alphaValue = 0.0
        panel.orderFrontRegardless()
        panel.makeKey()
        NSApp.activate(ignoringOtherApps: true)

        isDrawerVisible = true
        coordinator.setDrawerOpenState(true)
        installDrawerDismissMonitors()

        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.25
            ctx.timingFunction = CAMediaTimingFunction(controlPoints: 0.16, 1.0, 0.3, 1.0)
            panel.animator().setFrame(expandedFrame, display: true)
            panel.animator().alphaValue = 1.0
        }
    }

    public func closeDrawer() {
        guard isDrawerVisible, let panel = drawerPanel else { return }
        removeDrawerMonitors()
        isDrawerVisible = false
        coordinator.setDrawerOpenState(false)

        let endFrame = CornerGeometry.drawerCollapsedFrame(expandedFrame: panel.frame)

        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.20
            ctx.timingFunction = CAMediaTimingFunction(name: .easeIn)
            panel.animator().setFrame(endFrame, display: true)
            panel.animator().alphaValue = 0.0
        } completionHandler: { [weak self] in
            Task { @MainActor in
                guard let self, !self.isDrawerVisible else { return }
                self.drawerPanel?.orderOut(nil)
                // Release SwiftUI hosting tree while closed to keep idle memory footprint low.
                self.drawerPanel?.contentViewController = nil
                self.updateCornerVisibility()
            }
        }
    }

    // MARK: - Corner Sensor & Progressive Peek

    private func setupSensorPanel() {
        let screen = targetScreen()
        let size = CornerGeometry.triggerCornerSize
        let frame = CGRect(x: screen.frame.maxX - size, y: screen.frame.minY, width: size, height: size)

        let panel = CornerSensorPanel(contentRect: frame)
        let view = CornerSensorView(frame: NSRect(origin: .zero, size: frame.size))
        view.onEntered = { [weak self] in
            self?.handleCornerEntered()
        }
        view.onMoved = { [weak self] globalPoint in
            self?.handleCornerMoved(globalPoint: globalPoint)
        }
        view.onExited = { [weak self] in
            self?.handleCornerExited()
        }
        view.onClicked = { [weak self] in
            self?.openDrawer()
        }
        panel.contentView = view
        self.sensorPanel = panel
        self.sensorView = view
    }

    private func setupPeekPanel() {
        let screen = targetScreen()
        let hiddenFrame = CornerGeometry.peekPanelFrame(progress: 0, screenFrame: screen.frame)
        let panel = CornerFloatingPanel(contentRect: hiddenFrame)
        let view = CornerPeekCardView(frame: NSRect(origin: .zero, size: hiddenFrame.size))
        view.onClicked = { [weak self] in
            self?.openDrawer()
        }
        view.onExited = { [weak self] in
            self?.handlePeekCardExited()
        }
        panel.contentView = view
        self.peekPanel = panel
        self.peekView = view
    }

    private func updateCornerVisibility() {
        guard let sensorPanel, let peekPanel, let peekView else { return }
        let enabled = coordinator.settings.cornerTriggerEnabled

        if enabled && !isDrawerVisible {
            sensorPanel.orderFrontRegardless()
        } else {
            sensorPanel.orderOut(nil)
        }

        if isDrawerVisible {
            peekPanel.orderOut(nil)
            return
        }

        if isPeeking {
            return
        }

        if enabled && coordinator.settings.showAmbientCornerBadge && currentBadgeCount > 0 {
            let screen = targetScreen()
            let ambientFrame = CornerGeometry.ambientBadgeFrame(screenFrame: screen.frame)
            peekView.update(badgeCount: currentBadgeCount, isAmbientOnly: true)
            peekPanel.setFrame(ambientFrame, display: true)
            peekPanel.alphaValue = 0.94
            peekPanel.orderFrontRegardless()
        } else {
            peekPanel.orderOut(nil)
        }
    }

    private func handleCornerEntered() {
        guard coordinator.settings.cornerTriggerEnabled, !isDrawerVisible else { return }
        isPeeking = true

        let screen = targetScreen()
        let cursor = NSEvent.mouseLocation
        let progress = max(0.65, CornerGeometry.peekProgress(cursor: cursor, screenFrame: screen.frame))
        let targetFrame = CornerGeometry.peekPanelFrame(progress: progress, screenFrame: screen.frame)

        peekView?.update(badgeCount: currentBadgeCount, isAmbientOnly: false)
        if let peekPanel {
            if !peekPanel.isVisible {
                peekPanel.setFrame(CornerGeometry.peekPanelFrame(progress: 0.15, screenFrame: screen.frame), display: false)
                peekPanel.alphaValue = 0.0
                peekPanel.orderFrontRegardless()
            }
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.16
                ctx.timingFunction = CAMediaTimingFunction(name: .easeOut)
                peekPanel.animator().setFrame(targetFrame, display: true)
                peekPanel.animator().alphaValue = 1.0
            }
        }

        scheduleDwellOpen()
    }

    private func handleCornerMoved(globalPoint: CGPoint) {
        guard isPeeking, !isDrawerVisible, let peekPanel else { return }
        let screen = targetScreen()
        let progress = max(0.55, CornerGeometry.peekProgress(cursor: globalPoint, screenFrame: screen.frame))
        let frame = CornerGeometry.peekPanelFrame(progress: progress, screenFrame: screen.frame)
        peekPanel.setFrame(frame, display: true)
    }

    private func handleCornerExited() {
        guard isPeeking, !isDrawerVisible else { return }
        // Keep peeking briefly if the cursor moved onto the peek card itself.
        let cursor = NSEvent.mouseLocation
        if let peekFrame = peekPanel?.frame, peekFrame.insetBy(dx: -6, dy: -6).contains(cursor) {
            return
        }
        cancelDwell()
        collapsePeekBackToRest()
    }

    private func handlePeekCardExited() {
        guard isPeeking, !isDrawerVisible else { return }
        let cursor = NSEvent.mouseLocation
        if let sensorFrame = sensorPanel?.frame, sensorFrame.contains(cursor) {
            return
        }
        cancelDwell()
        collapsePeekBackToRest()
    }

    private func collapsePeekBackToRest() {
        isPeeking = false
        guard let peekPanel else { return }
        let screen = targetScreen()

        if coordinator.settings.showAmbientCornerBadge && currentBadgeCount > 0 {
            let ambientFrame = CornerGeometry.ambientBadgeFrame(screenFrame: screen.frame)
            peekView?.update(badgeCount: currentBadgeCount, isAmbientOnly: true)
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.18
                ctx.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
                peekPanel.animator().setFrame(ambientFrame, display: true)
                peekPanel.animator().alphaValue = 0.94
            }
        } else {
            let hiddenFrame = CornerGeometry.peekPanelFrame(progress: 0, screenFrame: screen.frame)
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.16
                ctx.timingFunction = CAMediaTimingFunction(name: .easeIn)
                peekPanel.animator().setFrame(hiddenFrame, display: true)
                peekPanel.animator().alphaValue = 0.0
            } completionHandler: { [weak self] in
                Task { @MainActor in
                    guard let self, !self.isPeeking, !self.isDrawerVisible else { return }
                    self.updateCornerVisibility()
                }
            }
        }
    }

    private func hidePeekPanelImmediately() {
        peekPanel?.orderOut(nil)
    }

    private func scheduleDwellOpen() {
        cancelDwell()
        let delay = coordinator.settings.cornerSensitivity.dwellSeconds
        let work = DispatchWorkItem { [weak self] in
            Task { @MainActor in
                guard let self, self.isPeeking, !self.isDrawerVisible else { return }
                let cursor = NSEvent.mouseLocation
                let screen = self.targetScreen()
                let progress = CornerGeometry.peekProgress(cursor: cursor, screenFrame: screen.frame)
                if progress >= 0.72 {
                    self.openDrawer()
                }
            }
        }
        dwellWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }

    private func cancelDwell() {
        dwellWorkItem?.cancel()
        dwellWorkItem = nil
    }

    // MARK: - Dismiss Monitors (Active Only While Drawer Is Open)

    private func installDrawerDismissMonitors() {
        removeDrawerMonitors()

        globalClickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            Task { @MainActor in
                guard let self, self.isDrawerVisible else { return }
                let loc = NSEvent.mouseLocation
                if let frame = self.drawerPanel?.frame, !frame.contains(loc) {
                    self.closeDrawer()
                }
            }
        }

        localKeyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            if event.keyCode == 53 { // Escape
                Task { @MainActor in
                    self?.closeDrawer()
                }
                return nil
            }
            return event
        }
    }

    private func removeDrawerMonitors() {
        if let m = globalClickMonitor {
            NSEvent.removeMonitor(m)
            globalClickMonitor = nil
        }
        if let m = localKeyMonitor {
            NSEvent.removeMonitor(m)
            localKeyMonitor = nil
        }
    }

    // MARK: - Screen Layout

    private func installScreenObserver() {
        screenObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.repositionCornerPanels()
            }
        }
    }

    private func repositionCornerPanels() {
        let screen = targetScreen()
        let s = CornerGeometry.triggerCornerSize
        sensorPanel?.setFrame(
            CGRect(x: screen.frame.maxX - s, y: screen.frame.minY, width: s, height: s),
            display: false
        )
        if isDrawerVisible, let drawerPanel {
            let nextFrame = CornerGeometry.drawerExpandedFrame(visibleFrame: screen.visibleFrame)
            drawerPanel.setFrame(nextFrame, display: true)
        } else {
            updateCornerVisibility()
        }
    }

    private func targetScreen() -> NSScreen {
        let mouse = NSEvent.mouseLocation
        if let matching = NSScreen.screens.first(where: { $0.frame.contains(mouse) }) {
            return matching
        }
        return NSScreen.main ?? NSScreen.screens.first!
    }

    private func makeDrawerPanel(frame: CGRect) -> CornerFloatingPanel {
        let panel = CornerFloatingPanel(contentRect: frame, canBecomeKeyWindow: true)
        self.drawerPanel = panel
        return panel
    }
}

// MARK: - Lightweight AppKit Panels & Corner Views

private final class CornerSensorPanel: NSPanel {
    init(contentRect: CGRect) {
        super.init(
            contentRect: contentRect,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        level = .statusBar
        collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenAuxiliary]
        ignoresMouseEvents = false
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

private final class CornerFloatingPanel: NSPanel {
    private let allowKey: Bool

    init(contentRect: CGRect, canBecomeKeyWindow: Bool = false) {
        self.allowKey = canBecomeKeyWindow
        super.init(
            contentRect: contentRect,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        level = .floating
        collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenAuxiliary]
    }

    override var canBecomeKey: Bool { allowKey }
    override var canBecomeMain: Bool { false }
}

private final class CornerSensorView: NSView {
    var onEntered: (() -> Void)?
    var onMoved: ((CGPoint) -> Void)?
    var onExited: (() -> Void)?
    var onClicked: (() -> Void)?

    private var trackingArea: NSTrackingArea?

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let existing = trackingArea {
            removeTrackingArea(existing)
        }
        let area = NSTrackingArea(
            rect: bounds,
            options: [.mouseEnteredAndExited, .mouseMoved, .activeAlways, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        trackingArea = area
    }

    override func mouseEntered(with event: NSEvent) {
        onEntered?()
    }

    override func mouseMoved(with event: NSEvent) {
        onMoved?(NSEvent.mouseLocation)
    }

    override func mouseExited(with event: NSEvent) {
        onExited?()
    }

    override func mouseDown(with event: NSEvent) {
        onClicked?()
    }
}

private final class CornerPeekCardView: NSView {
    var onClicked: (() -> Void)?
    var onExited: (() -> Void)?

    private var badgeCount: Int = 0
    private var isAmbientOnly: Bool = true
    private var trackingArea: NSTrackingArea?

    func update(badgeCount: Int, isAmbientOnly: Bool) {
        self.badgeCount = badgeCount
        self.isAmbientOnly = isAmbientOnly
        needsDisplay = true
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let existing = trackingArea {
            removeTrackingArea(existing)
        }
        let area = NSTrackingArea(
            rect: bounds,
            options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        trackingArea = area
    }

    override func mouseDown(with event: NSEvent) {
        onClicked?()
    }

    override func mouseExited(with event: NSEvent) {
        onExited?()
    }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)

        let cardRect = bounds.insetBy(dx: 2, dy: 2)
        let radius: CGFloat = isAmbientOnly ? cardRect.height / 2.0 : 14.0
        let bgPath = NSBezierPath(roundedRect: cardRect, xRadius: radius, yRadius: radius)

        NSColor(calibratedRed: 0.11, green: 0.12, blue: 0.16, alpha: 0.92).setFill()
        bgPath.fill()

        NSColor.white.withAlphaComponent(0.18).setStroke()
        bgPath.lineWidth = 1.0
        bgPath.stroke()

        // Draw crisp corner icon
        let symName = "chevron.left.forwardslash.chevron.right"
        let cfg = NSImage.SymbolConfiguration(pointSize: isAmbientOnly ? 11.5 : 15.0, weight: .semibold)
        if let img = NSImage(systemSymbolName: symName, accessibilityDescription: "Nook")?
            .withSymbolConfiguration(cfg) {
            let tinted = img.copy() as? NSImage ?? img
            tinted.isTemplate = false
            tinted.lockFocus()
            NSColor.white.withAlphaComponent(0.92).set()
            NSRect(origin: .zero, size: tinted.size).fill(using: .sourceAtop)
            tinted.unlockFocus()

            let iconX: CGFloat = isAmbientOnly
                ? cardRect.minX + 10
                : round(cardRect.midX - tinted.size.width / 2.0)
            let iconY = round(cardRect.midY - tinted.size.height / 2.0)
            tinted.draw(in: NSRect(x: iconX, y: iconY, width: tinted.size.width, height: tinted.size.height))
        }

        // Draw iOS-style red notification badge when unread > 0
        if badgeCount > 0 {
            let label = badgeCount > 99 ? "99+" : "\(badgeCount)"
            let font = NSFont.monospacedDigitSystemFont(ofSize: 10.5, weight: .bold)
            let attrs: [NSAttributedString.Key: Any] = [
                .font: font,
                .foregroundColor: NSColor.white
            ]
            let textSize = (label as NSString).size(withAttributes: attrs)
            let badgeH: CGFloat = 17.0
            let badgeW = max(badgeH, ceil(textSize.width) + 9.0)

            let badgeRect: NSRect
            if isAmbientOnly {
                badgeRect = NSRect(
                    x: cardRect.maxX - badgeW - 6,
                    y: round(cardRect.midY - badgeH / 2.0),
                    width: badgeW,
                    height: badgeH
                )
            } else {
                badgeRect = NSRect(
                    x: cardRect.maxX - badgeW - 8,
                    y: cardRect.maxY - badgeH - 8,
                    width: badgeW,
                    height: badgeH
                )
            }

            NSColor(calibratedRed: 1.0, green: 0.23, blue: 0.19, alpha: 1.0).setFill()
            NSBezierPath(roundedRect: badgeRect, xRadius: badgeH / 2.0, yRadius: badgeH / 2.0).fill()

            let textRect = NSRect(
                x: round(badgeRect.midX - textSize.width / 2.0),
                y: round(badgeRect.midY - textSize.height / 2.0),
                width: ceil(textSize.width),
                height: ceil(textSize.height)
            )
            (label as NSString).draw(in: textRect, withAttributes: attrs)
        }
    }
}
