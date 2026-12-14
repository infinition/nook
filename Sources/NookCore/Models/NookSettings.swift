import Foundation

public enum TriggerCorner: String, Codable, CaseIterable, Sendable {
    case bottomRight
    case bottomLeft
    case topRight
    case topLeft

    public var isLeft: Bool {
        self == .bottomLeft || self == .topLeft
    }

    public var isTop: Bool {
        self == .topLeft || self == .topRight
    }
}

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
    public var triggerCorner: TriggerCorner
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
        triggerCorner: TriggerCorner = .bottomRight,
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
        self.triggerCorner = triggerCorner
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

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.cornerTriggerEnabled = try c.decodeIfPresent(Bool.self, forKey: .cornerTriggerEnabled) ?? true
        self.triggerCorner = try c.decodeIfPresent(TriggerCorner.self, forKey: .triggerCorner) ?? .bottomRight
        self.showAmbientCornerBadge = try c.decodeIfPresent(Bool.self, forKey: .showAmbientCornerBadge) ?? true
        self.cornerSensitivity = try c.decodeIfPresent(CornerSensitivity.self, forKey: .cornerSensitivity) ?? .balanced
        self.showMenuBarIcon = try c.decodeIfPresent(Bool.self, forKey: .showMenuBarIcon) ?? true
        let rawMinutes = try c.decodeIfPresent(Int.self, forKey: .refreshIntervalMinutes) ?? 60
        self.refreshIntervalMinutes = Self.allowedRefreshMinutes.contains(rawMinutes) ? rawMinutes : 60
        self.monitorFailedWorkflows = try c.decodeIfPresent(Bool.self, forKey: .monitorFailedWorkflows) ?? true
        self.trackStarsAndFollowers = try c.decodeIfPresent(Bool.self, forKey: .trackStarsAndFollowers) ?? true
        self.groupInboxByRepo = try c.decodeIfPresent(Bool.self, forKey: .groupInboxByRepo) ?? true
        self.launchAtLogin = try c.decodeIfPresent(Bool.self, forKey: .launchAtLogin) ?? false
        self.language = try c.decodeIfPresent(AppLanguage.self, forKey: .language) ?? .system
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
