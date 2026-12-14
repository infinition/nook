import SwiftUI

public struct NookDrawerView: View {
    @ObservedObject var coordinator: NookCoordinator
    @ObservedObject var l10n: L10n = .shared

    public init(coordinator: NookCoordinator) {
        self.coordinator = coordinator
    }

    public var body: some View {
        VStack(spacing: 0) {
            topRailBar
            Divider().opacity(0.35)

            if coordinator.isShowingSettings {
                NookSettingsView(coordinator: coordinator, l10n: l10n)
            } else {
                GitHubProviderView(coordinator: coordinator, l10n: l10n)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(.ultraThinMaterial)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(Color.white.opacity(0.14), lineWidth: 0.9)
        )
    }

    private var topRailBar: some View {
        HStack(spacing: 10) {
            // Extensible provider icon rail with iOS-style notification badges
            HStack(spacing: 8) {
                ForEach(coordinator.providers) { provider in
                    ProviderIconButton(
                        provider: provider,
                        isSelected: !coordinator.isShowingSettings && coordinator.selectedProvider == provider.id
                    ) {
                        coordinator.selectedProvider = provider.id
                        coordinator.isShowingSettings = false
                    }
                }
            }

            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 5) {
                    Text(l10n.t("app.name"))
                        .font(.system(size: 13.5, weight: .semibold))
                    if !coordinator.github.viewerLogin.isEmpty {
                        Text("@\(coordinator.github.viewerLogin)")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(.secondary)
                    }
                }
                Text(syncSubtitle)
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            Spacer(minLength: 6)

            Button {
                Task { await coordinator.refreshNow() }
            } label: {
                if coordinator.isSyncing {
                    ProgressView()
                        .controlSize(.mini)
                        .frame(width: 24, height: 24)
                } else {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 11.5, weight: .medium))
                        .frame(width: 24, height: 24)
                }
            }
            .buttonStyle(.borderless)
            .disabled(coordinator.isSyncing)
            .help(l10n.t("app.refresh"))

            if !coordinator.isShowingSettings && coordinator.totalBadgeCount > 0 {
                Button {
                    coordinator.markAllRead()
                } label: {
                    Image(systemName: "checkmark.circle")
                        .font(.system(size: 12, weight: .medium))
                        .frame(width: 24, height: 24)
                }
                .buttonStyle(.borderless)
                .help(l10n.t("app.mark_all_read"))
            }

            Button {
                coordinator.isShowingSettings.toggle()
            } label: {
                Image(systemName: coordinator.isShowingSettings ? "tray.full" : "gearshape")
                    .font(.system(size: 12, weight: .medium))
                    .frame(width: 24, height: 24)
            }
            .buttonStyle(.borderless)
            .help(l10n.t("app.settings"))

            Button {
                coordinator.closeDrawer()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 11, weight: .semibold))
                    .frame(width: 22, height: 22)
            }
            .buttonStyle(.borderless)
            .help(l10n.t("app.close_drawer"))
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
    }

    private var syncSubtitle: String {
        if coordinator.isSyncing {
            return l10n.t("app.syncing")
        }
        if let synced = coordinator.github.lastSyncedAt {
            let rel = l10n.formatRelativeDate(synced)
            if rel == l10n.t("app.updated_just_now") {
                return rel
            }
            return l10n.t("app.updated_relative", ["time": rel])
        }
        return l10n.t("app.updated_never")
    }
}

// MARK: - Provider Icon Tile + iOS Badge

private struct ProviderIconButton: View {
    let provider: ProviderDescriptor
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            ZStack(alignment: .topTrailing) {
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(isSelected ? Color.accentColor.opacity(0.22) : Color.primary.opacity(0.08))
                    .frame(width: 32, height: 32)
                    .overlay(
                        RoundedRectangle(cornerRadius: 9, style: .continuous)
                            .strokeBorder(isSelected ? Color.accentColor.opacity(0.65) : Color.primary.opacity(0.10), lineWidth: 1)
                    )
                    .overlay(
                        Image(systemName: provider.id.symbolName)
                            .font(.system(size: 13.5, weight: .semibold))
                            .foregroundStyle(isSelected ? Color.accentColor : Color.primary.opacity(0.85))
                    )

                if provider.badgeCount > 0 {
                    IOSBadgeView(count: provider.badgeCount)
                        .offset(x: 6, y: -5)
                }
            }
        }
        .buttonStyle(.plain)
    }
}

public struct IOSBadgeView: View {
    let count: Int
    var compact: Bool = false

    public var body: some View {
        let label = count > 99 ? "99+" : "\(count)"
        Text(label)
            .font(.system(size: compact ? 9 : 10, weight: .bold).monospacedDigit())
            .foregroundStyle(.white)
            .padding(.horizontal, compact ? 4.5 : 5.5)
            .frame(minWidth: compact ? 15 : 17, minHeight: compact ? 15 : 17)
            .background(Color(red: 1.0, green: 0.23, blue: 0.19), in: Capsule())
    }
}

// MARK: - GitHub Provider View

private struct GitHubProviderView: View {
    @ObservedObject var coordinator: NookCoordinator
    @ObservedObject var l10n: L10n

