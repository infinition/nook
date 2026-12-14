import Foundation
import AppKit
import Combine
import Darwin
import ServiceManagement

public enum GitHubSubTab: String, CaseIterable, Sendable {
    case inbox
    case activity
    case workflows
}

public enum InboxFilter: String, CaseIterable, Sendable {
    case all
    case unread
    case issues
    case pullRequests
}

public struct NookBanner: Equatable, Sendable {
    public let text: String
    public let isError: Bool

    public init(text: String, isError: Bool = false) {
        self.text = text
        self.isError = isError
    }
}

@MainActor
public final class NookCoordinator: ObservableObject {
    public static let shared = NookCoordinator()

    @Published public var settings: NookSettings
    @Published public var selectedProvider: NookProviderID = .github
    @Published public var selectedGitHubTab: GitHubSubTab = .inbox
    @Published public var inboxFilter: InboxFilter = .all
    @Published public var collapsedInboxRepos: Set<String> = []
    @Published public var isShowingSettings: Bool = false
    @Published public private(set) var isDrawerOpen: Bool = false
    @Published public private(set) var isSyncing: Bool = false
    @Published public private(set) var github: GitHubDashboardState
    @Published public var statusBanner: NookBanner?
    @Published public var authBanner: NookBanner?
    @Published public private(set) var selfFootprintBytes: UInt64 = 0
    @Published public private(set) var repoIcons: [String: NSImage] = [:]

    private let settingsStore: SettingsStore
    private let tokenStore: KeychainTokenStore
    private let snapshotStore: GitHubSnapshotStore
    private let githubService: GitHubService
    private let repoIconService: RepoIconService
    private let powerMonitor: PowerStateMonitor
    private let collapsedReposDefaults: UserDefaults
    private let collapsedReposStorageKey: String
    private let isDemoMode: Bool

    private var persistedSnapshot: GitHubBaselineSnapshot?
    private var syncTimer: DispatchSourceTimer?
    private var cornerController: CornerDrawerController?
    private var menuBarController: NookMenuBarController?
    private var isStarted = false

    public init(
        settingsStore: SettingsStore = SettingsStore(),
        tokenStore: KeychainTokenStore = KeychainTokenStore(),
        snapshotStore: GitHubSnapshotStore = GitHubSnapshotStore(),
        githubService: GitHubService = GitHubService(),
        repoIconService: RepoIconService = RepoIconService(),
        collapsedReposDefaults: UserDefaults = .standard,
        collapsedReposStorageKey: String = "com.infinition.Nook.collapsedRepos.v1",
        isDemoMode: Bool = false
    ) {
        self.settingsStore = settingsStore
        self.tokenStore = tokenStore
        self.snapshotStore = snapshotStore
        self.githubService = githubService
        self.repoIconService = repoIconService
        self.powerMonitor = PowerStateMonitor()
        self.collapsedReposDefaults = collapsedReposDefaults
        self.collapsedReposStorageKey = collapsedReposStorageKey
        self.isDemoMode = isDemoMode

        let loadedSettings = settingsStore.load()
        self.settings = loadedSettings
        if !isDemoMode, let savedCollapsed = collapsedReposDefaults.stringArray(forKey: collapsedReposStorageKey) {
            self.collapsedInboxRepos = Set(savedCollapsed)
        }

        let savedSnapshot = isDemoMode ? nil : snapshotStore.load()
        self.persistedSnapshot = savedSnapshot

        if let savedSnapshot {
            self.github = GitHubDashboardState(
                viewerLogin: savedSnapshot.viewerLogin,
                authSource: .none,
                workItems: [],
                unreadWorkItemIDs: [],
                failedWorkflows: [],
                totalStars: savedSnapshot.repoStars.values.reduce(0, +),
                totalReposIndexed: savedSnapshot.repoStars.count,
                totalFollowers: savedSnapshot.followers.count,
                starDeltas: savedSnapshot.pendingStarDeltas,
                gainedFollowers: savedSnapshot.pendingGainedFollowers,
                lostFollowers: savedSnapshot.pendingLostFollowers,
                hasBaseline: !savedSnapshot.repoStars.isEmpty || !savedSnapshot.followers.isEmpty,
                lastSyncedAt: nil
            )
        } else {
            self.github = GitHubDashboardState()
        }

        if !isDemoMode {
            L10n.shared.setLanguage(loadedSettings.language)
        }
    }

