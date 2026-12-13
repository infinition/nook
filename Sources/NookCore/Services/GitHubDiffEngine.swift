import Foundation

public struct GitHubDiffOutput: Equatable, Sendable {
    public let updatedSnapshot: GitHubBaselineSnapshot
    public let unreadWorkItemIDs: Set<String>
    public let hasEstablishedBaseline: Bool
}

public enum GitHubDiffEngine {
    /// Applies fresh GitHub sync data against the persisted baseline snapshot to compute:
    /// - unread issues and pull requests
    /// - incremental star gains grouped by repository
    /// - newly gained followers and unfollowers
    public static func reconcile(
        previous: GitHubBaselineSnapshot?,
        viewerLogin: String,
        workItems: [GitHubWorkItem],
        currentRepoStars: [String: Int]?,
        repoURLs: [String: String],
        currentFollowers: [GitHubFollower]?,
        now: Date = Date()
    ) -> GitHubDiffOutput {
        let isSameAccount = previous != nil && previous?.viewerLogin.lowercased() == viewerLogin.lowercased()
        var snapshot = isSameAccount ? previous! : GitHubBaselineSnapshot(viewerLogin: viewerLogin, updatedAt: now)
        let hadSocialBaseline = isSameAccount && (!snapshot.repoStars.isEmpty || !snapshot.followers.isEmpty)

        // 1. Unread work items (new or updated by someone else since last seen/read)
        var unread: Set<String> = []
        let viewerLower = viewerLogin.lowercased()
        func isViewerOwnLatestActivity(_ item: GitHubWorkItem) -> Bool {
            guard !viewerLower.isEmpty, let activity = item.lastActivity else { return false }
            let sameActor = activity.actorLogin.lowercased() == viewerLower
            let coversLatest = abs(item.updatedAt.timeIntervalSince(activity.date)) <= 120
            return sameActor && coversLatest
        }

        if isSameAccount {
            for item in workItems {
                let seenDate = snapshot.seenWorkItemDates[item.id] ?? snapshot.lastReadAt
                if isViewerOwnLatestActivity(item) {
                    snapshot.seenWorkItemDates[item.id] = max(seenDate, item.updatedAt)
                    continue
                }
                if item.updatedAt > seenDate.addingTimeInterval(1.0) {
                    unread.insert(item.id)
                }
            }
        } else {
            // First sync: highlight items updated in the last 72 hours as unread without flooding old items.
            let recentCutoff = now.addingTimeInterval(-72 * 3600)
            for item in workItems {
                if isViewerOwnLatestActivity(item) {
                    snapshot.seenWorkItemDates[item.id] = item.updatedAt
                } else if item.updatedAt >= recentCutoff {
                    unread.insert(item.id)
                } else {
                    snapshot.seenWorkItemDates[item.id] = item.updatedAt
                }
            }
            snapshot.lastReadAt = recentCutoff
        }

        // 2. Stars diff by repository
        if let currentRepoStars {
            if hadSocialBaseline {
                var mergedByRepo: [String: GitHubStarDelta] = Dictionary(
                    uniqueKeysWithValues: snapshot.pendingStarDeltas.map { ($0.repoFullName, $0) }
                )

                for (repo, newCount) in currentRepoStars {
                    let oldCount = snapshot.repoStars[repo] ?? 0
                    let diff = newCount - oldCount
                    if diff > 0 {
                        let existingDelta = mergedByRepo[repo]?.delta ?? 0
                        let url = repoURLs[repo] ?? "https://github.com/\(repo)"
                        mergedByRepo[repo] = GitHubStarDelta(
                            repoFullName: repo,
                            delta: existingDelta + diff,
                            totalStars: newCount,
                            urlString: url,
                            detectedAt: now
                        )
                    } else if let existing = mergedByRepo[repo] {
                        // Refresh total count even if no additional star arrived this cycle.
                        mergedByRepo[repo] = GitHubStarDelta(
                            repoFullName: existing.repoFullName,
                            delta: existing.delta,
                            totalStars: newCount,
                            urlString: existing.urlString,
                            detectedAt: existing.detectedAt
                        )
                    }
                }

                snapshot.pendingStarDeltas = mergedByRepo.values.sorted { lhs, rhs in
                    if lhs.delta != rhs.delta { return lhs.delta > rhs.delta }
                    return lhs.totalStars > rhs.totalStars
                }
            }
            snapshot.repoStars = currentRepoStars
        }

        // 3. Followers gained & lost (unfollowers)
        if let currentFollowers {
            if hadSocialBaseline {
                let prevMap = Dictionary(uniqueKeysWithValues: snapshot.followers.map { ($0.id, $0) })
                let currMap = Dictionary(uniqueKeysWithValues: currentFollowers.map { ($0.id, $0) })

                let newlyGained = currentFollowers.filter { prevMap[$0.id] == nil }
                let newlyLost = snapshot.followers.filter { currMap[$0.id] == nil }

                var gainedByID = Dictionary(uniqueKeysWithValues: snapshot.pendingGainedFollowers.map { ($0.id, $0) })
                var lostByID = Dictionary(uniqueKeysWithValues: snapshot.pendingLostFollowers.map { ($0.id, $0) })

                for follower in newlyGained {
                    gainedByID[follower.id] = follower
                    lostByID.removeValue(forKey: follower.id)
                }
                for follower in newlyLost {
                    lostByID[follower.id] = follower
                    gainedByID.removeValue(forKey: follower.id)
                }

                snapshot.pendingGainedFollowers = gainedByID.values.sorted {
                    $0.login.localizedCaseInsensitiveCompare($1.login) == .orderedAscending
                }
                snapshot.pendingLostFollowers = lostByID.values.sorted {
                    $0.login.localizedCaseInsensitiveCompare($1.login) == .orderedAscending
                }
            }
            snapshot.followers = currentFollowers
        }

        snapshot.viewerLogin = viewerLogin
        snapshot.updatedAt = now

        let nowHasBaseline = hadSocialBaseline || (currentRepoStars != nil || currentFollowers != nil)
        return GitHubDiffOutput(
            updatedSnapshot: snapshot,
            unreadWorkItemIDs: unread,
            hasEstablishedBaseline: hadSocialBaseline || !isSameAccount && nowHasBaseline == false ? hadSocialBaseline : true
        )
    }

