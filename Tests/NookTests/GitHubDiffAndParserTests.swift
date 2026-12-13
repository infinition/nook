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

    func testActivityParsingAndSelfReplyUnreadHandling() {
        let workData: [String: Any] = [
            "issues": [
                "nodes": [
                    [
                        "id": "ISS_COMMENT",
                        "number": 15,
                        "title": "Linux AppImage does not launch",
                        "url": "https://github.com/dev/capybara/issues/15",
                        "createdAt": "2026-12-13T21:00:00Z",
                        "updatedAt": "2026-12-13T21:45:00Z",
                        "author": ["login": "HazyHills"],
                        "repository": ["nameWithOwner": "dev/capybara"],
                        "comments": [
                            "totalCount": 1,
                            "nodes": [
                                [
                                    "author": ["login": "dev"],
                                    "bodyText": "Fixed in v0.2.7,\nplease test!",
                                    "createdAt": "2026-12-13T21:45:00Z",
                                    "updatedAt": "2026-12-13T21:45:00Z"
                                ]
                            ]
                        ],
                        "labels": ["nodes": []]
                    ]
                ]
            ],
            "prs": [
                "nodes": [
                    [
                        "id": "PR_PUSH",
                        "number": 14,
                        "title": "SysTick reload",
                        "url": "https://github.com/dev/capybara/pull/14",
                        "isDraft": false,
                        "createdAt": "2026-12-13T18:00:00Z",
                        "updatedAt": "2026-12-13T20:10:00Z",
                        "author": ["login": "Jess-Doit"],
                        "repository": ["nameWithOwner": "dev/capybara"],
                        "comments": ["totalCount": 0, "nodes": []],
                        "reviews": ["nodes": []],
                        "commits": [
                            "nodes": [
                                [
                                    "commit": [
                                        "messageHeadline": "fix: model the SysTick reload",
                                        "committedDate": "2026-12-13T20:10:00Z",
                                        "author": ["user": ["login": "Jess-Doit"], "name": "Jess"]
                                    ]
                                ]
                            ]
                        ],
                        "labels": ["nodes": []]
                    ],
                    [
                        "id": "PR_APPROVED",
                        "number": 16,
                        "title": "Docs polish",
                        "url": "https://github.com/dev/capybara/pull/16",
                        "isDraft": false,
                        "createdAt": "2026-12-13T19:00:00Z",
                        "updatedAt": "2026-12-13T19:30:00Z",
                        "author": ["login": "alex"],
                        "repository": ["nameWithOwner": "dev/capybara"],
                        "comments": ["totalCount": 0, "nodes": []],
                        "reviews": [
                            "nodes": [
                                [
                                    "author": ["login": "claire"],
                                    "state": "APPROVED",
                                    "bodyText": "Looks clean",
                                    "submittedAt": "2026-12-13T19:30:00Z"
                                ]
                            ]
                        ],
                        "commits": ["nodes": []],
                        "labels": ["nodes": []]
                    ]
                ]
            ]
        ]

        let items = GitHubService.parseWorkItems(from: workData)
        let byID = Dictionary(uniqueKeysWithValues: items.map { ($0.id, $0) })

        XCTAssertEqual(byID["ISS_COMMENT"]?.lastActivity?.kind, .commented)
        XCTAssertEqual(byID["ISS_COMMENT"]?.lastActivity?.actorLogin, "dev")
        XCTAssertEqual(byID["ISS_COMMENT"]?.lastActivity?.excerpt, "Fixed in v0.2.7, please test!")

        XCTAssertEqual(byID["PR_PUSH"]?.lastActivity?.kind, .pushed)
        XCTAssertEqual(byID["PR_PUSH"]?.lastActivity?.actorLogin, "Jess-Doit")
        XCTAssertEqual(byID["PR_PUSH"]?.lastActivity?.excerpt, "fix: model the SysTick reload")

        XCTAssertEqual(byID["PR_APPROVED"]?.lastActivity?.kind, .approved)
        XCTAssertEqual(byID["PR_APPROVED"]?.lastActivity?.actorLogin, "claire")
        XCTAssertEqual(byID["PR_APPROVED"]?.lastActivity?.excerpt, "Looks clean")

        let now = Date(timeIntervalSince1970: 1_797_200_000)
        let out = GitHubDiffEngine.reconcile(
            previous: GitHubBaselineSnapshot(viewerLogin: "dev", lastReadAt: Date(timeIntervalSince1970: 0)),
            viewerLogin: "dev",
            workItems: items,
            currentRepoStars: ["dev/capybara": 12],
            repoURLs: [:],
            currentFollowers: nil,
            now: now
        )
        XCTAssertFalse(out.unreadWorkItemIDs.contains("ISS_COMMENT"))
        XCTAssertTrue(out.unreadWorkItemIDs.contains("PR_PUSH"))
        XCTAssertTrue(out.unreadWorkItemIDs.contains("PR_APPROVED"))

        var snapWithStars = out.updatedSnapshot
        snapWithStars.pendingStarDeltas = [
            GitHubStarDelta(repoFullName: "dev/capybara", delta: 3, totalStars: 15, urlString: "https://github.com/dev/capybara")
        ]
        let inboxCleared = GitHubDiffEngine.markInboxRead(snapshot: snapWithStars, workItems: items, now: now)
        XCTAssertEqual(inboxCleared.pendingStarDeltas.count, 1)

        let afterClear = GitHubDiffEngine.reconcile(
            previous: inboxCleared,
            viewerLogin: "dev",
            workItems: items,
            currentRepoStars: nil,
            repoURLs: [:],
            currentFollowers: nil,
            now: now.addingTimeInterval(60)
        )
        XCTAssertTrue(afterClear.unreadWorkItemIDs.isEmpty)
    }

    func testRepoIconExtractionSkipsBadgesAndFindsHeaderIcon() {
        let htmlReadme = """
        <div align="center">
        [![License](https://img.shields.io/badge/License-MIT-green.svg)](LICENSE)
        <img src=".github/capybara.png" alt="Capybara" width="160">
        </div>
        """
        XCTAssertEqual(RepoIconService.extractPrimaryImageRef(fromReadme: htmlReadme), ".github/capybara.png")

        let mdReadme = """
        ![CI](https://github.com/dev/app/actions/workflows/ci.yml/badge.svg)
        ![Logo](./assets/icon.png?raw=true)
        """
        let extracted = RepoIconService.extractPrimaryImageRef(fromReadme: mdReadme)
        XCTAssertEqual(extracted, "./assets/icon.png?raw=true")
        XCTAssertEqual(RepoIconService.cleanRelativeRepoPath(extracted ?? ""), "assets/icon.png")

        let badgesOnly = """
        ![Stars](https://img.shields.io/github/stars/dev/app)
        ![Logo](docs/logo.svg)
        """
        XCTAssertNil(RepoIconService.extractPrimaryImageRef(fromReadme: badgesOnly))
    }
}
