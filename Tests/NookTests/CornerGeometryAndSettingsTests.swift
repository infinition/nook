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

    func testSettingsStoreRoundTrip() {
        let suite = "com.infinition.Nook.tests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }

        let store = SettingsStore(defaults: defaults, storageKey: "settings")
        let custom = NookSettings(
            cornerTriggerEnabled: false,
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