    var body: some View {
        if coordinator.github.authSource == .none && !coordinator.isSyncing && coordinator.github.workItems.isEmpty {
            unauthenticatedView
        } else {
            VStack(spacing: 0) {
                subTabBar
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)

                if let banner = coordinator.statusBanner {
                    BannerView(banner: banner)
                        .padding(.horizontal, 12)
                        .padding(.bottom, 8)
                }

                Divider().opacity(0.3)

                switch coordinator.selectedGitHubTab {
                case .inbox:
                    GitHubInboxTabView(coordinator: coordinator, l10n: l10n)
                case .activity:
                    GitHubActivityTabView(coordinator: coordinator, l10n: l10n)
                case .workflows:
                    GitHubWorkflowsTabView(coordinator: coordinator, l10n: l10n)
                }
            }
        }
    }

    private var subTabBar: some View {
        HStack(spacing: 4) {
            subTabButton(
                .inbox,
                icon: "tray.fill",
                title: l10n.t("github.tab.inbox"),
                badge: coordinator.github.inboxUnreadCount
            )
            subTabButton(
                .activity,
                icon: "star.fill",
                title: l10n.t("github.tab.activity"),
                badge: coordinator.github.activityUnreadCount
            )
            subTabButton(
                .workflows,
                icon: "bolt.trianglebadge.exclamationmark.fill",
                title: l10n.t("github.tab.workflows"),
                badge: coordinator.github.workflowAlertCount
            )
        }
        .padding(3)
        .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 8))
    }

    private func subTabButton(_ tab: GitHubSubTab, icon: String, title: String, badge: Int) -> some View {
        let selected = coordinator.selectedGitHubTab == tab
        return Button {
            coordinator.selectedGitHubTab = tab
        } label: {
            HStack(spacing: 5) {
                Image(systemName: icon)
                    .font(.system(size: 10.5, weight: .medium))
                Text(title)
                    .font(.system(size: 11, weight: selected ? .semibold : .medium))
                    .lineLimit(1)
                if badge > 0 {
                    IOSBadgeView(count: badge, compact: true)
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 5)
            .padding(.horizontal, 4)
            .background(
                selected ? Color.primary.opacity(0.13) : Color.clear,
                in: RoundedRectangle(cornerRadius: 6)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var unauthenticatedView: some View {
        VStack(spacing: 14) {
            Spacer()
            Image(systemName: "chevron.left.forwardslash.chevron.right")
                .font(.system(size: 32, weight: .semibold))
                .foregroundStyle(.secondary)
            Text(l10n.t("github.auth.missing_title"))
                .font(.system(size: 14.5, weight: .semibold))
            Text(l10n.t("github.auth.missing_body"))
                .font(.system(size: 11.5))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 24)
            Button(l10n.t("github.auth.open_settings")) {
                coordinator.isShowingSettings = true
            }
            .buttonStyle(.borderedProminent)
            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

// MARK: - Inbox Tab (Issues & PRs Intelligently Grouped by Repo)

private struct GitHubInboxTabView: View {
    @ObservedObject var coordinator: NookCoordinator
    @ObservedObject var l10n: L10n

    private var filteredItems: [GitHubWorkItem] {
        coordinator.github.workItems.filter { item in
            switch coordinator.inboxFilter {
            case .all: return true
            case .unread: return coordinator.github.unreadWorkItemIDs.contains(item.id)
            case .issues: return item.kind == .issue
            case .pullRequests: return item.kind == .pullRequest
            }
        }
    }

    private var groupedByRepo: [(repo: String, items: [GitHubWorkItem])] {
        let grouped = Dictionary(grouping: filteredItems, by: \.repoFullName)
        return grouped
            .map { (repo: $0.key, items: $0.value.sorted { $0.updatedAt > $1.updatedAt }) }
            .sorted { lhs, rhs in
                let lhsUnread = lhs.items.contains { coordinator.github.unreadWorkItemIDs.contains($0.id) }
                let rhsUnread = rhs.items.contains { coordinator.github.unreadWorkItemIDs.contains($0.id) }
                if lhsUnread != rhsUnread { return lhsUnread }
                let lhsLatest = lhs.items.first?.updatedAt ?? .distantPast
                let rhsLatest = rhs.items.first?.updatedAt ?? .distantPast
                return lhsLatest > rhsLatest
            }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 5) {
                filterPill(.all, title: l10n.t("github.filter.all"))
                filterPill(
                    .unread,
                    title: l10n.t("github.filter.unread"),
                    badgeCount: coordinator.github.inboxUnreadCount
                )
                filterPill(.issues, title: l10n.t("github.filter.issues"))
                filterPill(.pullRequests, title: l10n.t("github.filter.prs"))

                Spacer(minLength: 4)

                if coordinator.settings.groupInboxByRepo && !groupedByRepo.isEmpty {
                    let repoNames = groupedByRepo.map(\.repo)
                    let allCollapsed = coordinator.areAllInboxReposCollapsed(repoNames)
                    Button {
                        withAnimation(.easeInOut(duration: 0.16)) {
                            coordinator.toggleAllInboxRepos(repoNames)
                        }
                    } label: {
                        Image(systemName: allCollapsed ? "rectangle.expand.vertical" : "rectangle.compress.vertical")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(.secondary)
                            .frame(width: 24, height: 22)
                            .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 6))
                    }
                    .buttonStyle(.plain)
                    .help(l10n.t(allCollapsed ? "github.expand_all_folders" : "github.collapse_all_folders"))
                }

                Button {
                    coordinator.updateSettings { $0.groupInboxByRepo.toggle() }
                } label: {
                    Image(systemName: coordinator.settings.groupInboxByRepo ? "folder.fill" : "list.bullet")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(coordinator.settings.groupInboxByRepo ? Color.accentColor : Color.secondary)
                        .frame(width: 24, height: 22)
                        .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 6))
                }
                .buttonStyle(.plain)
                .help(l10n.t("github.group_by_repo"))
            }
            .padding(.horizontal, 12)
            .padding(.top, 8)
            .padding(.bottom, coordinator.github.inboxUnreadCount > 0 ? 6 : 8)

            if coordinator.github.inboxUnreadCount > 0 {
                HStack(spacing: 8) {
                    Circle()
                        .fill(Color.accentColor)
                        .frame(width: 7, height: 7)

                    Text(l10n.plural("github.inbox.unread_count", count: coordinator.github.inboxUnreadCount))
                        .font(.system(size: 11, weight: .semibold).monospacedDigit())
                        .foregroundStyle(.primary)

                    Spacer()

                    Button {
                        withAnimation(.easeInOut(duration: 0.16)) {
                            coordinator.markInboxRead()
                        }
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "checkmark.circle.fill")
                                .font(.system(size: 10.5))
                            Text(l10n.t("github.inbox.mark_all_read"))
                                .font(.system(size: 10.5, weight: .semibold))
                        }
                        .foregroundStyle(Color.accentColor)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 3.5)
                        .background(Color.accentColor.opacity(0.14), in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .help(l10n.t("app.mark_all_read"))
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(Color.accentColor.opacity(0.07), in: RoundedRectangle(cornerRadius: 8))
                .overlay(
                    RoundedRectangle(cornerRadius: 8)
                        .strokeBorder(Color.accentColor.opacity(0.20), lineWidth: 0.75)
                )
                .padding(.horizontal, 12)
                .padding(.bottom, 8)
            }

            if filteredItems.isEmpty {
                VStack(spacing: 8) {
                    Spacer()
                    Image(systemName: "checkmark.seal")
                        .font(.system(size: 26))
                        .foregroundStyle(.secondary.opacity(0.7))
                    Text(l10n.t(coordinator.inboxFilter == .unread ? "github.inbox.empty_unread" : "github.inbox.empty"))
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                    Spacer()
                }
                .padding(.horizontal, 24)
            } else {
                ScrollView(.vertical, showsIndicators: true) {
                    LazyVStack(alignment: .leading, spacing: 10) {
                        if coordinator.settings.groupInboxByRepo {
                            ForEach(groupedByRepo, id: \.repo) { group in
                                let isCollapsed = coordinator.isInboxRepoCollapsed(group.repo)
                                let unreadCount = group.items.reduce(0) { count, item in
                                    count + (coordinator.github.unreadWorkItemIDs.contains(item.id) ? 1 : 0)
                                }
                                VStack(alignment: .leading, spacing: 5) {
                                    RepoFolderHeaderView(
                                        repoName: group.repo,
                                        repoIcon: coordinator.repoIcon(for: group.repo),
                                        itemCount: group.items.count,
                                        unreadCount: unreadCount,
                                        isCollapsed: isCollapsed,
                                        helpText: l10n.t("github.toggle_folder"),
                                        markRepoReadHelp: l10n.t("github.inbox.mark_repo_read"),
                                        onToggle: {
                                            withAnimation(.easeInOut(duration: 0.16)) {
                                                coordinator.toggleInboxRepoCollapsed(group.repo)
                                            }
                                        },
                                        onMarkRepoRead: {
                                            withAnimation(.easeInOut(duration: 0.16)) {
                                                coordinator.markRepoRead(group.repo)
                                            }
                                        }
                                    )

                                    if !isCollapsed {
                                        ForEach(group.items) { item in
                                            WorkItemRowView(
                                                item: item,
                                                viewerLogin: coordinator.github.viewerLogin,
                                                repoIcon: nil,
                                                showRepoName: false,
                                                isUnread: coordinator.github.unreadWorkItemIDs.contains(item.id),
                                                l10n: l10n,
                                                onTap: {
                                                    coordinator.openWorkItem(item)
                                                },
                                                onMarkRead: {
                                                    withAnimation(.easeInOut(duration: 0.16)) {
                                                        coordinator.markWorkItemReadOnly(item)
                                                    }
                                                }
                                            )
                                        }
                                    }
                                }
                            }
                        } else {
                            ForEach(filteredItems) { item in
                                WorkItemRowView(
                                    item: item,
                                    viewerLogin: coordinator.github.viewerLogin,
                                    repoIcon: coordinator.repoIcon(for: item.repoFullName),
                                    showRepoName: true,
                                    isUnread: coordinator.github.unreadWorkItemIDs.contains(item.id),
                                    l10n: l10n,
                                    onTap: {
                                        coordinator.openWorkItem(item)
                                    },
                                    onMarkRead: {
                                        withAnimation(.easeInOut(duration: 0.16)) {
                                            coordinator.markWorkItemReadOnly(item)
                                        }
                                    }
                                )
                            }
                        }
                    }
                    .padding(.horizontal, 12)
                    .padding(.bottom, 12)
                }
            }
        }
    }

    private func filterPill(_ filter: InboxFilter, title: String, badgeCount: Int = 0) -> some View {
        let selected = coordinator.inboxFilter == filter
        return Button {
            coordinator.inboxFilter = filter
        } label: {
            HStack(spacing: 4) {
                Text(title)
                    .font(.system(size: 10.5, weight: selected ? .semibold : .medium))
                if badgeCount > 0 {
                    Text(badgeCount > 99 ? "99+" : "\(badgeCount)")
                        .font(.system(size: 9, weight: .bold).monospacedDigit())
                        .foregroundStyle(.white)
                        .padding(.horizontal, 4.5)
                        .padding(.vertical, 0.5)
                        .background(Color.accentColor, in: Capsule())
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(
                selected ? Color.accentColor.opacity(0.20) : Color.primary.opacity(0.06),
                in: Capsule()
            )
            .foregroundStyle(selected ? Color.accentColor : Color.primary.opacity(0.85))
        }
        .buttonStyle(.plain)
    }
}

private struct RepoFolderHeaderView: View {
    let repoName: String
    let repoIcon: NSImage?
    let itemCount: Int
    let unreadCount: Int
    let isCollapsed: Bool
    let helpText: String
    let markRepoReadHelp: String
    let onToggle: () -> Void
    let onMarkRepoRead: () -> Void

    @State private var isHovered = false

    var body: some View {
        HStack(spacing: 4) {
            Button(action: onToggle) {
                HStack(spacing: 6) {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .rotationEffect(.degrees(isCollapsed ? 0 : 90))
                        .frame(width: 10)

                    if let repoIcon {
                        Image(nsImage: repoIcon)
                            .resizable()
                            .interpolation(.high)
                            .aspectRatio(contentMode: .fit)
                            .frame(width: 15, height: 15)
                            .clipShape(RoundedRectangle(cornerRadius: 3.5, style: .continuous))
                    } else {
                        Image(systemName: isCollapsed ? "folder.fill" : "book.closed.fill")
                            .font(.system(size: 10))
                            .foregroundStyle(unreadCount > 0 ? Color.accentColor : Color.secondary)
                    }

                    Text(repoName)
                        .font(.system(size: 11, weight: unreadCount > 0 ? .bold : .semibold))
                        .foregroundStyle(unreadCount > 0 ? Color.primary : Color.secondary)
                        .lineLimit(1)

                    Spacer()

                    if unreadCount > 0 {
                        Text(unreadCount > 99 ? "99+" : "\(unreadCount)")
                            .font(.system(size: 9.5, weight: .bold).monospacedDigit())
                            .foregroundStyle(.white)
                            .padding(.horizontal, 5.5)
                            .padding(.vertical, 1)
                            .background(Color.accentColor, in: Capsule())
                    }

                    Text("\(itemCount)")
                        .font(.system(size: 10, weight: .semibold).monospacedDigit())
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 1)
                        .background(Color.primary.opacity(0.07), in: Capsule())
                }
                .padding(.horizontal, 6)
                .padding(.vertical, 4)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(helpText)

            if unreadCount > 0 && isHovered {
                Button(action: onMarkRepoRead) {
                    Image(systemName: "checkmark.circle")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(Color.accentColor)
                        .frame(width: 20, height: 20)
                }
                .buttonStyle(.plain)
                .help(markRepoReadHelp)
                .padding(.trailing, 2)
            }
        }
        .background(
            isHovered ? Color.primary.opacity(0.07) : Color.clear,
            in: RoundedRectangle(cornerRadius: 6)
        )
        .onHover { isHovered = $0 }
    }
}

private struct WorkItemRowView: View {
    let item: GitHubWorkItem
    let viewerLogin: String
    let repoIcon: NSImage?
    let showRepoName: Bool
    let isUnread: Bool
    @ObservedObject var l10n: L10n
    let onTap: () -> Void
    let onMarkRead: () -> Void

    @State private var isHovered = false

    @ViewBuilder
    private var leadingIcon: some View {
        if showRepoName {
            // Flat list mode: show repository icon (or GitHub placeholder) with Issue/PR mini-badge.
            ZStack(alignment: .bottomTrailing) {
                if let repoIcon {
                    Image(nsImage: repoIcon)
                        .resizable()
                        .interpolation(.high)
                        .aspectRatio(contentMode: .fit)
                        .frame(width: 24, height: 24)
                        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                        .opacity(isUnread ? 1.0 : 0.72)
                } else {
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(Color.primary.opacity(isUnread ? 0.10 : 0.06))
                        .frame(width: 24, height: 24)
                        .overlay(
                            Image(systemName: "chevron.left.forwardslash.chevron.right")
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundStyle(isUnread ? Color.primary.opacity(0.8) : Color.secondary)
                        )
                }

                Image(systemName: item.kind == .pullRequest ? "arrow.triangle.pull" : "smallcircle.filled.circle")
                    .font(.system(size: 7.5, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 12, height: 12)
                    .background(
                        (item.kind == .pullRequest ? Color.purple : Color.green),
                        in: Circle()
                    )
                    .overlay(
                        Circle()
                            .strokeBorder(Color(nsColor: .windowBackgroundColor).opacity(0.85), lineWidth: 1.2)
                    )
                    .offset(x: 3, y: 3)
            }
            .frame(width: 26, height: 26)
            .padding(.top, 1)
        } else {
            Image(systemName: item.kind == .pullRequest ? "arrow.triangle.pull" : "smallcircle.filled.circle")
                .font(.system(size: 12.5, weight: .semibold))
                .foregroundStyle(
                    (item.kind == .pullRequest ? Color.purple : Color.green)
                        .opacity(isUnread ? 1.0 : 0.55)
                )
                .padding(.top, 2)
        }
    }

    private var activityVisual: (symbol: String, color: Color, summary: String, excerpt: String?) {
        let activity = item.lastActivity ?? GitHubWorkItemActivity(
            kind: .opened,
            actorLogin: item.authorLogin,
            excerpt: nil,
            date: item.createdAt
        )
        let isYou = !viewerLogin.isEmpty && activity.actorLogin.lowercased() == viewerLogin.lowercased()
        let actorDisplay = "@\(activity.actorLogin)"

        switch activity.kind {
        case .commented:
            return (
                "bubble.left.fill",
                isYou ? Color.secondary : Color.accentColor,
                isYou ? l10n.t("github.item.commented_self") : l10n.t("github.item.commented", ["actor": actorDisplay]),
                activity.excerpt
            )
        case .pushed:
            return (
                "arrow.up.circle.fill",
                Color.purple,
                isYou ? l10n.t("github.item.pushed_self") : l10n.t("github.item.pushed", ["actor": actorDisplay]),
                activity.excerpt
            )
        case .approved:
            return (
                "checkmark.seal.fill",
                Color.green,
                isYou ? l10n.t("github.item.approved_self") : l10n.t("github.item.approved", ["actor": actorDisplay]),
                activity.excerpt
            )
        case .changesRequested:
            return (
                "exclamationmark.bubble.fill",
                Color.orange,
                isYou ? l10n.t("github.item.changes_requested_self") : l10n.t("github.item.changes_requested", ["actor": actorDisplay]),
                activity.excerpt
            )
        case .reviewed:
            return (
                "eye.fill",
                Color.indigo,
                isYou ? l10n.t("github.item.reviewed_self") : l10n.t("github.item.reviewed", ["actor": actorDisplay]),
                activity.excerpt
            )
        case .updated:
            return (
                "pencil.circle.fill",
                Color.secondary,
                l10n.t("github.item.updated"),
                nil
            )
        case .opened:
            return (
                "plus.circle.fill",
                isUnread ? Color.green : Color.secondary,
                isYou ? l10n.t("github.item.opened_self") : l10n.t("github.item.opened", ["actor": actorDisplay]),
                nil
            )
        }
    }

    var body: some View {
        let visual = activityVisual
        ZStack(alignment: .leading) {
            Button(action: onTap) {
                HStack(alignment: .top, spacing: 8) {
                    leadingIcon

                    VStack(alignment: .leading, spacing: 4) {
                        HStack(alignment: .firstTextBaseline, spacing: 5) {
                            if isUnread {
                                Circle()
                                    .fill(Color.accentColor)
                                    .frame(width: 7.5, height: 7.5)
                            }
                            Text(item.title)
                                .font(.system(size: 12, weight: isUnread ? .bold : .regular))
                                .foregroundStyle(isUnread ? Color.primary : Color.primary.opacity(0.68))
                                .lineLimit(2)
                                .multilineTextAlignment(.leading)

                            Spacer(minLength: 4)

                            if isUnread && isHovered {
                                Spacer().frame(width: 18)
                            }
                        }

                        // Who / What latest activity line + excerpt
                        VStack(alignment: .leading, spacing: 2) {
                            HStack(spacing: 4) {
                                Image(systemName: visual.symbol)
                                    .font(.system(size: 9.5, weight: .semibold))
                                    .foregroundStyle(visual.color.opacity(isUnread ? 1.0 : 0.72))
                                Text(visual.summary)
                                    .font(.system(size: 10.5, weight: isUnread ? .semibold : .medium))
                                    .foregroundStyle(isUnread ? Color.primary.opacity(0.90) : Color.secondary)
                                    .lineLimit(1)
                            }
                            if let excerpt = visual.excerpt, !excerpt.isEmpty {
                                Text(excerpt)
                                    .font(.system(size: 10.5))
                                    .foregroundStyle(isUnread ? Color.primary.opacity(0.75) : Color.secondary.opacity(0.82))
                                    .lineLimit(1)
                                    .truncationMode(.tail)
                            }
                        }

                        HStack(spacing: 6) {
                            if showRepoName {
                                Text(item.repoShortName)
                                    .fontWeight(.semibold)
                            }
                            Text("#\(item.number)")
                                .monospacedDigit()
                            Text("@\(item.authorLogin)")
                                .lineLimit(1)
                            if item.isDraft {
                                Text(l10n.t("github.pr.draft"))
                                    .font(.system(size: 9.5, weight: .semibold))
                                    .padding(.horizontal, 5)
                                    .padding(.vertical, 1)
                                    .background(Color.primary.opacity(0.10), in: Capsule())
                            }
                            Spacer(minLength: 4)
                            if item.commentCount > 0 {
                                HStack(spacing: 2) {
                                    Image(systemName: "bubble.right")
                                        .font(.system(size: 9))
                                    Text("\(item.commentCount)")
                                        .monospacedDigit()
                                }
                            }
                            Text(l10n.formatRelativeDate(item.updatedAt))
                                .fontWeight(isUnread ? .medium : .regular)
                        }
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                    }
                }
                .padding(.leading, isUnread ? 12 : 10)
                .padding(.trailing, 10)
                .padding(.vertical, 8)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if isUnread {
                RoundedRectangle(cornerRadius: 2)
                    .fill(Color.accentColor)
                    .frame(width: 3)
                    .padding(.vertical, 6)
                    .padding(.leading, 3)
            }
        }
        .overlay(alignment: .topTrailing) {
            if isUnread && isHovered {
                Button(action: onMarkRead) {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 13))
                        .foregroundStyle(Color.accentColor)
                        .padding(6)
                }
                .buttonStyle(.plain)
                .help(l10n.t("github.inbox.mark_item_read"))
            }
        }
        .background(
            isUnread
                ? Color.accentColor.opacity(isHovered ? 0.16 : 0.10)
                : Color.primary.opacity(isHovered ? 0.06 : 0.025),
            in: RoundedRectangle(cornerRadius: 9)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 9)
                .strokeBorder(
                    isUnread ? Color.accentColor.opacity(0.42) : Color.primary.opacity(0.05),
                    lineWidth: isUnread ? 1.0 : 0.75
                )
        )
        .onHover { isHovered = $0 }
    }
}

