import Foundation

public enum GitHubServiceError: LocalizedError, Sendable {
    case missingCredential
    case invalidResponse
    case httpError(statusCode: Int, message: String)
    case graphQLError(message: String)

    public var errorDescription: String? {
        switch self {
        case .missingCredential:
            return "No GitHub token configured"
        case .invalidResponse:
            return "Invalid response from GitHub API"
        case .httpError(let code, let message):
            return "HTTP \(code): \(message)"
        case .graphQLError(let message):
            return message
        }
    }
}

public struct GitHubSyncPayload: Sendable {
    public let viewerLogin: String
    public let totalFollowersReported: Int
    public let workItems: [GitHubWorkItem]
    public let failedWorkflows: [GitHubWorkflowFailure]
    public let checkedWorkflowRepoCount: Int
    public let repoStars: [String: Int]?
    public let repoURLs: [String: String]
    public let followers: [GitHubFollower]?
}

public final class GitHubService: @unchecked Sendable {
    private static let graphQLEndpoint = URL(string: "https://api.github.com/graphql")!
    private static let maxRepoPages = 6       // Up to 600 repositories
    private static let maxFollowerPages = 10  // Up to 1,000 followers
    private static let workflowRepoWindow = 20

    private let session: URLSession

    public init(session: URLSession? = nil) {
        if let session {
            self.session = session
        } else {
            let cfg = URLSessionConfiguration.ephemeral
            cfg.timeoutIntervalForRequest = 20
            cfg.timeoutIntervalForResource = 45
            cfg.requestCachePolicy = .reloadIgnoringLocalCacheData
            self.session = URLSession(configuration: cfg)
        }
    }

    public func syncAll(
        token: String,
        includeFailedWorkflows: Bool,
        includeSocialDiff: Bool
    ) async throws -> GitHubSyncPayload {
        // 1. Fetch authenticated viewer login & follower count (tiny single query)
        let viewer = try await fetchViewer(token: token)

        // 2. Fetch open issues and PRs across ALL repos in 1 GraphQL search request
        let workItems = try await fetchOpenWorkItems(token: token, login: viewer.login)

        // 3. Optionally check failing workflows across the 20 most recently pushed repos (1 GraphQL request)
        var failedWorkflows: [GitHubWorkflowFailure] = []
        if includeFailedWorkflows {
            failedWorkflows = try await fetchRecentFailedWorkflows(token: token, limit: Self.workflowRepoWindow)
        }

        // 4. Optionally paginate owned repo star counts & followers
        var repoStars: [String: Int]? = nil
        var repoURLs: [String: String] = [:]
        var followers: [GitHubFollower]? = nil

        if includeSocialDiff {
            let starResult = try await fetchOwnedRepoStars(token: token)
            repoStars = starResult.stars
            repoURLs = starResult.urls
            followers = try await fetchFollowers(token: token)
        }

        return GitHubSyncPayload(
            viewerLogin: viewer.login,
            totalFollowersReported: viewer.followerCount,
            workItems: workItems,
            failedWorkflows: failedWorkflows,
            checkedWorkflowRepoCount: Self.workflowRepoWindow,
            repoStars: repoStars,
            repoURLs: repoURLs,
            followers: followers
        )
    }

    // MARK: - GraphQL Queries

    private func fetchViewer(token: String) async throws -> (login: String, followerCount: Int) {
        let query = """
        query {
          viewer {
            login
            followers { totalCount }
          }
        }
        """
        let data = try await executeGraphQL(token: token, query: query, variables: [:])
        guard let viewer = data["viewer"] as? [String: Any],
              let login = viewer["login"] as? String else {
            throw GitHubServiceError.invalidResponse
        }
        let followerCount = (viewer["followers"] as? [String: Any])?["totalCount"] as? Int ?? 0
        return (login, followerCount)
    }