    public var providers: [ProviderDescriptor] {
        [
            ProviderDescriptor(
                id: .github,
                badgeCount: github.totalBadgeCount,
                isConnected: github.authSource != .none
            )
        ]
    }

    public var totalBadgeCount: Int {
        providers.reduce(0) { $0 + $1.badgeCount }
    }

    public func start() {
        guard !isStarted, !isDemoMode else { return }
        isStarted = true

        syncLaunchAtLoginStateFromSystem()

        powerMonitor.onPauseStateChanged = { [weak self] paused in
            guard let self else { return }
            if paused {
                self.stopSyncTimer()
            } else {
                self.restartSyncTimer()
            }
        }
        powerMonitor.start()

        cornerController = CornerDrawerController(coordinator: self)
        cornerController?.install()

        menuBarController = NookMenuBarController(coordinator: self)
        if settings.showMenuBarIcon {
            menuBarController?.install()
        }

        refreshFootprint()
        restartSyncTimer()

        Task {
            await self.refreshNow()
        }
    }

    public func shutdown() {
        stopSyncTimer()
        powerMonitor.stop()
        cornerController?.uninstall()
        cornerController = nil
        menuBarController?.uninstall()
        menuBarController = nil
        isStarted = false
    }

    // MARK: - Drawer Lifecycle

    public func openDrawer() {
        refreshFootprint()
        cornerController?.openDrawer()
    }

    public func closeDrawer() {
        cornerController?.closeDrawer()
    }

    public func toggleDrawer() {
        if isDrawerOpen {
            closeDrawer()
        } else {
            openDrawer()
        }
    }

    public func setDrawerOpenState(_ open: Bool) {
        guard isDrawerOpen != open else { return }
        isDrawerOpen = open
        if open {
            refreshFootprint()
        }
        updateShellIndicators()
    }

    // MARK: - GitHub Sync

    public func refreshNow() async {
        guard !isDemoMode, !isSyncing else { return }
        isSyncing = true
        statusBanner = nil

        let cred = await Task.detached(priority: .userInitiated) { [tokenStore] in
            tokenStore.resolveCredential()
        }.value

        guard let cred else {
            github.authSource = .none
            isSyncing = false
            updateShellIndicators()
            return
        }

        github.authSource = cred.source

        let includeWorkflows = settings.monitorFailedWorkflows
        let includeSocial = settings.trackStarsAndFollowers

        do {
            let payload = try await githubService.syncAll(
                token: cred.token,
                includeFailedWorkflows: includeWorkflows,
                includeSocialDiff: includeSocial
            )

            let diff = GitHubDiffEngine.reconcile(
                previous: persistedSnapshot,
                viewerLogin: payload.viewerLogin,
                workItems: payload.workItems,
                currentRepoStars: payload.repoStars,
                repoURLs: payload.repoURLs,
                currentFollowers: payload.followers,
                now: Date()
            )

            persistedSnapshot = diff.updatedSnapshot
            snapshotStore.save(diff.updatedSnapshot)

            let effectiveStars = payload.repoStars ?? diff.updatedSnapshot.repoStars
            let effectiveFollowerCount = payload.followers?.count ?? payload.totalFollowersReported

            github = GitHubDashboardState(
                viewerLogin: payload.viewerLogin,
                authSource: cred.source,
                workItems: payload.workItems,
                unreadWorkItemIDs: diff.unreadWorkItemIDs,
                failedWorkflows: payload.failedWorkflows,
                totalStars: effectiveStars.values.reduce(0, +),
                totalReposIndexed: effectiveStars.count,
                totalFollowers: effectiveFollowerCount,
                starDeltas: diff.updatedSnapshot.pendingStarDeltas,
                gainedFollowers: diff.updatedSnapshot.pendingGainedFollowers,
                lostFollowers: diff.updatedSnapshot.pendingLostFollowers,
                hasBaseline: diff.hasEstablishedBaseline,
                lastSyncedAt: Date(),
                checkedWorkflowRepoCount: payload.checkedWorkflowRepoCount
            )
            prefetchRepoIcons(for: payload.workItems, token: cred.token)
        } catch {
            statusBanner = NookBanner(
                text: L10n.shared.t("github.auth.error", ["message": error.localizedDescription]),
                isError: true
            )
        }

        isSyncing = false
        refreshFootprint()
        updateShellIndicators()
    }