// MARK: - Activity Tab (Stars by Repo + Followers & Unfollowers)

private struct GitHubActivityTabView: View {
    @ObservedObject var coordinator: NookCoordinator
    @ObservedObject var l10n: L10n

    private var totalNewStars: Int {
        coordinator.github.starDeltas.reduce(0) { $0 + max(0, $1.delta) }
    }

    var body: some View {
        ScrollView(.vertical, showsIndicators: true) {
            VStack(alignment: .leading, spacing: 12) {
                // Summary KPI cards
                HStack(spacing: 8) {
                    kpiCard(
                        icon: "star.fill",
                        iconColor: Color.yellow,
                        title: l10n.t("github.activity.total_stars"),
                        value: l10n.formatInteger(coordinator.github.totalStars),
                        deltaPositive: totalNewStars,
                        deltaNegative: 0,
                        subtitle: l10n.t("github.activity.repos_tracked", [
                            "count": l10n.formatInteger(coordinator.github.totalReposIndexed)
                        ])
                    )

                    kpiCard(
                        icon: "person.2.fill",
                        iconColor: Color.cyan,
                        title: l10n.t("github.activity.followers"),
                        value: l10n.formatInteger(coordinator.github.totalFollowers),
                        deltaPositive: coordinator.github.gainedFollowers.count,
                        deltaNegative: coordinator.github.lostFollowers.count,
                        subtitle: coordinator.github.viewerLogin.isEmpty ? "" : "@\(coordinator.github.viewerLogin)"
                    )
                }

                if !coordinator.github.hasBaseline {
                    Text(l10n.t("github.activity.baseline_note"))
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .padding(10)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 9))
                }

                // New Stars by Repo
                sectionHeader(
                    title: l10n.t("github.activity.new_stars_title"),
                    showClear: !coordinator.github.starDeltas.isEmpty
                )

                if coordinator.github.starDeltas.isEmpty {
                    emptyInlineRow(text: l10n.t("github.activity.new_stars_empty"))
                } else {
                    VStack(spacing: 5) {
                        ForEach(coordinator.github.starDeltas) { item in
                            Button {
                                coordinator.openURLString(item.urlString)
                            } label: {
                                HStack(spacing: 8) {
                                    Image(systemName: "star.fill")
                                        .font(.system(size: 11.5))
                                        .foregroundStyle(.yellow)
                                    Text(item.repoFullName)
                                        .font(.system(size: 12, weight: .medium))
                                        .lineLimit(1)
                                    Spacer()
                                    Text("+\(item.delta)")
                                        .font(.system(size: 11, weight: .bold).monospacedDigit())
                                        .foregroundStyle(.green)
                                        .padding(.horizontal, 6)
                                        .padding(.vertical, 2)
                                        .background(Color.green.opacity(0.15), in: Capsule())
                                    Text("\(l10n.formatInteger(item.totalStars))")
                                        .font(.system(size: 11).monospacedDigit())
                                        .foregroundStyle(.secondary)
                                }
                                .padding(.horizontal, 10)
                                .padding(.vertical, 7)
                                .background(Color.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 8))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }

                // New Followers & Unfollowers
                if !coordinator.github.gainedFollowers.isEmpty {
                    sectionHeader(title: l10n.t("github.activity.gained_followers_title"), showClear: false)
                    followerList(coordinator.github.gainedFollowers, isGained: true)
                }

                if !coordinator.github.lostFollowers.isEmpty {
                    sectionHeader(title: l10n.t("github.activity.lost_followers_title"), showClear: false)
                    followerList(coordinator.github.lostFollowers, isGained: false)
                }

                if coordinator.github.gainedFollowers.isEmpty && coordinator.github.lostFollowers.isEmpty {
                    sectionHeader(title: l10n.t("github.activity.followers"), showClear: false)
                    emptyInlineRow(text: l10n.t("github.activity.followers_empty"))
                }
            }
            .padding(12)
        }
    }

