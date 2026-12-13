import Foundation

public enum GitHubWorkItemKind: String, Codable, Sendable, Equatable {
    case issue
    case pullRequest
}

public enum GitHubWorkItemActivityKind: String, Codable, Sendable, Equatable {
    case opened
    case commented
    case pushed
    case approved
    case changesRequested
    case reviewed
    case updated
}

public struct GitHubWorkItemActivity: Codable, Equatable, Sendable {
    public let kind: GitHubWorkItemActivityKind
    public let actorLogin: String
    public let excerpt: String?
    public let date: Date

    public init(
        kind: GitHubWorkItemActivityKind,
        actorLogin: String,
        excerpt: String? = nil,
        date: Date
    ) {
        self.kind = kind
        self.actorLogin = actorLogin
        self.excerpt = excerpt
        self.date = date
    }
}

public struct GitHubWorkItem: Identifiable, Codable, Equatable, Sendable {
    public let id: String
    public let kind: GitHubWorkItemKind
    public let repoFullName: String
    public let number: Int
    public let title: String
    public let authorLogin: String
    public let urlString: String
    public let updatedAt: Date
    public let createdAt: Date
    public let commentCount: Int
    public let isDraft: Bool
    public let labels: [String]
    public let lastActivity: GitHubWorkItemActivity?

    public var repoShortName: String {
        repoFullName.split(separator: "/").last.map(String.init) ?? repoFullName
    }

    public var url: URL? {
        URL(string: urlString)
    }

    public init(
        id: String,
        kind: GitHubWorkItemKind,
        repoFullName: String,
        number: Int,
        title: String,
        authorLogin: String,
        urlString: String,
        updatedAt: Date,
        createdAt: Date,
        commentCount: Int = 0,
        isDraft: Bool = false,
        labels: [String] = [],
        lastActivity: GitHubWorkItemActivity? = nil
    ) {
        self.id = id
        self.kind = kind
        self.repoFullName = repoFullName
        self.number = number
        self.title = title
        self.authorLogin = authorLogin
        self.urlString = urlString
        self.updatedAt = updatedAt
        self.createdAt = createdAt
        self.commentCount = commentCount
        self.isDraft = isDraft
        self.labels = labels
        self.lastActivity = lastActivity
    }
}

public struct GitHubWorkflowFailure: Identifiable, Codable, Equatable, Sendable {
    public let id: String
    public let repoFullName: String
    public let checkName: String
    public let conclusion: String
    public let detailsURLString: String
    public let completedAt: Date?

    public var repoShortName: String {
        repoFullName.split(separator: "/").last.map(String.init) ?? repoFullName
    }

    public var url: URL? {
        URL(string: detailsURLString)
    }

    public init(
        id: String,
        repoFullName: String,
        checkName: String,
        conclusion: String,
        detailsURLString: String,
        completedAt: Date?
    ) {
        self.id = id
        self.repoFullName = repoFullName
        self.checkName = checkName
        self.conclusion = conclusion
        self.detailsURLString = detailsURLString
        self.completedAt = completedAt
    }
}

public struct GitHubFollower: Identifiable, Codable, Equatable, Hashable, Sendable {
    public let login: String
    public let name: String?
    public let urlString: String

    public var id: String { login.lowercased() }

    public var url: URL? {
        URL(string: urlString)
    }

    public init(login: String, name: String? = nil, urlString: String? = nil) {
        self.login = login
        self.name = name
        self.urlString = urlString ?? "https://github.com/\(login)"
    }
}

public struct GitHubStarDelta: Identifiable, Codable, Equatable, Sendable {
    public let repoFullName: String
    public let delta: Int
    public let totalStars: Int
    public let urlString: String
    public let detectedAt: Date

    public var id: String { repoFullName }

    public var repoShortName: String {
        repoFullName.split(separator: "/").last.map(String.init) ?? repoFullName
    }

    public var url: URL? {
        URL(string: urlString)
    }

    public init(
        repoFullName: String,
        delta: Int,
        totalStars: Int,
        urlString: String,
        detectedAt: Date = Date()
    ) {
        self.repoFullName = repoFullName
        self.delta = delta
        self.totalStars = totalStars
        self.urlString = urlString
        self.detectedAt = detectedAt
    }
}