    public static func markAllRead(
        snapshot: GitHubBaselineSnapshot,
        workItems: [GitHubWorkItem],
        now: Date = Date()
    ) -> GitHubBaselineSnapshot {
        var next = snapshot
        next.lastReadAt = now
        for item in workItems {
            next.seenWorkItemDates[item.id] = max(item.updatedAt, now)
        }
        next.pendingStarDeltas = []
        next.pendingGainedFollowers = []
        next.pendingLostFollowers = []
        next.updatedAt = now
        return next
    }

    public static func markInboxRead(
        snapshot: GitHubBaselineSnapshot,
        workItems: [GitHubWorkItem],
        now: Date = Date()
    ) -> GitHubBaselineSnapshot {
        var next = snapshot
        next.lastReadAt = max(next.lastReadAt, now)
        for item in workItems {
            next.seenWorkItemDates[item.id] = max(item.updatedAt, now)
        }
        next.updatedAt = now
        return next
    }

    public static func markWorkItemsRead(
        snapshot: GitHubBaselineSnapshot,
        items: [GitHubWorkItem],
        now: Date = Date()
    ) -> GitHubBaselineSnapshot {
        var next = snapshot
        for item in items {
            next.seenWorkItemDates[item.id] = max(item.updatedAt, now)
        }
        next.updatedAt = now
        return next
    }

    public static func markWorkItemRead(
        snapshot: GitHubBaselineSnapshot,
        item: GitHubWorkItem,
        now: Date = Date()
    ) -> GitHubBaselineSnapshot {
        var next = snapshot
        next.seenWorkItemDates[item.id] = max(item.updatedAt, now)
        return next
    }
}