    public func openWorkItem(_ item: GitHubWorkItem) {
        if let url = item.url {
            NSWorkspace.shared.open(url)
        }
        markWorkItemReadOnly(item)
    }

    public func markWorkItemReadOnly(_ item: GitHubWorkItem) {
        guard !isDemoMode else {
            github.unreadWorkItemIDs.remove(item.id)
            return
        }
        let base = persistedSnapshot ?? GitHubBaselineSnapshot(viewerLogin: github.viewerLogin)
        let updated = GitHubDiffEngine.markWorkItemRead(snapshot: base, item: item)
        persistedSnapshot = updated
        snapshotStore.save(updated)
        github.unreadWorkItemIDs.remove(item.id)
        updateShellIndicators()
    }

    public func markInboxRead() {
        guard !isDemoMode else {
            github.unreadWorkItemIDs = []
            return
        }
        let base = persistedSnapshot ?? GitHubBaselineSnapshot(viewerLogin: github.viewerLogin)
        let updated = GitHubDiffEngine.markInboxRead(snapshot: base, workItems: github.workItems)
        persistedSnapshot = updated
        snapshotStore.save(updated)
        github.unreadWorkItemIDs = []
        updateShellIndicators()
    }

    public func markRepoRead(_ repoFullName: String) {
        let items = github.workItems.filter { $0.repoFullName == repoFullName }
        guard !items.isEmpty else { return }
        if !isDemoMode {
            let base = persistedSnapshot ?? GitHubBaselineSnapshot(viewerLogin: github.viewerLogin)
            let updated = GitHubDiffEngine.markWorkItemsRead(snapshot: base, items: items)
            persistedSnapshot = updated
            snapshotStore.save(updated)
        }
        for item in items {
            github.unreadWorkItemIDs.remove(item.id)
        }
        updateShellIndicators()
    }

    public func repoIcon(for repoFullName: String) -> NSImage? {
        repoIcons[repoFullName.lowercased()]
    }

    private func prefetchRepoIcons(for workItems: [GitHubWorkItem], token: String) {
        guard !isDemoMode else { return }
        let uniqueRepos = Array(Set(workItems.map(\.repoFullName)))
        guard !uniqueRepos.isEmpty else { return }

        var missing: [String] = []
        for repo in uniqueRepos {
            let key = repo.lowercased()
            if repoIcons[key] != nil { continue }
            if let diskCached = repoIconService.cachedIcon(for: repo) {
                repoIcons[key] = diskCached
            } else if !repoIconService.hasFreshNegativeCache(for: repo) {
                missing.append(repo)
            }
        }

        guard !missing.isEmpty else { return }
        let service = repoIconService
        Task { [weak self] in
            for repo in missing {
                if let data = await service.fetchIconDataIfNeeded(repoFullName: repo, token: token),
                   let icon = NSImage(data: data) {
                    self?.repoIcons[repo.lowercased()] = icon
                }
            }
        }
    }

    public func openURLString(_ urlString: String) {
        if let url = URL(string: urlString) {
            NSWorkspace.shared.open(url)
        }
    }

    // MARK: - Inbox Repo Folder Collapse State

    public func isInboxRepoCollapsed(_ repoFullName: String) -> Bool {
        collapsedInboxRepos.contains(repoFullName)
    }

    public func toggleInboxRepoCollapsed(_ repoFullName: String) {
        if collapsedInboxRepos.contains(repoFullName) {
            collapsedInboxRepos.remove(repoFullName)
        } else {
            collapsedInboxRepos.insert(repoFullName)
        }
        persistCollapsedInboxRepos()
    }