    private func kpiCard(
        icon: String,
        iconColor: Color,
        title: String,
        value: String,
        deltaPositive: Int,
        deltaNegative: Int,
        subtitle: String
    ) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 5) {
                Image(systemName: icon)
                    .font(.system(size: 10.5))
                    .foregroundStyle(iconColor)
                Text(title)
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(.secondary)
            }

            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(value)
                    .font(.system(size: 20, weight: .semibold).monospacedDigit())
                if deltaPositive > 0 {
                    Text("+\(deltaPositive)")
                        .font(.system(size: 10.5, weight: .bold).monospacedDigit())
                        .foregroundStyle(.green)
                }
                if deltaNegative > 0 {
                    Text("-\(deltaNegative)")
                        .font(.system(size: 10.5, weight: .bold).monospacedDigit())
                        .foregroundStyle(.red)
                }
            }

            Text(subtitle)
                .font(.system(size: 10))
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.75))
    }

    private func sectionHeader(title: String, showClear: Bool) -> some View {
        HStack {
            Text(title)
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(.secondary)
            Spacer()
            if showClear {
                Button(l10n.t("github.activity.clear_events")) {
                    coordinator.clearSocialEvents()
                }
                .font(.system(size: 10.5, weight: .medium))
                .buttonStyle(.plain)
                .foregroundStyle(Color.accentColor)
            }
        }
        .padding(.horizontal, 2)
    }

    private func followerList(_ list: [GitHubFollower], isGained: Bool) -> some View {
        VStack(spacing: 4) {
            ForEach(list) { follower in
                Button {
                    coordinator.openURLString(follower.urlString)
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: isGained ? "person.badge.plus" : "person.badge.minus")
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(isGained ? Color.green : Color.red)
                        Text("@\(follower.login)")
                            .font(.system(size: 12, weight: .medium))
                        if let name = follower.name, !name.isEmpty {
                            Text(name)
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                        Spacer()
                        Image(systemName: "arrow.up.right")
                            .font(.system(size: 9.5))
                            .foregroundStyle(.tertiary)
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6.5)
                    .background(Color.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 8))
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func emptyInlineRow(text: String) -> some View {
        Text(text)
            .font(.system(size: 11))
            .foregroundStyle(.secondary)
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.primary.opacity(0.03), in: RoundedRectangle(cornerRadius: 8))
    }
}