    private func fetchOpenWorkItems(token: String, login: String) async throws -> [GitHubWorkItem] {
        let query = """
        query($issueQuery: String!, $prQuery: String!) {
          issues: search(query: $issueQuery, type: ISSUE, first: 50) {
            nodes {
              ... on Issue {
                id
                number
                title
                url
                createdAt
                updatedAt
                author { login }
                repository { nameWithOwner }
                comments(last: 1) {
                  totalCount
                  nodes {
                    author { login }
                    bodyText
                    createdAt
                    updatedAt
                  }
                }
                labels(first: 3) { nodes { name } }
              }
            }
          }
          prs: search(query: $prQuery, type: ISSUE, first: 50) {
            nodes {
              ... on PullRequest {
                id
                number
                title
                url
                isDraft
                createdAt
                updatedAt
                author { login }
                repository { nameWithOwner }
                comments(last: 1) {
                  totalCount
                  nodes {
                    author { login }
                    bodyText
                    createdAt
                    updatedAt
                  }
                }
                reviews(last: 1) {
                  nodes {
                    author { login }
                    state
                    bodyText
                    submittedAt
                  }
                }
                commits(last: 1) {
                  nodes {
                    commit {
                      messageHeadline
                      committedDate
                      author {
                        user { login }
                        name
                      }
                    }
                  }
                }
                labels(first: 3) { nodes { name } }
              }
            }
          }
        }
        """
        let vars: [String: Any] = [
            "issueQuery": "user:\(login) is:issue is:open sort:updated-desc",
            "prQuery": "user:\(login) is:pr is:open sort:updated-desc"
        ]
        let data = try await executeGraphQL(token: token, query: query, variables: vars)
        return Self.parseWorkItems(from: data)
    }

    private func fetchRecentFailedWorkflows(token: String, limit: Int) async throws -> [GitHubWorkflowFailure] {
        let query = """
        query($limit: Int!) {
          viewer {
            repositories(first: $limit, ownerAffiliations: OWNER, isArchived: false, orderBy: {field: PUSHED_AT, direction: DESC}) {
              nodes {
                nameWithOwner
                url
                defaultBranchRef {
                  target {
                    ... on Commit {
                      statusCheckRollup {
                        state
                        contexts(first: 10) {
                          nodes {
                            ... on CheckRun {
                              databaseId
                              name
                              conclusion
                              detailsUrl
                              completedAt
                            }
                            ... on StatusContext {
                              context
                              state
                              targetUrl
                              createdAt
                            }
                          }
                        }
                      }
                    }
                  }
                }
              }
            }
          }
        }
        """
        let data = try await executeGraphQL(token: token, query: query, variables: ["limit": limit])
        return Self.parseFailedWorkflows(from: data)
    }

    private func fetchOwnedRepoStars(token: String) async throws -> (stars: [String: Int], urls: [String: String]) {
        let query = """
        query($cursor: String) {
          viewer {
            repositories(first: 100, after: $cursor, ownerAffiliations: OWNER, orderBy: {field: UPDATED_AT, direction: DESC}) {
              pageInfo { hasNextPage endCursor }
              nodes {
                nameWithOwner
                url
                stargazerCount
              }
            }
          }
        }
        """

        var stars: [String: Int] = [:]
        var urls: [String: String] = [:]
        var cursor: String? = nil

        for _ in 0..<Self.maxRepoPages {
            var vars: [String: Any] = [:]
            if let cursor { vars["cursor"] = cursor }
            let data = try await executeGraphQL(token: token, query: query, variables: vars)
            guard let viewer = data["viewer"] as? [String: Any],
                  let repos = viewer["repositories"] as? [String: Any],
                  let nodes = repos["nodes"] as? [[String: Any]] else {
                break
            }

            for node in nodes {
                guard let name = node["nameWithOwner"] as? String else { continue }
                let count = node["stargazerCount"] as? Int ?? 0
                stars[name] = count
                if let url = node["url"] as? String {
                    urls[name] = url
                }
            }

            let pageInfo = repos["pageInfo"] as? [String: Any]
            let hasNext = pageInfo?["hasNextPage"] as? Bool ?? false
            let nextCursor = pageInfo?["endCursor"] as? String
            if !hasNext || nextCursor == nil { break }
            cursor = nextCursor
        }

        return (stars, urls)
    }

