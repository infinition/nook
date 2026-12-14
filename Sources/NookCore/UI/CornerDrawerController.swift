import AppKit
import SwiftUI

@MainActor
public final class CornerDrawerController: NSObject {
    private unowned let coordinator: NookCoordinator

    private var sensorPanels: [CornerSensorPanel] = []
    private var peekPanel: CornerFloatingPanel?
    private var peekView: CornerPeekCardView?
    private var drawerPanel: CornerFloatingPanel?

    private var dwellWorkItem: DispatchWorkItem?
    private var globalClickMonitor: Any?
    private var localKeyMonitor: Any?
    private var screenObserver: NSObjectProtocol?
    private var spaceObserver: NSObjectProtocol?

    private var isPeeking = false
    private var isDrawerVisible = false
    private var currentBadgeCount = 0

    private var activeCorner: TriggerCorner {
        coordinator.settings.triggerCorner
    }

    public init(coordinator: NookCoordinator) {
        self.coordinator = coordinator
        super.init()
    }

    public func install() {
        setupSensorPanels()
        setupPeekPanel()
        installScreenAndSpaceObservers()
        refreshConfiguration()
    }

    public func uninstall() {
        cancelDwell()
        removeDrawerMonitors()
        if let obs = screenObserver {
            NotificationCenter.default.removeObserver(obs)
            screenObserver = nil
        }
        if let obs = spaceObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(obs)
            spaceObserver = nil
        }
        drawerPanel?.orderOut(nil)
        drawerPanel?.contentViewController = nil
        drawerPanel = nil