// MARK: - Workflows Tab (Optional Failed CI Monitor)

private struct GitHubWorkflowsTabView: View {
    @ObservedObject var coordinator: NookCoordinator
    @ObservedObject var l10n: L10n

    var body: some View {
        if !coordinator.settings.monitorFailedWorkflows {
            VStack(spacing: 12) {
                Spacer()
                Image(systemName: "bolt.slash")
                    .font(.system(size: 28))
                    .foregroundStyle(.secondary)
                Text(l10n.t("github.workflows.disabled"))
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                Button(l10n.t("github.workflows.enable_button")) {
                    coordinator.updateSettings { $0.monitorFailedWorkflows = true }
                }
                .buttonStyle(.borderedProminent)
                Spacer()
            }
            .padding(24)
        } else {
            VStack(alignment: .leading, spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(l10n.t("github.workflows.title"))
                        .font(.system(size: 12.5, weight: .semibold))
                    Text(
                        l10n.t("github.workflows.subtitle", [
                            "count": "\(coordinator.github.checkedWorkflowRepoCount)"
                        ])
                    )
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
                }
                .padding(.horizontal, 14)
                .padding(.top, 10)

                if coordinator.github.failedWorkflows.isEmpty {
                    VStack(spacing: 8) {
                        Spacer()
                        Image(systemName: "checkmark.circle.fill")
                            .font(.system(size: 28))
                            .foregroundStyle(.green)
                        Text(l10n.t("github.workflows.all_green"))
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                        Spacer()
                    }
                    .frame(maxWidth: .infinity)
                } else {
                    ScrollView(.vertical, showsIndicators: true) {
                        LazyVStack(spacing: 6) {
                            ForEach(coordinator.github.failedWorkflows) { failure in
                                Button {
                                    coordinator.openURLString(failure.detailsURLString)
                                } label: {
                                    HStack(alignment: .top, spacing: 9) {
                                        Image(systemName: "xmark.octagon.fill")
                                            .font(.system(size: 13))
                                            .foregroundStyle(.red)
                                            .padding(.top, 2)

                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(failure.repoFullName)
                                                .font(.system(size: 11, weight: .semibold))
                                                .foregroundStyle(.secondary)
                                            Text(failure.checkName)
                                                .font(.system(size: 12, weight: .medium))
                                                .foregroundStyle(.primary)
                                                .lineLimit(2)
                                            if let completed = failure.completedAt {
                                                Text(l10n.formatRelativeDate(completed))
                                                    .font(.system(size: 10))
                                                    .foregroundStyle(.secondary)
                                            }
                                        }

                                        Spacer()

                                        Text(l10n.t("github.workflows.failed_badge"))
                                            .font(.system(size: 9.5, weight: .bold))
                                            .foregroundStyle(.red)
                                            .padding(.horizontal, 6)
                                            .padding(.vertical, 2)
                                            .background(Color.red.opacity(0.15), in: Capsule())
                                    }
                                    .padding(10)
                                    .background(Color.red.opacity(0.06), in: RoundedRectangle(cornerRadius: 9))
                                    .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(Color.red.opacity(0.20), lineWidth: 0.75))
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.horizontal, 12)
                        .padding(.bottom, 12)
                    }
                }
            }
        }
    }
}