    private func fetchFollowers(token: String) async throws -> [GitHubFollower] {
        let query = """
        query($cursor: String) {
          viewer {
            followers(first: 100, after: $cursor) {
              pageInfo { hasNextPage endCursor }
              nodes {
                login
                name
                url
              }
            }
          }
        }
        """

        var list: [GitHubFollower] = []
        var cursor: String? = nil

        for _ in 0..<Self.maxFollowerPages {
            var vars: [String: Any] = [:]
            if let cursor { vars["cursor"] = cursor }
            let data = try await executeGraphQL(token: token, query: query, variables: vars)
            guard let viewer = data["viewer"] as? [String: Any],
                  let followers = viewer["followers"] as? [String: Any],
                  let nodes = followers["nodes"] as? [[String: Any]] else {
                break
            }

            for node in nodes {
                guard let login = node["login"] as? String else { continue }
                let name = node["name"] as? String
                let url = node["url"] as? String
                list.append(GitHubFollower(login: login, name: name, urlString: url))
            }

            let pageInfo = followers["pageInfo"] as? [String: Any]
            let hasNext = pageInfo?["hasNextPage"] as? Bool ?? false
            let nextCursor = pageInfo?["endCursor"] as? String
            if !hasNext || nextCursor == nil { break }
            cursor = nextCursor
        }

        return list
    }

    // MARK: - Transport

    private func executeGraphQL(token: String, query: String, variables: [String: Any]) async throws -> [String: Any] {
        var req = URLRequest(url: Self.graphQLEndpoint)
        req.httpMethod = "POST"
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("Nook-macOS/1.0", forHTTPHeaderField: "User-Agent")

        let body: [String: Any] = [
            "query": query,
            "variables": variables
        ]
        req.httpBody = try JSONSerialization.data(withJSONObject: body)

        let (rawData, response) = try await session.data(for: req)
        guard let http = response as? HTTPURLResponse else {
            throw GitHubServiceError.invalidResponse
        }

        let jsonObj = (try? JSONSerialization.jsonObject(with: rawData)) as? [String: Any]
        guard (200..<300).contains(http.statusCode) else {
            let msg = (jsonObj?["message"] as? String) ?? HTTPURLResponse.localizedString(forStatusCode: http.statusCode)
            throw GitHubServiceError.httpError(statusCode: http.statusCode, message: msg)
        }

        if let errors = jsonObj?["errors"] as? [[String: Any]], let firstMsg = errors.first?["message"] as? String {
            // Only fail if no usable `data` came back alongside partial errors.
            if jsonObj?["data"] == nil {
                throw GitHubServiceError.graphQLError(message: firstMsg)
            }
        }

        guard let data = jsonObj?["data"] as? [String: Any] else {
            throw GitHubServiceError.invalidResponse
        }
        return data
    }

    // MARK: - Pure Static Parsers (Unit-Testable Offline)

    public static func parseWorkItems(from data: [String: Any]) -> [GitHubWorkItem] {
        var items: [GitHubWorkItem] = []

        if let issueNodes = (data["issues"] as? [String: Any])?["nodes"] as? [[String: Any]] {
            for node in issueNodes {
                if let item = parseWorkItemNode(node, kind: .issue) {
                    items.append(item)
                }
            }
        }

        if let prNodes = (data["prs"] as? [String: Any])?["nodes"] as? [[String: Any]] {
            for node in prNodes {
                if let item = parseWorkItemNode(node, kind: .pullRequest) {
                    items.append(item)
                }
            }
        }

        items.sort { $0.updatedAt > $1.updatedAt }
        return items
    }