public struct GitHubBaselineSnapshot: Codable, Equatable, Sendable {
    public var viewerLogin: String
    public var repoStars: [String: Int]
    public var followers: [GitHubFollower]
    public var lastReadAt: Date
    public var seenWorkItemDates: [String: Date]
    public var pendingStarDeltas: [GitHubStarDelta]
    public var pendingGainedFollowers: [GitHubFollower]
    public var pendingLostFollowers: [GitHubFollower]
    public var updatedAt: Date

    public init(
        viewerLogin: String = "",
        repoStars: [String: Int] = [:],
        followers: [GitHubFollower] = [],
        lastReadAt: Date = .distantPast,
        seenWorkItemDates: [String: Date] = [:],
        pendingStarDeltas: [GitHubStarDelta] = [],
        pendingGainedFollowers: [GitHubFollower] = [],
        pendingLostFollowers: [GitHubFollower] = [],
        updatedAt: Date = Date()
    ) {
        self.viewerLogin = viewerLogin
        self.repoStars = repoStars
        self.followers = followers
        self.lastReadAt = lastReadAt
        self.seenWorkItemDates = seenWorkItemDates
        self.pendingStarDeltas = pendingStarDeltas
        self.pendingGainedFollowers = pendingGainedFollowers
        self.pendingLostFollowers = pendingLostFollowers
        self.updatedAt = updatedAt
    }
}

public struct GitHubDashboardState: Equatable, Sendable {
    public var viewerLogin: String
    public var authSource: GitHubAuthSource
    public var workItems: [GitHubWorkItem]
    public var unreadWorkItemIDs: Set<String>
    public var failedWorkflows: [GitHubWorkflowFailure]
    public var totalStars: Int
    public var totalReposIndexed: Int
    public var totalFollowers: Int
    public var starDeltas: [GitHubStarDelta]
    public var gainedFollowers: [GitHubFollower]
    public var lostFollowers: [GitHubFollower]
    public var hasBaseline: Bool
    public var lastSyncedAt: Date?
    public var checkedWorkflowRepoCount: Int

    public init(
        viewerLogin: String = "",
        authSource: GitHubAuthSource = .none,
        workItems: [GitHubWorkItem] = [],
        unreadWorkItemIDs: Set<String> = [],
        failedWorkflows: [GitHubWorkflowFailure] = [],
        totalStars: Int = 0,
        totalReposIndexed: Int = 0,
        totalFollowers: Int = 0,
        starDeltas: [GitHubStarDelta] = [],
        gainedFollowers: [GitHubFollower] = [],
        lostFollowers: [GitHubFollower] = [],
        hasBaseline: Bool = false,
        lastSyncedAt: Date? = nil,
        checkedWorkflowRepoCount: Int = 20
    ) {
        self.viewerLogin = viewerLogin
        self.authSource = authSource
        self.workItems = workItems
        self.unreadWorkItemIDs = unreadWorkItemIDs
        self.failedWorkflows = failedWorkflows
        self.totalStars = totalStars
        self.totalReposIndexed = totalReposIndexed
        self.totalFollowers = totalFollowers
        self.starDeltas = starDeltas
        self.gainedFollowers = gainedFollowers
        self.lostFollowers = lostFollowers
        self.hasBaseline = hasBaseline
        self.lastSyncedAt = lastSyncedAt
        self.checkedWorkflowRepoCount = checkedWorkflowRepoCount
    }

    public var inboxUnreadCount: Int {
        unreadWorkItemIDs.count
    }

    public var activityUnreadCount: Int {
        let starEvents = starDeltas.reduce(0) { $0 + max(0, $1.delta) }
        return starEvents + gainedFollowers.count + lostFollowers.count
    }

    public var workflowAlertCount: Int {
        failedWorkflows.count
    }

    public var totalBadgeCount: Int {
        inboxUnreadCount + activityUnreadCount + workflowAlertCount
    }
}

public enum GitHubAuthSource: String, Codable, Equatable, Sendable {
    case none
    case keychain
    case ghCLI
}