// MARK: - Settings View

private struct NookSettingsView: View {
    @ObservedObject var coordinator: NookCoordinator
    @ObservedObject var l10n: L10n

    @State private var tokenInput: String = ""

    var body: some View {
        ScrollView(.vertical, showsIndicators: true) {
            VStack(alignment: .leading, spacing: 12) {
                settingsCard(title: l10n.t("settings.section.github")) {
                    VStack(alignment: .leading, spacing: 9) {
                        HStack {
                            Circle()
                                .fill(coordinator.github.authSource == .none ? Color.orange : Color.green)
                                .frame(width: 7, height: 7)
                            Text(authStatusText)
                                .font(.system(size: 11.5, weight: .medium))
                            Spacer()
                            Button(l10n.t("github.auth.import_gh")) {
                                coordinator.detectGHCLI()
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.mini)
                        }

                        HStack(spacing: 6) {
                            SecureField(l10n.t("github.auth.token_placeholder"), text: $tokenInput)
                                .textFieldStyle(.roundedBorder)
                                .font(.system(size: 11))

                            Button(l10n.t("github.auth.save_token")) {
                                let value = tokenInput
                                tokenInput = ""
                                coordinator.saveKeychainToken(value)
                            }
                            .buttonStyle(.borderedProminent)
                            .controlSize(.small)
                            .disabled(tokenInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        }

                        if coordinator.github.authSource == .keychain {
                            Button(l10n.t("github.auth.clear_token"), role: .destructive) {
                                coordinator.clearKeychainToken()
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.mini)
                        }

                        if let banner = coordinator.authBanner {
                            BannerView(banner: banner)
                        }

                        Divider().opacity(0.3)

                        HStack {
                            Text(l10n.t("settings.refresh_interval"))
                                .font(.system(size: 11.5))
                            Spacer()
                            Picker("", selection: binding(\.refreshIntervalMinutes)) {
                                ForEach(NookSettings.allowedRefreshMinutes, id: \.self) { mins in
                                    Text(intervalLabel(mins)).tag(mins)
                                }
                            }
                            .pickerStyle(.menu)
                            .labelsHidden()
                            .frame(width: 110)
                        }

                        toggleRow(l10n.t("settings.monitor_workflows"), isOn: binding(\.monitorFailedWorkflows))
                        toggleRow(l10n.t("settings.track_social"), isOn: binding(\.trackStarsAndFollowers))
                    }
                }

                settingsCard(title: l10n.t("settings.section.corner")) {
                    VStack(alignment: .leading, spacing: 8) {
                        toggleRow(l10n.t("settings.corner_enabled"), isOn: binding(\.cornerTriggerEnabled))

                        HStack {
                            Text(l10n.t("settings.corner_position"))
                                .font(.system(size: 11.5))
                            Spacer()
                            Picker("", selection: binding(\.triggerCorner)) {
                                Text(l10n.t("settings.corner.bottom_right")).tag(TriggerCorner.bottomRight)
                                Text(l10n.t("settings.corner.bottom_left")).tag(TriggerCorner.bottomLeft)
                                Text(l10n.t("settings.corner.top_right")).tag(TriggerCorner.topRight)
                                Text(l10n.t("settings.corner.top_left")).tag(TriggerCorner.topLeft)
                            }
                            .pickerStyle(.menu)
                            .labelsHidden()
                            .frame(width: 145)
                        }

                        toggleRow(l10n.t("settings.corner_badge"), isOn: binding(\.showAmbientCornerBadge))

                        HStack {
                            Text(l10n.t("settings.corner_sensitivity"))
                                .font(.system(size: 11.5))
                            Spacer()
                            Picker("", selection: binding(\.cornerSensitivity)) {
                                Text(l10n.t("settings.sensitivity.fast")).tag(CornerSensitivity.fast)
                                Text(l10n.t("settings.sensitivity.balanced")).tag(CornerSensitivity.balanced)
                                Text(l10n.t("settings.sensitivity.deliberate")).tag(CornerSensitivity.deliberate)
                            }
                            .pickerStyle(.segmented)
                            .labelsHidden()
                            .frame(width: 190)
                        }

                        toggleRow(l10n.t("settings.show_menubar"), isOn: binding(\.showMenuBarIcon))
                    }
                }

                settingsCard(title: l10n.t("settings.section.general")) {
                    VStack(alignment: .leading, spacing: 8) {
                        toggleRow(l10n.t("settings.launch_at_login"), isOn: binding(\.launchAtLogin))

                        HStack {
                            Text(l10n.t("settings.language"))
                                .font(.system(size: 11.5))
                            Spacer()
                            Picker("", selection: binding(\.language)) {
                                Text(l10n.t("settings.language.system")).tag(AppLanguage.system)
                                Text(l10n.t("settings.language.en")).tag(AppLanguage.en)
                                Text(l10n.t("settings.language.fr")).tag(AppLanguage.fr)
                            }
                            .pickerStyle(.menu)
                            .labelsHidden()
                            .frame(width: 115)
                        }

                        Text(l10n.t("provider.coming_soon"))
                            .font(.system(size: 10.5))
                            .foregroundStyle(.secondary)
                            .padding(.top, 2)
                    }
                }

                HStack {
                    Text(
                        l10n.t("app.footprint", [
                            "memory": l10n.formatMB(coordinator.selfFootprintBytes)
                        ])
                    )
                    .font(.system(size: 10.5).monospacedDigit())
                    .foregroundStyle(.secondary)

                    Spacer()

                    Text(l10n.t("app.version", ["version": appVersion]))
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)

                    Button(l10n.t("app.quit")) {
                        coordinator.quitApplication()
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.mini)
                }
                .padding(.horizontal, 4)
            }
            .padding(12)
        }
    }