    private static func parseWorkItemNode(_ node: [String: Any], kind: GitHubWorkItemKind) -> GitHubWorkItem? {
        guard let id = node["id"] as? String,
              let number = node["number"] as? Int,
              let title = node["title"] as? String,
              let url = node["url"] as? String,
              let repo = (node["repository"] as? [String: Any])?["nameWithOwner"] as? String else {
            return nil
        }
        let author = (node["author"] as? [String: Any])?["login"] as? String ?? "ghost"
        let updatedAt = parseISO8601(node["updatedAt"] as? String) ?? Date()
        let createdAt = parseISO8601(node["createdAt"] as? String) ?? updatedAt
        let commentsObj = node["comments"] as? [String: Any]
        let comments = commentsObj?["totalCount"] as? Int ?? 0
        let isDraft = node["isDraft"] as? Bool ?? false
        let labelNodes = (node["labels"] as? [String: Any])?["nodes"] as? [[String: Any]] ?? []
        let labels = labelNodes.compactMap { $0["name"] as? String }
        let lastActivity = parseLastActivity(
            node: node,
            commentsObj: commentsObj,
            kind: kind,
            authorLogin: author,
            createdAt: createdAt,
            updatedAt: updatedAt
        )

        return GitHubWorkItem(
            id: id,
            kind: kind,
            repoFullName: repo,
            number: number,
            title: title,
            authorLogin: author,
            urlString: url,
            updatedAt: updatedAt,
            createdAt: createdAt,
            commentCount: comments,
            isDraft: isDraft,
            labels: labels,
            lastActivity: lastActivity
        )
    }

    private static func parseLastActivity(
        node: [String: Any],
        commentsObj: [String: Any]?,
        kind: GitHubWorkItemKind,
        authorLogin: String,
        createdAt: Date,
        updatedAt: Date
    ) -> GitHubWorkItemActivity {
        var candidates: [GitHubWorkItemActivity] = []

        if let commentNodes = commentsObj?["nodes"] as? [[String: Any]],
           let latest = commentNodes.last {
            let actor = (latest["author"] as? [String: Any])?["login"] as? String ?? "ghost"
            let date = parseISO8601(latest["updatedAt"] as? String)
                ?? parseISO8601(latest["createdAt"] as? String)
                ?? updatedAt
            let excerpt = cleanExcerpt(latest["bodyText"] as? String)
            candidates.append(
                GitHubWorkItemActivity(kind: .commented, actorLogin: actor, excerpt: excerpt, date: date)
            )
        }

        if kind == .pullRequest {
            if let reviewNodes = (node["reviews"] as? [String: Any])?["nodes"] as? [[String: Any]],
               let latest = reviewNodes.last {
                let actor = (latest["author"] as? [String: Any])?["login"] as? String ?? "ghost"
                let state = (latest["state"] as? String)?.uppercased() ?? ""
                let activityKind: GitHubWorkItemActivityKind
                switch state {
                case "APPROVED": activityKind = .approved
                case "CHANGES_REQUESTED": activityKind = .changesRequested
                default: activityKind = .reviewed
                }
                let date = parseISO8601(latest["submittedAt"] as? String) ?? updatedAt
                let excerpt = cleanExcerpt(latest["bodyText"] as? String)
                candidates.append(
                    GitHubWorkItemActivity(kind: activityKind, actorLogin: actor, excerpt: excerpt, date: date)
                )
            }

            if let commitNodes = (node["commits"] as? [String: Any])?["nodes"] as? [[String: Any]],
               let latestCommit = commitNodes.last?["commit"] as? [String: Any],
               let committedDate = parseISO8601(latestCommit["committedDate"] as? String),
               committedDate > createdAt.addingTimeInterval(30) {
                let commitAuthor = latestCommit["author"] as? [String: Any]
                let userLogin = (commitAuthor?["user"] as? [String: Any])?["login"] as? String
                let rawName = commitAuthor?["name"] as? String
                let actor = userLogin ?? rawName ?? authorLogin
                let excerpt = cleanExcerpt(latestCommit["messageHeadline"] as? String)
                candidates.append(
                    GitHubWorkItemActivity(kind: .pushed, actorLogin: actor, excerpt: excerpt, date: committedDate)
                )
            }
        }

        if let newest = candidates.max(by: { $0.date < $1.date }) {
            return newest
        }

        if updatedAt.timeIntervalSince(createdAt) > 120 {
            return GitHubWorkItemActivity(kind: .updated, actorLogin: authorLogin, excerpt: nil, date: updatedAt)
        }

        return GitHubWorkItemActivity(kind: .opened, actorLogin: authorLogin, excerpt: nil, date: createdAt)
    }