    public func areAllInboxReposCollapsed(_ repoFullNames: [String]) -> Bool {
        guard !repoFullNames.isEmpty else { return false }
        return repoFullNames.allSatisfy { collapsedInboxRepos.contains($0) }
    }

    public func toggleAllInboxRepos(_ repoFullNames: [String]) {
        guard !repoFullNames.isEmpty else { return }
        if areAllInboxReposCollapsed(repoFullNames) {
            collapsedInboxRepos.subtract(repoFullNames)
        } else {
            collapsedInboxRepos.formUnion(repoFullNames)
        }
        persistCollapsedInboxRepos()
    }

    private func persistCollapsedInboxRepos() {
        guard !isDemoMode else { return }
        if collapsedInboxRepos.isEmpty {
            collapsedReposDefaults.removeObject(forKey: collapsedReposStorageKey)
        } else {
            collapsedReposDefaults.set(Array(collapsedInboxRepos).sorted(), forKey: collapsedReposStorageKey)
        }
    }

    public func markAllRead() {
        guard !isDemoMode else {
            github.unreadWorkItemIDs = []
            github.starDeltas = []
            github.gainedFollowers = []
            github.lostFollowers = []
            return
        }
        let base = persistedSnapshot ?? GitHubBaselineSnapshot(viewerLogin: github.viewerLogin)
        let updated = GitHubDiffEngine.markAllRead(snapshot: base, workItems: github.workItems)
        persistedSnapshot = updated
        snapshotStore.save(updated)

        github.unreadWorkItemIDs = []
        github.starDeltas = []
        github.gainedFollowers = []
        github.lostFollowers = []
        updateShellIndicators()
    }

    public func clearSocialEvents() {
        guard !isDemoMode else {
            github.starDeltas = []
            github.gainedFollowers = []
            github.lostFollowers = []
            return
        }
        if var snap = persistedSnapshot {
            snap.pendingStarDeltas = []
            snap.pendingGainedFollowers = []
            snap.pendingLostFollowers = []
            persistedSnapshot = snap
            snapshotStore.save(snap)
        }
        github.starDeltas = []
        github.gainedFollowers = []
        github.lostFollowers = []
        updateShellIndicators()
    }

    // MARK: - Keychain & gh CLI Auth Management

    public func saveKeychainToken(_ token: String) {
        guard tokenStore.saveKeychainToken(token) else { return }
        authBanner = NookBanner(text: L10n.shared.t("github.auth.token_saved"))
        Task { await self.refreshNow() }
    }

    public func clearKeychainToken() {
        tokenStore.deleteKeychainToken()
        authBanner = NookBanner(text: L10n.shared.t("github.auth.token_cleared"))
        Task { await self.refreshNow() }
    }

    public func detectGHCLI() {
        Task {
            let found = await Task.detached(priority: .userInitiated) { [tokenStore] in
                tokenStore.readGHCLIToken() != nil
            }.value
            if found {
                self.authBanner = NookBanner(text: L10n.shared.t("github.auth.gh_found"))
                await self.refreshNow()
            } else {
                self.authBanner = NookBanner(text: L10n.shared.t("github.auth.gh_not_found"), isError: true)
            }
        }
    }

    // MARK: - Settings

    public func updateSettings(_ mutate: (inout NookSettings) -> Void) {
        var next = settings
        mutate(&next)

        let intervalChanged = next.refreshIntervalMinutes != settings.refreshIntervalMinutes
        let languageChanged = next.language != settings.language
        let loginChanged = next.launchAtLogin != settings.launchAtLogin
        let menuBarChanged = next.showMenuBarIcon != settings.showMenuBarIcon
        let cornerChanged = next.cornerTriggerEnabled != settings.cornerTriggerEnabled
            || next.triggerCorner != settings.triggerCorner
            || next.showAmbientCornerBadge != settings.showAmbientCornerBadge
        let workflowsEnabledNow = !settings.monitorFailedWorkflows && next.monitorFailedWorkflows

        settings = next
        settingsStore.save(next)

        if languageChanged {
            L10n.shared.setLanguage(next.language)
        }
        if loginChanged {
            applyLaunchAtLogin(next.launchAtLogin)
        }
        if menuBarChanged {
            if next.showMenuBarIcon {
                menuBarController?.install()
            } else {
                menuBarController?.uninstall()
            }
        }
        if cornerChanged {
            cornerController?.refreshConfiguration()
        }
        if intervalChanged && isStarted && !powerMonitor.shouldPause {
            restartSyncTimer()
        }
        if workflowsEnabledNow {
            Task { await self.refreshNow() }
        }

        updateShellIndicators()
    }