    private var authStatusText: String {
        switch coordinator.github.authSource {
        case .ghCLI:
            return l10n.t("github.auth.status_gh", ["login": coordinator.github.viewerLogin])
        case .keychain:
            return l10n.t("github.auth.status_keychain", ["login": coordinator.github.viewerLogin])
        case .none:
            return l10n.t("github.auth.status_disconnected")
        }
    }

    private var appVersion: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.1.0"
    }

    private func intervalLabel(_ minutes: Int) -> String {
        if minutes == 0 {
            return l10n.t("settings.interval.manual")
        }
        if minutes >= 60 {
            return l10n.t("settings.interval.hours", ["count": "\(minutes / 60)"])
        }
        return l10n.t("settings.interval.minutes", ["count": "\(minutes)"])
    }

    private func settingsCard<Content: View>(title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.secondary)
            content()
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.75))
    }

    private func toggleRow(_ title: String, isOn: Binding<Bool>) -> some View {
        HStack(spacing: 10) {
            Text(title)
                .font(.system(size: 11.5))
            Spacer(minLength: 8)
            Toggle("", isOn: isOn)
                .labelsHidden()
                .toggleStyle(.switch)
                .controlSize(.mini)
        }
    }

    private func binding<T>(_ keyPath: WritableKeyPath<NookSettings, T>) -> Binding<T> {
        Binding(
            get: { coordinator.settings[keyPath: keyPath] },
            set: { newVal in
                coordinator.updateSettings { $0[keyPath: keyPath] = newVal }
            }
        )
    }
}

private struct BannerView: View {
    let banner: NookBanner

    var body: some View {
        let tint: Color = banner.isError ? .red : .green
        HStack(spacing: 6) {
            Image(systemName: banner.isError ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                .font(.system(size: 11))
                .foregroundStyle(tint)
            Text(banner.text)
                .font(.system(size: 11))
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 6)
        .background(tint.opacity(0.12), in: RoundedRectangle(cornerRadius: 8))
        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(tint.opacity(0.28), lineWidth: 0.75))
    }
}
