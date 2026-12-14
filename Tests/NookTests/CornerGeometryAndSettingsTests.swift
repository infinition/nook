import XCTest
@testable import NookCore

final class CornerGeometryAndSettingsTests: XCTestCase {
    func testProgressivePeekCurve() {
        let screen = CGRect(x: 0, y: 0, width: 1800, height: 1169)

        // Far from bottom-right corner -> 0.0
        XCTAssertEqual(CornerGeometry.peekProgress(cursor: CGPoint(x: 900, y: 500), screenFrame: screen), 0.0)

        // Deep inside bottom-right corner -> 1.0
        XCTAssertEqual(CornerGeometry.peekProgress(cursor: CGPoint(x: 1800, y: 0), screenFrame: screen), 1.0)

        // Monotonic increase as cursor pushes closer to bottom-right
        let mid = CornerGeometry.peekProgress(cursor: CGPoint(x: 1765, y: 35), screenFrame: screen)
        let close = CornerGeometry.peekProgress(cursor: CGPoint(x: 1792, y: 8), screenFrame: screen)
        XCTAssertGreaterThan(mid, 0.0)
        XCTAssertGreaterThan(close, mid)
        XCTAssertLessThanOrEqual(close, 1.0)
    }

    func testDrawerFrameClampedInsideSmallVisibleScreen() {
        let smallVisible = CGRect(x: 0, y: 60, width: 1024, height: 500)
        let frame = CornerGeometry.drawerExpandedFrame(visibleFrame: smallVisible)
        XCTAssertLessThanOrEqual(frame.maxX, smallVisible.maxX)
        XCTAssertGreaterThanOrEqual(frame.minY, smallVisible.minY)
        XCTAssertLessThanOrEqual(frame.height, smallVisible.height)
    }

    func testAllFourCornersGeometry() {
        let screen = CGRect(x: 0, y: 0, width: 1800, height: 1169)
        let visible = CGRect(x: 0, y: 60, width: 1800, height: 1072) // menu bar at top, dock at bottom

        let expectations: [(TriggerCorner, CGPoint)] = [
            (.bottomRight, CGPoint(x: screen.maxX, y: screen.minY)),
            (.bottomLeft, CGPoint(x: screen.minX, y: screen.minY)),
            (.topRight, CGPoint(x: screen.maxX, y: screen.maxY)),
            (.topLeft, CGPoint(x: screen.minX, y: screen.maxY))
        ]

        for (corner, anchor) in expectations {
            // Sensor hitbox touches the expected corner
            let sensor = CornerGeometry.sensorFrame(screenFrame: screen, corner: corner)
            XCTAssertEqual(corner.isLeft ? sensor.minX : sensor.maxX, anchor.x)
            XCTAssertEqual(corner.isTop ? sensor.maxY : sensor.minY, anchor.y)

            // Peek progress reaches 1.0 at the corner anchor and 0.0 at screen center
            XCTAssertEqual(CornerGeometry.peekProgress(cursor: anchor, screenFrame: screen, corner: corner), 1.0)
            XCTAssertEqual(CornerGeometry.peekProgress(cursor: CGPoint(x: 900, y: 580), screenFrame: screen, corner: corner), 0.0)

            // Peek card at progress 1.0 sits inside screen bounds
            let peekFull = CornerGeometry.peekPanelFrame(progress: 1.0, screenFrame: screen, corner: corner)
            XCTAssertTrue(screen.contains(peekFull))

            // Ambient badge sits inside visible frame for top corners (below menu bar)
            let badge = CornerGeometry.ambientBadgeFrame(screenFrame: screen, visibleFrame: visible, corner: corner)
            if corner.isTop {
                XCTAssertLessThanOrEqual(badge.maxY, visible.maxY)
            } else {
                XCTAssertGreaterThanOrEqual(badge.minY, screen.minY)
            }

            // Expanded drawer stays inside visible frame and anchors to the chosen corner
            let expanded = CornerGeometry.drawerExpandedFrame(visibleFrame: visible, corner: corner)
            XCTAssertTrue(visible.contains(expanded))
            if corner.isLeft {
                XCTAssertEqual(expanded.minX, visible.minX + CornerGeometry.drawerMargin)
            } else {
                XCTAssertEqual(expanded.maxX, visible.maxX - CornerGeometry.drawerMargin)
            }
            if corner.isTop {
                XCTAssertEqual(expanded.maxY, visible.maxY - CornerGeometry.drawerMargin)
            } else {
                XCTAssertEqual(expanded.minY, visible.minY + CornerGeometry.drawerMargin)
            }

            // Collapsed frame offsets toward the active corner
            let collapsed = CornerGeometry.drawerCollapsedFrame(expandedFrame: expanded, corner: corner)
            if corner.isLeft {
                XCTAssertLessThan(collapsed.minX, expanded.minX)
            } else {
                XCTAssertGreaterThan(collapsed.minX, expanded.minX)
            }
            if corner.isTop {
                XCTAssertGreaterThan(collapsed.minY, expanded.minY)
            } else {
                XCTAssertLessThan(collapsed.minY, expanded.minY)
            }
        }
    }

