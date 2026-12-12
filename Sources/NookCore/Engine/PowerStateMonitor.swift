import Foundation
import AppKit

@MainActor
public final class PowerStateMonitor {
    public var onPauseStateChanged: ((Bool) -> Void)?

    private var isDisplayAsleep = false
    private var isSystemAsleep = false
    private var isScreenLocked = false
    private var observers: [NSObjectProtocol] = []
    private var distributedObservers: [NSObjectProtocol] = []

    public init() {}

    public var shouldPause: Bool {
        isDisplayAsleep || isSystemAsleep || isScreenLocked
    }

    public func start() {
        let ws = NSWorkspace.shared.notificationCenter
        observers.append(
            ws.addObserver(forName: NSWorkspace.screensDidSleepNotification, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor in
                    self?.isDisplayAsleep = true
                    self?.emit()
                }
            }
        )
        observers.append(
            ws.addObserver(forName: NSWorkspace.screensDidWakeNotification, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor in
                    self?.isDisplayAsleep = false
                    self?.emit()
                }
            }
        )
        observers.append(
            ws.addObserver(forName: NSWorkspace.willSleepNotification, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor in
                    self?.isSystemAsleep = true
                    self?.emit()
                }
            }
        )
        observers.append(
            ws.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor in
                    self?.isSystemAsleep = false
                    self?.emit()
                }
            }
        )

        let dist = DistributedNotificationCenter.default()
        distributedObservers.append(
            dist.addObserver(forName: Notification.Name("com.apple.screenIsLocked"), object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor in
                    self?.isScreenLocked = true
                    self?.emit()
                }
            }
        )
        distributedObservers.append(
            dist.addObserver(forName: Notification.Name("com.apple.screenIsUnlocked"), object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor in
                    self?.isScreenLocked = false
                    self?.emit()
                }
            }
        )
    }

    public func stop() {
        let ws = NSWorkspace.shared.notificationCenter
        for obs in observers {
            ws.removeObserver(obs)
        }
        observers.removeAll()

        let dist = DistributedNotificationCenter.default()
        for obs in distributedObservers {
            dist.removeObserver(obs)
        }
        distributedObservers.removeAll()
    }

    private func emit() {
        onPauseStateChanged?(shouldPause)
    }
}
