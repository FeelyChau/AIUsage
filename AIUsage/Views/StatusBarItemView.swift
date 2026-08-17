import SwiftUI
import QuotaBackend

// MARK: - Status Bar Item View
// Compact menu bar item: provider icon + quota percent (color) + cost / token metric.
// Popover window (MenuBarView) is the detailed dashboard.
// Embedded via NSHostingView in AppDelegate.setupMenuBar().

struct StatusBarItemView: View {
    @ObservedObject var appState: AppState
    @ObservedObject var settings: AppSettings

    static let recommendedMaxAccounts = 4

    private var displayMode: MenuBarDisplayMode { settings.menuBarDisplayMode }
    private var metricType: MenuBarMetricType { settings.menuBarMetricType }
    private var pinnedQuotaIds: Set<String> { settings.menuBarPinnedQuotaAccountIds }
    private var pinnedCostIds: Set<String> { settings.menuBarPinnedCostSourceIds }

    private var items: [StatusBarMetricItem] {
        var result: [StatusBarMetricItem] = []

        if metricType.showsQuota {
            result.append(contentsOf: quotaItems)
        }
        if metricType.showsCost {
            result.append(contentsOf: costItems)
        }

        return result
    }

    private var quotaItems: [StatusBarMetricItem] {
        let groups = appState.providerAccountGroups
        var all: [StatusBarMetricItem] = []

        for group in groups {
            for entry in group.accounts where entry.isConnected {
                guard let provider = entry.liveProvider,
                      provider.category != "local-cost" else { continue }

                // 优先取 5h 窗口的剩余百分比；找不到 5h 窗口时回退到 provider 顶层的 remainingPercent。
                // 5h / 重置时间等细节仅在点击弹出的 popover 仪表盘里展示——状态栏保持紧凑。
                let window = provider.windows.first { $0.label == "5h Window" }
                let quota = window?.remainingPercent ?? provider.remainingPercent ?? 0

                // 耗尽预警配色：按「剩余额度 vs 剩余时间」预测是否会用尽。
                let paceLevel: QuotaPaceLevel? = settings.isQuotaPaceColorEnabled(providerId: group.providerId)
                    ? QuotaPaceEvaluator.level(
                        remainingPercent: quota,
                        windowLabel: window?.label ?? statusBarPaceWindowLabel(for: provider, percent: quota),
                        resetAt: window?.resetAt ?? provider.nextResetAt
                    )
                    : nil

                all.append(StatusBarMetricItem(
                    id: entry.id,
                    providerId: group.providerId,
                    kind: .quota(percent: quota, paceLevel: paceLevel),
                    icon: nil
                ))
            }
        }

        if pinnedQuotaIds.isEmpty { return [] }
        return all.filter { pinnedQuotaIds.contains($0.id) }
    }

    /// 无 5h 窗口时，找到拥有当前展示百分比的窗口标签，供耗尽预警配色推断窗口时长。
    private func statusBarPaceWindowLabel(for provider: ProviderData, percent: Double) -> String? {
        let candidates = provider.windows.filter { $0.remainingPercent != nil }
        return candidates.first { $0.remainingPercent == percent }?.label
            ?? candidates.first?.label
    }

    private var costItems: [StatusBarMetricItem] {
        let groups = appState.providerAccountGroups
        var all: [StatusBarMetricItem] = []

        for group in groups {
            for entry in group.accounts where entry.isConnected {
                guard entry.liveProvider?.category == ProviderCategory.localCost else { continue }
                guard pinnedCostIds.contains(entry.id) else { continue }
                guard let summary = entry.liveProvider?.costSummary else { continue }

                let config = settings.costSourceConfig(for: entry.id)
                guard let kind = costKindFromSummary(summary: summary, config: config) else { continue }

                all.append(StatusBarMetricItem(
                    id: entry.id,
                    providerId: group.providerId,
                    kind: kind,
                    icon: nil
                ))
            }
        }

        return all
    }