    public func quitApplication() {
        NSApp.terminate(nil)
    }

    // MARK: - Helpers

    private func updateShellIndicators() {
        cornerController?.updateBadgeCount(totalBadgeCount)
        menuBarController?.updateAppearance(badgeCount: totalBadgeCount)
    }

    private func refreshFootprint() {
        guard !isDemoMode else { return }
        var rusage = rusage_info_v4()
        let result = withUnsafeMutablePointer(to: &rusage) { ptr -> Int32 in
            ptr.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { rusagePtr in
                proc_pid_rusage(getpid(), RUSAGE_INFO_V4, rusagePtr)
            }
        }
        if result == 0 {
            selfFootprintBytes = rusage.ri_phys_footprint
        }
    }

    private func restartSyncTimer() {
        stopSyncTimer()
        let minutes = settings.refreshIntervalMinutes
        guard minutes > 0 else { return }
        let seconds = minutes * 60
        let leewaySeconds = min(300, max(30, seconds / 10))

        let source = DispatchSource.makeTimerSource(queue: .main)
        source.schedule(
            deadline: .now() + .seconds(seconds),
            repeating: .seconds(seconds),
            leeway: .seconds(leewaySeconds)
        )
        source.setEventHandler { [weak self] in
            Task { @MainActor in
                await self?.refreshNow()
            }
        }
        source.resume()
        syncTimer = source
    }

    private func stopSyncTimer() {
        syncTimer?.cancel()
        syncTimer = nil
    }

    private func syncLaunchAtLoginStateFromSystem() {
        guard Bundle.main.bundleURL.pathExtension == "app" else { return }
        let enabled = SMAppService.mainApp.status == .enabled
        if settings.launchAtLogin != enabled {
            settings.launchAtLogin = enabled
            settingsStore.save(settings)
        }
    }

