import Foundation

/// Extensible provider identifier for the icon rail (GitHub in v1, ready for future providers).
public enum NookProviderID: String, Codable, CaseIterable, Identifiable, Sendable {
    case github

    public var id: String { rawValue }

    public var titleKey: String {
        switch self {
        case .github: return "provider.github"
        }
    }

    public var symbolName: String {
        switch self {
        case .github: return "chevron.left.forwardslash.chevron.right"
        }
    }
}

public struct ProviderDescriptor: Identifiable, Equatable, Sendable {
    public let id: NookProviderID
    public let badgeCount: Int
    public let isConnected: Bool

    public init(id: NookProviderID, badgeCount: Int, isConnected: Bool) {
        self.id = id
        self.badgeCount = badgeCount
        self.isConnected = isConnected
    }
}