    private static func cleanExcerpt(_ raw: String?) -> String? {
        guard let raw else { return nil }
        let collapsed = raw
            .components(separatedBy: .whitespacesAndNewlines)
            .filter { !$0.isEmpty }
            .joined(separator: " ")
        guard !collapsed.isEmpty else { return nil }
        let limit = 92
        if collapsed.count <= limit {
            return collapsed
        }
        let idx = collapsed.index(collapsed.startIndex, offsetBy: limit - 1)
        return String(collapsed[..<idx]).trimmingCharacters(in: .whitespaces) + "..."
    }

    public static func parseFailedWorkflows(from data: [String: Any]) -> [GitHubWorkflowFailure] {
        guard let viewer = data["viewer"] as? [String: Any],
              let repos = viewer["repositories"] as? [String: Any],
              let nodes = repos["nodes"] as? [[String: Any]] else {
            return []
        }

        let failingConclusions: Set<String> = ["FAILURE", "TIMED_OUT", "ACTION_REQUIRED", "STARTUP_FAILURE", "ERROR"]
        var failures: [GitHubWorkflowFailure] = []

        for repoNode in nodes {
            guard let repoName = repoNode["nameWithOwner"] as? String else { continue }
            let repoURL = repoNode["url"] as? String ?? "https://github.com/\(repoName)"
            guard let branch = repoNode["defaultBranchRef"] as? [String: Any],
                  let target = branch["target"] as? [String: Any],
                  let rollup = target["statusCheckRollup"] as? [String: Any],
                  let contexts = rollup["contexts"] as? [String: Any],
                  let contextNodes = contexts["nodes"] as? [[String: Any]] else {
                continue
            }

            for ctx in contextNodes {
                if let name = ctx["name"] as? String,
                   let conclusion = (ctx["conclusion"] as? String)?.uppercased(),
                   failingConclusions.contains(conclusion) {
                    let detailsURL = (ctx["detailsUrl"] as? String) ?? "\(repoURL)/actions"
                    let dbID = ctx["databaseId"] as? Int ?? 0
                    let completed = parseISO8601(ctx["completedAt"] as? String)
                    failures.append(
                        GitHubWorkflowFailure(
                            id: "\(repoName)#\(name)#\(dbID)",
                            repoFullName: repoName,
                            checkName: name,
                            conclusion: conclusion,
                            detailsURLString: detailsURL,
                            completedAt: completed
                        )
                    )
                } else if let contextName = ctx["context"] as? String,
                          let state = (ctx["state"] as? String)?.uppercased(),
                          failingConclusions.contains(state) {
                    let detailsURL = (ctx["targetUrl"] as? String) ?? "\(repoURL)/actions"
                    let completed = parseISO8601(ctx["createdAt"] as? String)
                    failures.append(
                        GitHubWorkflowFailure(
                            id: "\(repoName)#ctx#\(contextName)",
                            repoFullName: repoName,
                            checkName: contextName,
                            conclusion: state,
                            detailsURLString: detailsURL,
                            completedAt: completed
                        )
                    )
                }
            }
        }

        failures.sort { ($0.completedAt ?? .distantPast) > ($1.completedAt ?? .distantPast) }
        return failures
    }

    private static func parseISO8601(_ str: String?) -> Date? {
        guard let str else { return nil }
        let fmt = ISO8601DateFormatter()
        fmt.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = fmt.date(from: str) { return date }
        fmt.formatOptions = [.withInternetDateTime]
        return fmt.date(from: str)
    }
}