    private func costKindFromSummary(summary: CostSummary, config: MenuBarCostSourceConfig) -> StatusBarMetricItem.Kind? {
        let period: CostPeriod?
        switch config.period {
        case .today:   period = summary.today
        case .week:    period = summary.week
        case .month:   period = summary.month
        case .overall: period = summary.overall
        }
        guard let period else { return nil }
        switch config.metric {
        case .cost:   return .cost(period.usd)
        case .tokens:
            guard let tokens = period.tokens else { return nil }
            return .tokens(tokens)
        }
    }

    var body: some View {
        if items.isEmpty {
            fallbackIcon
        } else {
            HStack(spacing: 4) {
                ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                    if index > 0 { statusBarDivider }
                    statusBarEntry(item)
                }
            }
            .fixedSize()
        }
    }

    // MARK: - Subviews

    private var fallbackIcon: some View {
        Image(systemName: "chart.bar.fill")
            .font(.system(size: 15))
    }

    private var statusBarDivider: some View {
        Rectangle()
            .fill(Color.primary.opacity(0.2))
            .frame(width: 1, height: 14)
            .padding(.horizontal, 2)
    }

    @ViewBuilder
    private func statusBarEntry(_ item: StatusBarMetricItem) -> some View {
        HStack(spacing: 4) {
            if displayMode != .metricOnly {
                if let icon = item.icon {
                    Image(systemName: icon)
                        .font(.system(size: 13))
                } else {
                    StatusBarProviderIcon(providerId: item.providerId, size: 16)
                }
            }

            if displayMode != .iconOnly {
                switch item.kind {
                case .quota(let quota, let paceLevel):
                    Text("\(Int(quota))%")
                        .font(.system(size: 12.5, weight: .semibold, design: .rounded))
                        .foregroundStyle(quotaColor(quota, paceLevel: paceLevel))
                case .cost(let cost):
                    Text(formatCostCompact(cost))
                        .font(.system(size: 12.5, weight: .semibold, design: .rounded))
                        .foregroundStyle(.orange)
                case .tokens(let tokens):
                    Text(formatCompactNumber(Double(tokens)))
                        .font(.system(size: 12.5, weight: .semibold, design: .rounded))
                        .foregroundStyle(.purple)
                }
            }
        }
    }

    // MARK: - Helpers

    private func quotaColor(_ percent: Double, paceLevel: QuotaPaceLevel? = nil) -> Color {
        if let paceLevel {
            return paceLevel.solidColor
        }
        if percent >= 70 { return Color(red: 0.15, green: 0.78, blue: 0.40) }
        if percent >= 35 { return Color(red: 0.96, green: 0.64, blue: 0.18) }
        return Color(red: 0.92, green: 0.25, blue: 0.28)
    }

    private func formatCostCompact(_ usd: Double) -> String {
        formatCurrencyCompact(usd)
    }
}

// MARK: - Data

private struct StatusBarMetricItem: Identifiable {
    let id: String
    let providerId: String
    let kind: Kind
    let icon: String?

    enum Kind {
        case quota(percent: Double, paceLevel: QuotaPaceLevel?)
        case cost(Double)
        case tokens(Int)
    }
}

// MARK: - Status Bar Provider Icon

struct StatusBarProviderIcon: View {
    let providerId: String
    let size: CGFloat

    private var assetName: String {
        switch providerId {
        case "codex": return "codex"
        default: return providerId
        }
    }

    private var fallbackSymbol: String {
        switch providerId {
        case "antigravity": return "atom"
        case "claude":      return "sparkles"
        case "cursor":      return "cursorarrow.rays"
        case "gemini":      return "star.fill"
        case "kimi":        return "moon.stars.fill"
        case "kiro":        return "cloud.fill"
        case "codex", "codex-cost": return "brain.head.profile"
        case "glm":         return "g.circle.fill"
        case "droid":       return "cpu"
        case "minimax":     return "m.circle.fill"
        case "warp":        return "terminal"
        case "zai":         return "z.circle.fill"
        default:            return "cube.fill"
        }
    }

    var body: some View {
        Group {
            if let img = NSImage(named: assetName) {
                Image(nsImage: img)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
            } else {
                Image(systemName: fallbackSymbol)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .foregroundStyle(accentColor)
            }
        }
        .frame(width: size, height: size)
    }

    private var accentColor: Color {
        MenuBarTheme.accent(for: providerId)
    }
}
