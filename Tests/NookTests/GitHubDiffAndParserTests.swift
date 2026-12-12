import XCTest
@testable import NookCore

final class GitHubDiffAndParserTests: XCTestCase {
    func testFirstSyncEstablishesBaselineWithoutFloodingDeltas() {
        let now = Date()
        let item = GitHubWorkItem(
            id: "i1",
            kind: .issue,
            repoFullName: "dev/alpha",
            number: 1,
            title: "Crash on launch",
            authorLogin: "alice",
            urlString: "https://github.com/dev/alpha/issues/1",
            updatedAt: now.addingTimeInterval(-600),
            createdAt: now.addingTimeInterval(-600)
        )

        let out = GitHubDiffEngine.reconcile(
            previous: nil,
            viewerLogin: "dev",
            workItems: [item],
            currentRepoStars: ["dev/alpha": 100, "dev/beta": 50],
            repoURLs: [:],
            currentFollowers: [GitHubFollower(login: "alice"), GitHubFollower(login: "bob")],
            now: now
        )

        XCTAssertEqual(out.unreadWorkItemIDs, ["i1"])
        XCTAssertTrue(out.updatedSnapshot.pendingStarDeltas.isEmpty)
        XCTAssertTrue(out.updatedSnapshot.pendingGainedFollowers.isEmpty)
        XCTAssertTrue(out.updatedSnapshot.pendingLostFollowers.isEmpty)
        XCTAssertEqual(out.updatedSnapshot.repoStars["dev/alpha"], 100)
    }

    func testSubsequentSyncComputesStarsFollowersAndUnfollowersAccurately() {
        let t0 = Date(timeIntervalSince1970: 1_700_000_000)
        let t1 = t0.addingTimeInterval(3600)

        let baseline = GitHubBaselineSnapshot(
            viewerLogin: "dev",
            repoStars: ["dev/alpha": 100, "dev/beta": 50, "dev/gamma": 10],
            followers: [GitHubFollower(login: "alice"), GitHubFollower(login: "bob")],
            lastReadAt: t0,
            seenWorkItemDates: ["i1": t0],
            updatedAt: t0
        )

        let updatedIssue = GitHubWorkItem(
            id: "i1",
            kind: .issue,
            repoFullName: "dev/alpha",
            number: 1,
            title: "Updated issue",
            authorLogin: "alice",
            urlString: "https://github.com/dev/alpha/issues/1",
            updatedAt: t1,
            createdAt: t0
        )

        let out = GitHubDiffEngine.reconcile(
            previous: baseline,
            viewerLogin: "dev",
            workItems: [updatedIssue],
            currentRepoStars: ["dev/alpha": 104, "dev/beta": 51, "dev/gamma": 9],
            repoURLs: ["dev/alpha": "https://github.com/dev/alpha"],
            currentFollowers: [GitHubFollower(login: "alice"), GitHubFollower(login: "charlie")],
            now: t1
        )

        XCTAssertEqual(out.unreadWorkItemIDs, ["i1"])
        XCTAssertEqual(out.updatedSnapshot.pendingStarDeltas.count, 2)
        XCTAssertEqual(out.updatedSnapshot.pendingStarDeltas.first?.repoFullName, "dev/alpha")
        XCTAssertEqual(out.updatedSnapshot.pendingStarDeltas.first?.delta, 4)
        XCTAssertEqual(out.updatedSnapshot.pendingGainedFollowers.map(\.login), ["charlie"])
        XCTAssertEqual(out.updatedSnapshot.pendingLostFollowers.map(\.login), ["bob"])

        // Mark all read clears unread and pending social events
        let cleared = GitHubDiffEngine.markAllRead(snapshot: out.updatedSnapshot, workItems: [updatedIssue], now: t1)
        XCTAssertTrue(cleared.pendingStarDeltas.isEmpty)
        XCTAssertTrue(cleared.pendingGainedFollowers.isEmpty)
        XCTAssertTrue(cleared.pendingLostFollowers.isEmpty)
    }

    func testOfflineGraphQLParsers() {
        let workData: [String: Any] = [
            "issues": [
                "nodes": [
                    [
                        "id": "ISS_1",
                        "number": 7,
                        "title": "Add French locale",
                        "url": "https://github.com/dev/nook/issues/7",
                        "createdAt": "2026-12-12T10:00:00Z",
                        "updatedAt": "2026-12-12T11:00:00Z",
                        "author": ["login": "marie"],
                        "repository": ["nameWithOwner": "dev/nook"],
                        "comments": ["totalCount": 2],
                        "labels": ["nodes": [["name": "i18n"]]]
                    ]
                ]
            ],
            "prs": [
                "nodes": [
                    [
                        "id": "PR_2",
                        "number": 9,
                        "title": "Fix corner animation",
                        "url": "https://github.com/dev/nook/pull/9",
                        "isDraft": true,
                        "createdAt": "2026-12-12T10:30:00Z",
                        "updatedAt": "2026-12-12T12:00:00Z",
                        "author": ["login": "alex"],
                        "repository": ["nameWithOwner": "dev/nook"],
                        "comments": ["totalCount": 1],
                        "labels": ["nodes": []]
                    ]
                ]
            ]
        ]

        let items = GitHubService.parseWorkItems(from: workData)
        XCTAssertEqual(items.count, 2)
        XCTAssertEqual(items.first?.id, "PR_2")
        XCTAssertTrue(items.first?.isDraft == true)
        XCTAssertEqual(items.last?.kind, .issue)

        let wfData: [String: Any] = [
            "viewer": [
                "repositories": [
                    "nodes": [
                        [
                            "nameWithOwner": "dev/nook",
                            "url": "https://github.com/dev/nook",
                            "defaultBranchRef": [
                                "target": [
                                    "statusCheckRollup": [
                                        "state": "FAILURE",
                                        "contexts": [
                                            "nodes": [
                                                [
                                                    "databaseId": 99,
                                                    "name": "CI / build-and-test",
                                                    "conclusion": "FAILURE",
                                                    "detailsUrl": "https://github.com/dev/nook/actions/runs/99",
                                                    "completedAt": "2026-12-12T12:10:00Z"
                                                ],
                                                [
                                                    "databaseId": 100,
                                                    "name": "Lint",
                                                    "conclusion": "SUCCESS",
                                                    "detailsUrl": "https://github.com/dev/nook/actions/runs/100",
                                                    "completedAt": "2026-12-12T12:10:00Z"
                                                ]
                                            ]
                                        ]
                                    ]
                                ]
                            ]
                        ]
                    ]
                ]
            ]
        ]

        let failures = GitHubService.parseFailedWorkflows(from: wfData)
        XCTAssertEqual(failures.count, 1)
        XCTAssertEqual(failures.first?.repoFullName, "dev/nook")
        XCTAssertEqual(failures.first?.checkName, "CI / build-and-test")
    }
}
