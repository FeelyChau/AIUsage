import SwiftUI
import QuotaBackend

// MARK: - Menu Bar View (Main Container)
// 开发者点击状态栏弹出的"工作终端"仪表盘。设计意图：
//   • 深色基底 + 4 级文字层次（见 MenuBarTheme）
//   • 顶部 Top Bar：品牌 + 状态点 + 最后刷新 + 刷新按钮
//   • Summary Strip：3 枚紧凑指标（Connected / Watched / Critical）
//   • Live Quota 卡片：每 provider 一卡，左侧 5h Ring（签名元素）
//   • Cost & Usage：Claude / Codex 费用汇总
//   • Footer：主操作 + 快捷键提示
// 5h 重置时间在每张卡的角标里以 ResetPill 展示，状态栏本身只显示数字。

struct MenuBarView: View {
    @EnvironmentObject var appState: AppState
    @EnvironmentObject var refreshCoordinator: ProviderRefreshCoordinator
    @ObservedObject private var settings = AppSettings.shared
    @State private var activationMessage: String?
    @State private var activationSuccess = true

    private let cardWidth: CGFloat = 380

    var body: some View {
        VStack(spacing: 0) {
            topBar
            summaryStrip
            menuBarContent
            costTrackingSection
            footer
        }
        .frame(width: cardWidth)
        .background(
            ZStack {
                MenuBarTheme.bgRoot
                // 微妙顶部高光：让深色面板有点"工作台"质感，不死板
                LinearGradient(
                    colors: [Color.white.opacity(0.04), Color.clear],
                    startPoint: .top,
                    endPoint: .center
                )
            }
            .ignoresSafeArea()
        )
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(MenuBarTheme.borderSubtle, lineWidth: 0.5)
        )
        .shadow(color: .black.opacity(0.30), radius: 24, y: 8)
    }

    // MARK: - Top Bar

    private var topBar: some View {
        HStack(spacing: MenuBarTheme.space3) {
            HStack(spacing: MenuBarTheme.space2) {
                Image(nsImage: NSApp.applicationIconImage)
                    .resizable()
                    .frame(width: 22, height: 22)
                    .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))

                VStack(alignment: .leading, spacing: 0) {
                    HStack(spacing: 6) {
                        Text("Charge")
                            .font(.system(size: 13, weight: .semibold, design: .rounded))
                            .foregroundStyle(MenuBarTheme.textPrimary)
                        statusDot
                    }
                    lastRefreshLine
                }
            }

            Spacer(minLength: 0)

            refreshButton
        }
        .padding(.horizontal, MenuBarTheme.space5)
        .padding(.top, MenuBarTheme.space5)
        .padding(.bottom, MenuBarTheme.space3)
    }

    private var statusDot: some View {
        Circle()
            .fill(overallStatus.color)
            .frame(width: 6, height: 6)
    }

    @ViewBuilder
    private var lastRefreshLine: some View {
        if let lastRefresh = refreshCoordinator.lastRefreshTime {
            HStack(spacing: 4) {
                Text(L("Updated", "已更新"))
                    .font(.system(size: 9.5, weight: .medium))
                    .foregroundStyle(MenuBarTheme.textTertiary)
                RefreshableTimeView(
                    date: lastRefresh,
                    language: appState.language,
                    font: .system(size: 9.5, weight: .medium, design: .monospaced),
                    foregroundStyle: MenuBarTheme.textSecondary
                )
            }
        } else {
            Text(L("Not refreshed yet", "尚未刷新"))
                .font(.system(size: 9.5, weight: .medium))
                .foregroundStyle(MenuBarTheme.textTertiary)
        }
    }

    private var refreshButton: some View {
        Button {
            refreshCoordinator.refreshAllProviders()
        } label: {
            ZStack {
                if refreshCoordinator.isAnyRefreshInProgress {
                    SmallProgressView()
                        .frame(width: 12, height: 12)
                } else {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(MenuBarTheme.textPrimary)
                }
            }
            .frame(width: 26, height: 26)
            .background(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(MenuBarTheme.bgCard)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .strokeBorder(MenuBarTheme.borderDefault, lineWidth: 0.5)
            )
        }
        .buttonStyle(.plain)
        .help(L("Refresh all", "全部刷新"))
        .disabled(refreshCoordinator.isAnyRefreshInProgress)
    }

    // MARK: - Summary Strip

    private var summaryStrip: some View {
        let groups = quotaProviderGroups
        let totalAccounts = groups.reduce(0) { $0 + $1.accounts.count }
        let connected = groups.reduce(0) { $0 + $1.connectedCount }
        let criticalCount = refreshCoordinator.providers.filter { ($0.remainingPercent ?? 100) < 35 }.count

        return HStack(spacing: MenuBarTheme.space2) {
            summaryCell(
                value: "\(connected)/\(totalAccounts)",
                label: L("Connected", "已连接"),
                icon: "link",
                tint: MenuBarTheme.success
            )
            summaryCell(
                value: "\(groups.count)",
                label: L("Watched", "监控中"),
                icon: "scope",
                tint: MenuBarTheme.accent
            )
            summaryCell(
                value: "\(criticalCount)",
                label: L("Critical", "紧张"),
                icon: "exclamationmark.triangle.fill",
                tint: criticalCount > 0 ? MenuBarTheme.warning : MenuBarTheme.textTertiary
            )
        }
        .padding(.horizontal, MenuBarTheme.space5)
        .padding(.bottom, MenuBarTheme.space4)
    }

    private func summaryCell(value: String, label: String, icon: String, tint: Color) -> some View {
        HStack(spacing: MenuBarTheme.space2) {
            Image(systemName: icon)
                .font(.system(size: 9, weight: .semibold))
                .foregroundStyle(tint)
                .frame(width: 14, height: 14)
            VStack(alignment: .leading, spacing: 0) {
                Text(value)
                    .font(.system(size: 13, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(MenuBarTheme.textPrimary)
                Text(label)
                    .font(.system(size: 9, weight: .medium))
                    .foregroundStyle(MenuBarTheme.textTertiary)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, MenuBarTheme.space3)
        .padding(.vertical, MenuBarTheme.space3)
        .frame(maxWidth: .infinity)
        .background(MenuBarTheme.bgCard)
        .overlay(
            RoundedRectangle(cornerRadius: MenuBarTheme.radiusMd, style: .continuous)
                .strokeBorder(MenuBarTheme.borderSubtle, lineWidth: 0.5)
        )
        .clipShape(RoundedRectangle(cornerRadius: MenuBarTheme.radiusMd, style: .continuous))
    }

    // MARK: - Content (Live Quota)

    private var quotaProviderGroups: [ProviderAccountGroup] {
        appState.providerAccountGroups.filter { group in
            group.accounts.contains { $0.liveProvider?.category != "local-cost" }
        }
    }

    @ViewBuilder
    private var menuBarContent: some View {
        if refreshCoordinator.isLoading && refreshCoordinator.providers.isEmpty {
            loadingState
        } else if quotaProviderGroups.isEmpty {
            emptyState
        } else {
            ScrollView(.vertical, showsIndicators: false) {
                LazyVStack(spacing: MenuBarTheme.space3) {
                    sectionHeader(L("Live Quota", "实时配额"), icon: "gauge.with.dots.needle.bottom.50percent")
                    ForEach(quotaProviderGroups) { group in
                        MenuBarProviderSection(
                            group: group,
                            activationMessage: $activationMessage,
                            activationSuccess: $activationSuccess
                        )
                        .environmentObject(appState)
                    }
                }
                .padding(.horizontal, MenuBarTheme.space5)
                .padding(.top, MenuBarTheme.space3)
                .padding(.bottom, MenuBarTheme.space4)
            }
            .frame(maxHeight: 540)
            .overlay(alignment: .bottom) {
                if let message = activationMessage {
                    activationToast(message: message, success: activationSuccess)
                }
            }
        }
    }

    private var loadingState: some View {
        VStack(spacing: MenuBarTheme.space3) {
            SmallProgressView().frame(width: 22, height: 22)
            Text(L("Loading…", "加载中…"))
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(MenuBarTheme.textTertiary)
        }
        .frame(maxWidth: .infinity, minHeight: 160)
    }

    private var emptyState: some View {
        VStack(spacing: MenuBarTheme.space3) {
            Image(systemName: "tray")
                .font(.system(size: 26, weight: .light))
                .foregroundStyle(MenuBarTheme.textTertiary)
            Text(L("No providers", "暂无服务"))
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(MenuBarTheme.textSecondary)
            Text(L("Add one in Settings → Providers", "请到「设置 → 服务」添加"))
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(MenuBarTheme.textTertiary)
        }
        .frame(maxWidth: .infinity, minHeight: 160)
    }

    private func sectionHeader(_ title: String, icon: String) -> some View {
        HStack(spacing: 6) {
            Image(systemName: icon)
                .font(.system(size: 9, weight: .semibold))
                .foregroundStyle(MenuBarTheme.textTertiary)
            Text(title)
                .font(.system(size: 10, weight: .semibold))
                .tracking(0.4)
                .textCase(.uppercase)
                .foregroundStyle(MenuBarTheme.textTertiary)
            Spacer()
        }
    }

    // MARK: - Toast

    private func activationToast(message: String, success: Bool) -> some View {
        HStack(spacing: 6) {
            Image(systemName: success ? "checkmark.circle.fill" : "xmark.circle.fill")
                .foregroundStyle(success ? MenuBarTheme.success : MenuBarTheme.danger)
                .font(.system(size: 11, weight: .semibold))
            Text(message)
                .font(.system(size: 10.5, weight: .medium))
                .foregroundStyle(MenuBarTheme.textPrimary)
                .lineLimit(1)
        }
        .padding(.horizontal, MenuBarTheme.space4)
        .padding(.vertical, MenuBarTheme.space2 + 2)
        .background(MenuBarTheme.bgCard)
        .overlay(
            Capsule().strokeBorder(MenuBarTheme.borderDefault, lineWidth: 0.5)
        )
        .clipShape(Capsule())
        .shadow(color: .black.opacity(0.25), radius: 10, y: 4)
        .padding(.bottom, MenuBarTheme.space3)
        .transition(.move(edge: .bottom).combined(with: .opacity))
        .onAppear {
            DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
                withAnimation(.easeOut(duration: 0.25)) {
                    activationMessage = nil
                }
            }
        }
    }

    // MARK: - Cost & Usage

    @ViewBuilder
    private var costTrackingSection: some View {
        if !costFamilyProviders.isEmpty {
            VStack(alignment: .leading, spacing: MenuBarTheme.space3) {
                Divider()
                    .background(MenuBarTheme.borderSubtle)
                VStack(alignment: .leading, spacing: MenuBarTheme.space3) {
                    sectionHeader(L("Cost & Usage", "费用 · 用量"), icon: "creditcard.fill")
                    ForEach(costFamilyProviders) { item in
                        familyCostRow(item.providerId, summary: item.summary)
                    }
                }
                .padding(.horizontal, MenuBarTheme.space5)
                .padding(.vertical, MenuBarTheme.space4)
            }
        }
    }

    // MARK: - Footer

    private var footer: some View {
        HStack(spacing: MenuBarTheme.space2) {
            footerPrimaryButton(
                title: L("Open Dashboard", "打开仪表盘"),
                icon: "rectangle.grid.2x2",
                action: { openMainWindow(section: .dashboard) }
            )

            Spacer(minLength: 0)

            HStack(spacing: 6) {
                footerIconButton(icon: "arrow.clockwise", tooltip: L("Refresh", "刷新") + " (⌘R)") {
                    refreshCoordinator.refreshAllProviders()
                }
                footerIconButton(icon: "gear", tooltip: L("Settings", "设置") + " (⌘,)") {
                    openMainWindow(section: .settings)
                }
            }
        }
        .padding(.horizontal, MenuBarTheme.space4)
        .padding(.vertical, MenuBarTheme.space3)
        .background(MenuBarTheme.bgCard.opacity(0.5))
        .overlay(alignment: .top) {
            Rectangle().fill(MenuBarTheme.borderSubtle).frame(height: 0.5)
        }
    }

    private func footerPrimaryButton(title: String, icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: icon)
                    .font(.system(size: 10, weight: .semibold))
                Text(title)
                    .font(.system(size: 11, weight: .semibold))
            }
            .foregroundStyle(MenuBarTheme.textPrimary)
            .padding(.horizontal, MenuBarTheme.space3 + 2)
            .padding(.vertical, MenuBarTheme.space2)
            .background(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(MenuBarTheme.bgCardHigh)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .strokeBorder(MenuBarTheme.borderDefault, lineWidth: 0.5)
            )
        }
        .buttonStyle(.plain)
    }

    private func footerIconButton(icon: String, tooltip: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 10.5, weight: .semibold))
                .foregroundStyle(MenuBarTheme.textSecondary)
                .frame(width: 24, height: 24)
                .background(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(MenuBarTheme.bgCard)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .strokeBorder(MenuBarTheme.borderSubtle, lineWidth: 0.5)
                )
        }
        .buttonStyle(.plain)
        .help(tooltip)
    }

    // MARK: - Helpers

    private var overallStatus: OverallHealthStatus {
        let groups = appState.providerAccountGroups
        let providers = refreshCoordinator.providers
        let hasCritical = providers.contains { $0.status == .error }
        let hasWarning = providers.contains { ($0.remainingPercent ?? 100) < 35 }
        if hasCritical { return .critical }
        if hasWarning { return .warning }
        if groups.isEmpty && !refreshCoordinator.isLoading { return .idle }
        return .healthy
    }

    private func openMainWindow(section: AppSection) {
        if let appDelegate = NSApp.delegate as? AppDelegate {
            appDelegate.revealMainWindow(section: section)
        } else {
            appState.presentMainWindow(section: section)
        }
    }

    func formatCostCompact(_ usd: Double) -> String { MenuBarHelpers.formatCostCompact(usd) }

    // MARK: - Cost helpers (formerly MenuBarView+CostTracking)

    /// 一个家族的费用/用量数据。
    struct FamilyCost: Identifiable {
        let providerId: String
        let summary: CostSummary
        var id: String { providerId }
    }

    /// 有费用/用量数据的家族（Claude / Codex）及其 costSummary。
    var costFamilyProviders: [FamilyCost] {
        let providers = appState.localCostProviders(from: refreshCoordinator.providers)
        var result: [FamilyCost] = []
        if let summary = providers.first(where: { $0.baseProviderId == "claude" })?.costSummary {
            result.append(FamilyCost(providerId: "claude", summary: summary))
        }
        if let summary = providers.first(where: { $0.baseProviderId == "codex-cost" })?.costSummary {
            result.append(FamilyCost(providerId: "codex-cost", summary: summary))
        }
        return result
    }

    private func familyCostRow(_ providerId: String, summary: CostSummary) -> some View {
        let isCodex = providerId == "codex-cost"
        let tint = isCodex
            ? MenuBarTheme.accent(for: "codex")
            : MenuBarTheme.accent(for: "claude")
        return VStack(alignment: .leading, spacing: MenuBarTheme.space2) {
            HStack(spacing: MenuBarTheme.space2) {
                ProviderIconView(isCodex ? "codex" : "claude", size: 14)
                Text(isCodex ? "Codex" : "Claude Code")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(MenuBarTheme.textPrimary)
                Spacer()
            }

            HStack(spacing: MenuBarTheme.space2) {
                metricChip(L("Today", "今日"), cost: summary.today?.usd, tokens: summary.today?.tokens, tint: tint)
                metricChip(L("Month", "本月"), cost: summary.month?.usd, tokens: summary.month?.tokens, tint: tint)
                metricChip(L("Total", "总计"), cost: summary.overall?.usd, tokens: summary.overall?.tokens, tint: tint)
            }
        }
    }

    /// 单个周期的指标胶囊：内联「标签 · 费用 · 用量」。
    private func metricChip(_ label: String, cost: Double?, tokens: Int?, tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label)
                .font(.system(size: 9, weight: .medium))
                .tracking(0.3)
                .textCase(.uppercase)
                .foregroundStyle(MenuBarTheme.textTertiary)
            HStack(spacing: 4) {
                Text(formatCostCompact(cost ?? 0))
                    .font(.system(size: 12, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(tint)
                if let tokens, tokens > 0 {
                    Text("·")
                        .font(.system(size: 10))
                        .foregroundStyle(MenuBarTheme.textMuted)
                    Text(formatCompactNumber(Double(tokens)))
                        .font(.system(size: 10, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(MenuBarTheme.textSecondary)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, MenuBarTheme.space3)
        .padding(.vertical, MenuBarTheme.space2 + 1)
        .background(
            RoundedRectangle(cornerRadius: MenuBarTheme.radiusSm + 1, style: .continuous)
                .fill(MenuBarTheme.bgCard)
        )
        .overlay(
            RoundedRectangle(cornerRadius: MenuBarTheme.radiusSm + 1, style: .continuous)
                .strokeBorder(MenuBarTheme.borderSubtle, lineWidth: 0.5)
        )
    }
}

// MARK: - Overall Health Status

private enum OverallHealthStatus {
    case healthy, warning, critical, idle

    var color: Color {
        switch self {
        case .healthy:  return MenuBarTheme.success
        case .warning:  return MenuBarTheme.warning
        case .critical: return MenuBarTheme.danger
        case .idle:     return MenuBarTheme.textTertiary
        }
    }
}

#Preview {
    MenuBarView()
        .environmentObject(AppState.shared)
        .environmentObject(ProviderRefreshCoordinator.shared)
        .environmentObject(ProviderActivationManager.shared)
        .frame(width: 380, height: 700)
}
