import Foundation

public enum CornerSensitivity: String, Codable, CaseIterable, Sendable {
    case fast
    case balanced
    case deliberate

    public var dwellSeconds: TimeInterval {
        switch self {
        case .fast: return 0.08
        case .balanced: return 0.16
        case .deliberate: return 0.30
        }
    }
}

public struct NookSettings: Codable, Equatable, Sendable {
    public var cornerTriggerEnabled: Bool
    public var showAmbientCornerBadge: Bool
    public var cornerSensitivity: CornerSensitivity
    public var showMenuBarIcon: Bool
    /// Refresh interval in minutes (`0` means manual only).
    public var refreshIntervalMinutes: Int
    public var monitorFailedWorkflows: Bool
    public var trackStarsAndFollowers: Bool
    public var groupInboxByRepo: Bool
    public var launchAtLogin: Bool
    public var language: AppLanguage

    public static let allowedRefreshMinutes = [0, 15, 30, 60, 180, 360]

    public init(
        cornerTriggerEnabled: Bool = true,
        showAmbientCornerBadge: Bool = true,
        cornerSensitivity: CornerSensitivity = .balanced,
        showMenuBarIcon: Bool = true,
        refreshIntervalMinutes: Int = 60,
        monitorFailedWorkflows: Bool = true,
        trackStarsAndFollowers: Bool = true,
        groupInboxByRepo: Bool = true,
        launchAtLogin: Bool = false,
        language: AppLanguage = .system
    ) {
        self.cornerTriggerEnabled = cornerTriggerEnabled
        self.showAmbientCornerBadge = showAmbientCornerBadge
        self.cornerSensitivity = cornerSensitivity
        self.showMenuBarIcon = showMenuBarIcon
        self.refreshIntervalMinutes = Self.allowedRefreshMinutes.contains(refreshIntervalMinutes)
            ? refreshIntervalMinutes : 60
        self.monitorFailedWorkflows = monitorFailedWorkflows
        self.trackStarsAndFollowers = trackStarsAndFollowers
        self.groupInboxByRepo = groupInboxByRepo
        self.launchAtLogin = launchAtLogin
        self.language = language
    }
}

public final class SettingsStore: @unchecked Sendable {
    private let defaults: UserDefaults
    private let storageKey: String

    public init(defaults: UserDefaults = .standard, storageKey: String = "com.infinition.Nook.settings.v1") {
        self.defaults = defaults
        self.storageKey = storageKey
    }

    public func load() -> NookSettings {
        guard let data = defaults.data(forKey: storageKey),
              let decoded = try? JSONDecoder().decode(NookSettings.self, from: data) else {
            return NookSettings()
        }
        return decoded
    }

    public func save(_ settings: NookSettings) {
        if let data = try? JSONEncoder().encode(settings) {
            defaults.set(data, forKey: storageKey)
        }
    }
}
