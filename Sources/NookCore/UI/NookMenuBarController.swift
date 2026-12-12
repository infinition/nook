import AppKit

@MainActor
public final class NookMenuBarController: NSObject {
    private unowned let coordinator: NookCoordinator
    private var statusItem: NSStatusItem?
    private var indicatorView: NookMenuBarView?

    public init(coordinator: NookCoordinator) {
        self.coordinator = coordinator
        super.init()
    }

    public func install() {
        guard statusItem == nil else { return }
        let item = NSStatusBar.system.statusItem(withLength: 28)
        let view = NookMenuBarView()
        view.onLeftClick = { [weak self] in
            self?.coordinator.toggleDrawer()
        }
        view.onRightClick = { [weak self] event in
            self?.showContextMenu(with: event)
        }

        if let button = item.button {
            button.title = ""
            button.image = nil
            view.frame = button.bounds
            view.autoresizingMask = [.width, .height]
            button.addSubview(view)
        }

        self.statusItem = item
        self.indicatorView = view
        updateAppearance(badgeCount: coordinator.totalBadgeCount)
    }

    public func uninstall() {
        if let item = statusItem {
            NSStatusBar.system.removeStatusItem(item)
        }
        statusItem = nil
        indicatorView = nil
    }

    public func updateAppearance(badgeCount: Int) {
        indicatorView?.update(badgeCount: badgeCount)
        statusItem?.button?.toolTip = badgeCount > 0
            ? "\(L10n.shared.t("app.name")) (\(badgeCount))"
            : L10n.shared.t("app.name")
    }

    private func showContextMenu(with event: NSEvent) {
        guard let button = statusItem?.button else { return }
        let l10n = L10n.shared
        let menu = NSMenu()

        let toggleTitle = coordinator.isDrawerOpen ? l10n.t("app.close_drawer") : l10n.t("app.open_drawer")
        let toggleItem = NSMenuItem(title: toggleTitle, action: #selector(menuToggle), keyEquivalent: "")
        toggleItem.target = self
        menu.addItem(toggleItem)

        let refreshItem = NSMenuItem(title: l10n.t("app.refresh"), action: #selector(menuRefresh), keyEquivalent: "r")
        refreshItem.target = self
        menu.addItem(refreshItem)

        if coordinator.totalBadgeCount > 0 {
            let readItem = NSMenuItem(title: l10n.t("app.mark_all_read"), action: #selector(menuMarkRead), keyEquivalent: "")
            readItem.target = self
            menu.addItem(readItem)
        }

        menu.addItem(.separator())

        let settingsItem = NSMenuItem(title: l10n.t("app.settings"), action: #selector(menuOpenSettings), keyEquivalent: ",")
        settingsItem.target = self
        menu.addItem(settingsItem)

        menu.addItem(.separator())

        let quitItem = NSMenuItem(title: l10n.t("app.quit"), action: #selector(menuQuit), keyEquivalent: "q")
        quitItem.target = self
        menu.addItem(quitItem)

        NSMenu.popUpContextMenu(menu, with: event, for: button)
    }

    @objc private func menuToggle() {
        coordinator.toggleDrawer()
    }

    @objc private func menuRefresh() {
        Task { await coordinator.refreshNow() }
    }

    @objc private func menuMarkRead() {
        coordinator.markAllRead()
    }

    @objc private func menuOpenSettings() {
        coordinator.isShowingSettings = true
        coordinator.openDrawer()
    }

    @objc private func menuQuit() {
        coordinator.quitApplication()
    }
}

@MainActor
private final class NookMenuBarView: NSView {
    var onLeftClick: (() -> Void)?
    var onRightClick: ((NSEvent) -> Void)?

    private var badgeCount: Int = 0

    func update(badgeCount: Int) {
        self.badgeCount = badgeCount
        needsDisplay = true
    }

    override func mouseDown(with event: NSEvent) {
        if event.modifierFlags.contains(.control) {
            onRightClick?(event)
        } else {
            onLeftClick?()
        }
    }

    override func rightMouseDown(with event: NSEvent) {
        onRightClick?(event)
    }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        let isDark = effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        let tint: NSColor = isDark ? .white : .labelColor

        let cfg = NSImage.SymbolConfiguration(pointSize: 13.0, weight: .medium)
        if let img = NSImage(systemSymbolName: "inset.filled.bottomright.rectangle", accessibilityDescription: "Nook")?
            .withSymbolConfiguration(cfg) {
            let tinted = img.copy() as? NSImage ?? img
            tinted.isTemplate = false
            tinted.lockFocus()
            tint.set()
            NSRect(origin: .zero, size: tinted.size).fill(using: .sourceAtop)
            tinted.unlockFocus()

            let drawRect = NSRect(
                x: round(bounds.midX - tinted.size.width / 2.0),
                y: round(bounds.midY - tinted.size.height / 2.0),
                width: tinted.size.width,
                height: tinted.size.height
            )
            tinted.draw(in: drawRect)
        }

        if badgeCount > 0 {
            let dotSize: CGFloat = 6.0
            let dotRect = NSRect(
                x: bounds.maxX - dotSize - 3.5,
                y: bounds.maxY - dotSize - 4.0,
                width: dotSize,
                height: dotSize
            )
            NSColor(calibratedRed: 1.0, green: 0.23, blue: 0.19, alpha: 1.0).setFill()
            NSBezierPath(ovalIn: dotRect).fill()
        }
    }
}