        teardownPeekPanel()
        teardownSensorPanels()
    }

    public func refreshConfiguration() {
        repositionCornerPanels(animatedDrawerMove: true)
        updateCornerVisibility()
    }

    public func updateBadgeCount(_ count: Int) {
        currentBadgeCount = count
        peekView?.update(badgeCount: count, isAmbientOnly: !isPeeking)
        updateCornerVisibility()
    }

    // MARK: - Open & Close Drawer With Smooth Corner Animation

    public func openDrawer() {
        guard !isDrawerVisible else { return }
        cancelDwell()
        isPeeking = false
        hidePeekPanelImmediately()

        let screen = targetScreen()
        let corner = activeCorner
        let expandedFrame = CornerGeometry.drawerExpandedFrame(visibleFrame: screen.visibleFrame, corner: corner)
        let startFrame = CornerGeometry.drawerCollapsedFrame(expandedFrame: expandedFrame, corner: corner)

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
        updateCornerVisibility()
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

        let endFrame = CornerGeometry.drawerCollapsedFrame(expandedFrame: panel.frame, corner: activeCorner)
        // Re-arm corner sensors right away so reopening on the current or next Space works without delay.
        updateSensorPanelsVisibility()

        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.20
            ctx.timingFunction = CAMediaTimingFunction(name: .easeIn)
            panel.animator().setFrame(endFrame, display: true)
            panel.animator().alphaValue = 0.0
        } completionHandler: { [weak self] in
            Task { @MainActor in
                guard let self, !self.isDrawerVisible else { return }
                self.drawerPanel?.orderOut(nil)
                // Release SwiftUI hosting tree and window while closed so the next
                // open creates a fresh panel attached to the active Space.
                self.drawerPanel?.contentViewController = nil
                self.drawerPanel = nil
                self.updateCornerVisibility()
            }
        }
    }

    // MARK: - Corner Sensors (Per Screen, All Spaces) & Progressive Peek

    private func setupSensorPanels() {
        teardownSensorPanels()
        let corner = activeCorner
        for screen in NSScreen.screens {
            let frame = CornerGeometry.sensorFrame(screenFrame: screen.frame, corner: corner)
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
            sensorPanels.append(panel)
        }
    }

    private func teardownSensorPanels() {
        for panel in sensorPanels {
            panel.orderOut(nil)
            panel.contentView = nil
        }
        sensorPanels.removeAll()
    }

    private func setupPeekPanel() {
        teardownPeekPanel()
        let screen = targetScreen()
        let hiddenFrame = CornerGeometry.peekPanelFrame(progress: 0, screenFrame: screen.frame, corner: activeCorner)
        let panel = CornerFloatingPanel(contentRect: hiddenFrame, isPeekPanel: true)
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

    private func ensurePeekPanel() {
        if peekPanel == nil {
            setupPeekPanel()
        }
    }

    private func teardownPeekPanel() {
        peekPanel?.orderOut(nil)
        peekPanel?.contentView = nil
        peekPanel = nil
        peekView = nil
    }

    private func updateSensorPanelsVisibility() {
        let enabled = coordinator.settings.cornerTriggerEnabled
        for panel in sensorPanels {
            if enabled && !isDrawerVisible {
                panel.orderFrontRegardless()
            } else {
                panel.orderOut(nil)
            }
        }
    }

    private func updateCornerVisibility() {
        updateSensorPanelsVisibility()

        let enabled = coordinator.settings.cornerTriggerEnabled

        if isDrawerVisible {
            teardownPeekPanel()
            return
        }

        if isPeeking {
            return
        }

        if enabled && coordinator.settings.showAmbientCornerBadge && currentBadgeCount > 0 {
            ensurePeekPanel()
            guard let peekPanel, let peekView else { return }
            let screen = targetScreen()
            let ambientFrame = CornerGeometry.ambientBadgeFrame(
                screenFrame: screen.frame,
                visibleFrame: screen.visibleFrame,
                corner: activeCorner
            )
            peekView.update(badgeCount: currentBadgeCount, isAmbientOnly: true)
            peekPanel.setFrame(ambientFrame, display: true)
            peekPanel.alphaValue = 0.94
            peekPanel.orderFrontRegardless()
        } else {
            teardownPeekPanel()
        }
    }

    private func handleCornerEntered() {
        guard coordinator.settings.cornerTriggerEnabled, !isDrawerVisible else { return }
        isPeeking = true
        ensurePeekPanel()

        let screen = targetScreen()
        let corner = activeCorner
        let cursor = NSEvent.mouseLocation
        let progress = max(0.65, CornerGeometry.peekProgress(cursor: cursor, screenFrame: screen.frame, corner: corner))
        let targetFrame = CornerGeometry.peekPanelFrame(progress: progress, screenFrame: screen.frame, corner: corner)

        peekView?.update(badgeCount: currentBadgeCount, isAmbientOnly: false)
        if let peekPanel {
            if !peekPanel.isVisible {
                peekPanel.setFrame(
                    CornerGeometry.peekPanelFrame(progress: 0.15, screenFrame: screen.frame, corner: corner),
                    display: false
                )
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
        let corner = activeCorner
        let progress = max(0.55, CornerGeometry.peekProgress(cursor: globalPoint, screenFrame: screen.frame, corner: corner))
        let frame = CornerGeometry.peekPanelFrame(progress: progress, screenFrame: screen.frame, corner: corner)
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
        if sensorPanels.contains(where: { $0.frame.contains(cursor) }) {
            return
        }
        cancelDwell()
        collapsePeekBackToRest()
    }

    private func collapsePeekBackToRest() {
        isPeeking = false
        guard let peekPanel else { return }
        let screen = targetScreen()
        let corner = activeCorner

        if coordinator.settings.showAmbientCornerBadge && currentBadgeCount > 0 {
            let ambientFrame = CornerGeometry.ambientBadgeFrame(
                screenFrame: screen.frame,
                visibleFrame: screen.visibleFrame,
                corner: corner
            )
            peekView?.update(badgeCount: currentBadgeCount, isAmbientOnly: true)
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.18
                ctx.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
                peekPanel.animator().setFrame(ambientFrame, display: true)
                peekPanel.animator().alphaValue = 0.94
            }
        } else {
            let hiddenFrame = CornerGeometry.peekPanelFrame(progress: 0, screenFrame: screen.frame, corner: corner)
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.16
                ctx.timingFunction = CAMediaTimingFunction(name: .easeIn)
                peekPanel.animator().setFrame(hiddenFrame, display: true)
                peekPanel.animator().alphaValue = 0.0
            } completionHandler: { [weak self] in
                Task { @MainActor in
                    guard let self, !self.isPeeking, !self.isDrawerVisible else { return }
                    self.teardownPeekPanel()
                    self.updateCornerVisibility()
                }
            }
        }
    }

    private func hidePeekPanelImmediately() {
        teardownPeekPanel()
    }

    private func scheduleDwellOpen() {
        cancelDwell()
        let delay = coordinator.settings.cornerSensitivity.dwellSeconds
        let work = DispatchWorkItem { [weak self] in
            Task { @MainActor in
                guard let self, self.isPeeking, !self.isDrawerVisible else { return }
                let cursor = NSEvent.mouseLocation
                let screen = self.targetScreen()
                let progress = CornerGeometry.peekProgress(
                    cursor: cursor,
                    screenFrame: screen.frame,
                    corner: self.activeCorner
                )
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

    // MARK: - Screen Layout & macOS Spaces

    private func installScreenAndSpaceObservers() {
        screenObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.repositionCornerPanels(animatedDrawerMove: false)
            }
        }

        spaceObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.activeSpaceDidChangeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.handleActiveSpaceChanged()
            }
        }
    }

    private func handleActiveSpaceChanged() {
        cancelDwell()
        if isDrawerVisible {
            closeDrawer()
            return
        }
        isPeeking = false
        // Panels are bound to a single Space now, so rebuild them for the active one.
        teardownPeekPanel()
        updateCornerVisibility()
    }

    private func repositionCornerPanels(animatedDrawerMove: Bool) {
        setupSensorPanels()

        let screen = targetScreen()
        let corner = activeCorner
        if isDrawerVisible, let drawerPanel {
            let nextFrame = CornerGeometry.drawerExpandedFrame(visibleFrame: screen.visibleFrame, corner: corner)
            if animatedDrawerMove {
                NSAnimationContext.runAnimationGroup { ctx in
                    ctx.duration = 0.22
                    ctx.timingFunction = CAMediaTimingFunction(controlPoints: 0.16, 1.0, 0.3, 1.0)
                    drawerPanel.animator().setFrame(nextFrame, display: true)
                }
            } else {
                drawerPanel.setFrame(nextFrame, display: true)
            }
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
        let panel = CornerFloatingPanel(contentRect: frame, canBecomeKeyWindow: true, isPeekPanel: false)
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
        // Minimal non-zero alpha keeps WindowServer hit-testing active across all Spaces.
        backgroundColor = NSColor(white: 0.0, alpha: 0.001)
        hasShadow = false
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.statusWindow)) + 1)
        collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenAuxiliary]
        ignoresMouseEvents = false
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

private final class CornerFloatingPanel: NSPanel {
    private let allowKey: Bool

    init(contentRect: CGRect, canBecomeKeyWindow: Bool = false, isPeekPanel: Bool = false) {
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
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        level = isPeekPanel
            ? NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.statusWindow)) + 1)
            : .floating
        // Peek and drawer belong to the Space where they are shown. Recreating
        // them when hidden avoids AppKit pinning a reused panel to an old Space.
        collectionBehavior = [.moveToActiveSpace, .ignoresCycle, .fullScreenAuxiliary]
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