    func testSettingsStoreRoundTrip() {
        let suite = "com.infinition.Nook.tests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }

        let store = SettingsStore(defaults: defaults, storageKey: "settings")
        let custom = NookSettings(
            cornerTriggerEnabled: false,
            triggerCorner: .topLeft,
            showAmbientCornerBadge: false,
            cornerSensitivity: .fast,
            showMenuBarIcon: true,
            refreshIntervalMinutes: 30,
            monitorFailedWorkflows: false,
            trackStarsAndFollowers: true,
            groupInboxByRepo: false,
            launchAtLogin: true,
            language: .fr
        )
        store.save(custom)
        XCTAssertEqual(store.load(), custom)

        // Default trigger corner is bottom-right
        XCTAssertEqual(NookSettings().triggerCorner, .bottomRight)

        // Legacy saved settings without triggerCorner decode cleanly and default to bottomRight
        let legacyJSON = """
        {
            "cornerTriggerEnabled": true,
            "showAmbientCornerBadge": false,
            "cornerSensitivity": "deliberate",
            "showMenuBarIcon": true,
            "refreshIntervalMinutes": 15,
            "monitorFailedWorkflows": true,
            "trackStarsAndFollowers": false,
            "groupInboxByRepo": true,
            "launchAtLogin": false,
            "language": "fr"
        }
        """.data(using: .utf8)!
        defaults.set(legacyJSON, forKey: "settings")
        let migrated = store.load()
        XCTAssertEqual(migrated.triggerCorner, .bottomRight)
        XCTAssertEqual(migrated.cornerSensitivity, .deliberate)
        XCTAssertEqual(migrated.refreshIntervalMinutes, 15)
        XCTAssertEqual(migrated.language, .fr)

        // Invalid interval falls back safely to 60 minutes
        let clamped = NookSettings(refreshIntervalMinutes: 999)
        XCTAssertEqual(clamped.refreshIntervalMinutes, 60)
    }

    @MainActor
    func testInboxRepoFolderCollapseExpandAndPersistence() {
        let suite = "com.infinition.Nook.folders.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }

        let store = SettingsStore(defaults: defaults, storageKey: "settings")
        let coord = NookCoordinator(
            settingsStore: store,
            collapsedReposDefaults: defaults,
            collapsedReposStorageKey: "collapsedRepos",
            isDemoMode: false
        )

        let repos = ["owner/repo-a", "owner/repo-b", "owner/repo-c"]
        XCTAssertFalse(coord.areAllInboxReposCollapsed(repos))
        XCTAssertFalse(coord.isInboxRepoCollapsed("owner/repo-a"))

        // Toggle single folder
        coord.toggleInboxRepoCollapsed("owner/repo-a")
        XCTAssertTrue(coord.isInboxRepoCollapsed("owner/repo-a"))
        XCTAssertFalse(coord.areAllInboxReposCollapsed(repos))

        // Toggle all -> collapses remaining folders
        coord.toggleAllInboxRepos(repos)
        XCTAssertTrue(coord.areAllInboxReposCollapsed(repos))

        // Persistence across fresh coordinator instance
        let reloaded = NookCoordinator(
            settingsStore: store,
            collapsedReposDefaults: defaults,
            collapsedReposStorageKey: "collapsedRepos",
            isDemoMode: false
        )
        XCTAssertTrue(reloaded.areAllInboxReposCollapsed(repos))

        // Toggle all when all collapsed -> expands all
        reloaded.toggleAllInboxRepos(repos)
        XCTAssertFalse(reloaded.areAllInboxReposCollapsed(repos))
        XCTAssertTrue(reloaded.collapsedInboxRepos.isEmpty)
    }
}