    private func applyLaunchAtLogin(_ enabled: Bool) {
        guard Bundle.main.bundleURL.pathExtension == "app" else { return }
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
        } catch {
            let actual = SMAppService.mainApp.status == .enabled
            if settings.launchAtLogin != actual {
                settings.launchAtLogin = actual
                settingsStore.save(settings)
            }
        }
    }

    // MARK: - Clean Synthetic Demo Fixture (Zero Personal Data / Zero Tokens)

    public static func makeDemoCoordinator(tab: GitHubSubTab = .inbox, showSettings: Bool = false) -> NookCoordinator {
        let suiteName = "com.infinition.Nook.demo.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName) ?? .standard
        let store = SettingsStore(defaults: defaults, storageKey: "demo")
        let coord = NookCoordinator(settingsStore: store, isDemoMode: true)
        coord.selectedGitHubTab = tab
        coord.isShowingSettings = showSettings
        coord.isDrawerOpen = true
        coord.selfFootprintBytes = 19 * 1_048_576

        let now = Date()
        coord.github = GitHubDashboardState(
            viewerLogin: "devuser",
            authSource: .ghCLI,
            workItems: [
                GitHubWorkItem(
                    id: "pr-1",
                    kind: .pullRequest,
                    repoFullName: "devuser/Headroom",
                    number: 14,
                    title: "Add Metal wired memory breakdown chart",
                    authorLogin: "alex-m",
                    urlString: "https://github.com/devuser/Headroom/pull/14",
                    updatedAt: now.addingTimeInterval(-18 * 60),
                    createdAt: now.addingTimeInterval(-3600),
                    commentCount: 3,
                    isDraft: false,
                    labels: ["enhancement"],
                    lastActivity: GitHubWorkItemActivity(
                        kind: .pushed,
                        actorLogin: "alex-m",
                        excerpt: "fix: clamp GPU bar scale on 128 GB systems",
                        date: now.addingTimeInterval(-18 * 60)
                    )
                ),
                GitHubWorkItem(
                    id: "iss-1",
                    kind: .issue,
                    repoFullName: "devuser/Headroom",
                    number: 12,
                    title: "Support custom VRAM preset on 64 GB Apple Silicon",
                    authorLogin: "claire-d",
                    urlString: "https://github.com/devuser/Headroom/issues/12",
                    updatedAt: now.addingTimeInterval(-95 * 60),
                    createdAt: now.addingTimeInterval(-7200),
                    commentCount: 2,
                    isDraft: false,
                    labels: ["feature"],
                    lastActivity: GitHubWorkItemActivity(
                        kind: .commented,
                        actorLogin: "claire-d",
                        excerpt: "Tested on M3 Max 64 GB, preset sticks cleanly after reboot.",
                        date: now.addingTimeInterval(-95 * 60)
                    )
                ),
                GitHubWorkItem(
                    id: "iss-2",
                    kind: .issue,
                    repoFullName: "devuser/LiveFrame",
                    number: 27,
                    title: "Option to pause hover video while on battery",
                    authorLogin: "marco91",
                    urlString: "https://github.com/devuser/LiveFrame/issues/27",
                    updatedAt: now.addingTimeInterval(-4 * 3600),
                    createdAt: now.addingTimeInterval(-6 * 3600),
                    commentCount: 1,
                    isDraft: false,
                    labels: ["battery"],
                    lastActivity: GitHubWorkItemActivity(
                        kind: .commented,
                        actorLogin: "devuser",
                        excerpt: "Queued for the next release, thanks for the report.",
                        date: now.addingTimeInterval(-4 * 3600)
                    )
                ),
                GitHubWorkItem(
                    id: "pr-2",
                    kind: .pullRequest,
                    repoFullName: "devuser/TuckBar",
                    number: 4,
                    title: "Polish German localization strings",
                    authorLogin: "lukas-k",
                    urlString: "https://github.com/devuser/TuckBar/pull/4",
                    updatedAt: now.addingTimeInterval(-8 * 3600),
                    createdAt: now.addingTimeInterval(-9 * 3600),
                    commentCount: 0,
                    isDraft: true,
                    labels: ["i18n"],
                    lastActivity: GitHubWorkItemActivity(
                        kind: .opened,
                        actorLogin: "lukas-k",
                        excerpt: nil,
                        date: now.addingTimeInterval(-9 * 3600)
                    )
                )
            ],
            unreadWorkItemIDs: ["pr-1", "iss-1"],
            failedWorkflows: [
                GitHubWorkflowFailure(
                    id: "wf-1",
                    repoFullName: "devuser/Headroom",
                    checkName: "CI / build-and-test (macos-15)",
                    conclusion: "FAILURE",
                    detailsURLString: "https://github.com/devuser/Headroom/actions",
                    completedAt: now.addingTimeInterval(-32 * 60)
                )
            ],
            totalStars: 842,
            totalReposIndexed: 214,
            totalFollowers: 168,
            starDeltas: [
                GitHubStarDelta(repoFullName: "devuser/Headroom", delta: 6, totalStars: 148, urlString: "https://github.com/devuser/Headroom"),
                GitHubStarDelta(repoFullName: "devuser/LiveFrame", delta: 3, totalStars: 312, urlString: "https://github.com/devuser/LiveFrame"),
                GitHubStarDelta(repoFullName: "devuser/TuckBar", delta: 2, totalStars: 64, urlString: "https://github.com/devuser/TuckBar")
            ],
            gainedFollowers: [
                GitHubFollower(login: "sarah-dev", name: "Sarah Chen"),
                GitHubFollower(login: "nils-io", name: "Nils Lindqvist")
            ],
            lostFollowers: [
                GitHubFollower(login: "old-bot-acct", name: nil)
            ],
            hasBaseline: true,
            lastSyncedAt: now.addingTimeInterval(-120),
            checkedWorkflowRepoCount: 20
        )
        return coord
    }
}
