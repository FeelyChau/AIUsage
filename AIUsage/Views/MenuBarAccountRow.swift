import SwiftUI
import QuotaBackend

// MARK: - Account Row
// 菜单栏单个账号行：左侧 5h Ring（签名元素） + 邮箱/会员/账户标签 +
// 右侧操作（Active 徽章 / Switch 按钮）+ 重置倒计时角标。

struct MenuBarAccountRow: View {
    let entry: ProviderAccountEntry
    let providerId: String
    let accentColor: Color
    @Binding var activationMessage: String?
    @Binding var activationSuccess: Bool
    @EnvironmentObject var appState: AppState
    @EnvironmentObject var activationManager: ProviderActivationManager
    @ObservedObject private var settings = AppSettings.shared
    @State private var isHovered = false

    private var isActive: Bool { activationManager.isActiveAccount(entry) }
    private var canActivate: Bool { activationManager.canActivateProvider(providerId) && !isActive }
    private var isCostProvider: Bool { entry.liveProvider?.category == ProviderCategory.localCost }
    private var costMonthUsd: Double? { entry.liveProvider?.costSummary?.month?.usd }
    private var windows: [QuotaWindow] { entry.liveProvider?.windows ?? [] }
    private var fiveHourWindow: QuotaWindow? { windows.first { $0.label == "5h Window" } }
    private var primaryRemainingPercent: Double? { entry.liveProvider?.remainingPercent }

    private var isPinnedToStatusBar: Bool {
        if isCostProvider {
            return settings.menuBarPinnedCostSourceIds.contains(entry.id)
        }
        return settings.menuBarPinnedQuotaAccountIds.contains(entry.id)
    }

    private var primaryLabel: String {
        if let email = entry.accountEmail, !email.isEmpty { return email }
        if let name = entry.accountDisplayName, !name.isEmpty { return name }
        return entry.providerTitle
    }

    private var secondaryLabel: String? {
        if let note = entry.accountNote?.nilIfBlank {
            return note
        }
        return nil
    }

    private var membershipBadge: String? {
        entry.liveProvider?.membershipLabel?.nilIfBlank
    }

    var body: some View {
        HStack(alignment: .center, spacing: MenuBarTheme.space4) {
            // 5h Ring（签名元素）或成本图标
            if isCostProvider {
                costIcon
            } else if let window = fiveHourWindow {
                MenuBarQuotaRing(
                    window: window,
                    accent: accentColor,
                    size: 38,
                    lineWidth: 4,
                    paceModeEnabled: settings.isQuotaPaceColorEnabled(providerId: providerId)
                )
            } else if let percent = primaryRemainingPercent {
                // 没有 5h 窗口的 provider（如 Warp/Kiro）—— 退化为单百分比圆形指示
                fallbackPercentBadge(percent: percent)
            } else {
                statusBadge
            }

            // 主体：标签 + 副信息 + 重置角标
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 5) {
                    Text(primaryLabel)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(MenuBarTheme.textPrimary)
                        .lineLimit(1)

                    if let badge = membershipBadge {
                        membershipPill(badge)
                    }

                    if isPinnedToStatusBar {
                        Image(systemName: "pin.fill")
                            .font(.system(size: 8, weight: .semibold))
                            .foregroundStyle(accentColor.opacity(0.7))
                            .rotationEffect(.degrees(45))
                    }
                }

                if let secondary = secondaryLabel {
                    Text(secondary)
                        .font(.system(size: 9.5, weight: .medium))
                        .foregroundStyle(MenuBarTheme.textTertiary)
                        .lineLimit(1)
                }

                if !isCostProvider, let window = fiveHourWindow {
                    ResetPill(resetAt: window.resetAt, compact: true)
                }
            }

            Spacer(minLength: 0)

            // 右侧：Active 徽章 / Switch 按钮 / 成本数字
            trailingAccessory
        }
        .padding(.horizontal, MenuBarTheme.space3 + 2)
        .padding(.vertical, MenuBarTheme.space3)
        .background(
            RoundedRectangle(cornerRadius: MenuBarTheme.radiusMd, style: .continuous)
                .fill(rowBackground)
        )
        .overlay(
            RoundedRectangle(cornerRadius: MenuBarTheme.radiusMd, style: .continuous)
                .strokeBorder(isPinnedToStatusBar ? accentColor.opacity(0.28) : MenuBarTheme.borderSubtle, lineWidth: 0.5)
        )
        .onHover { isHovered = $0 }
        .onTapGesture { if canActivate { performActivation() } }
        .contextMenu { pinContextMenu }
    }

    // MARK: - Trailing

    @ViewBuilder
    private var trailingAccessory: some View {
        if isCostProvider, let usd = costMonthUsd {
            VStack(alignment: .trailing, spacing: 0) {
                Text(MenuBarHelpers.formatCostCompact(usd))
                    .font(.system(size: 13, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(MenuBarTheme.accent)
                Text(L("this month", "本月"))
                    .font(.system(size: 8.5, weight: .medium))
                    .foregroundStyle(MenuBarTheme.textTertiary)
            }
        } else if isActive && activationManager.canActivateProvider(providerId) {
            activePill
        } else if canActivate {
            switchButton
        }
    }

    private var costIcon: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(MenuBarTheme.bgCard)
                .frame(width: 38, height: 38)
            Image(systemName: "creditcard.fill")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(MenuBarTheme.accent)
        }
        .overlay(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .strokeBorder(MenuBarTheme.borderSubtle, lineWidth: 0.5)
        )
    }

    private var statusBadge: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(MenuBarTheme.bgCard)
                .frame(width: 38, height: 38)
            Circle()
                .fill(entry.isConnected ? MenuBarTheme.success : MenuBarTheme.textMuted)
                .frame(width: 8, height: 8)
        }
        .overlay(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .strokeBorder(MenuBarTheme.borderSubtle, lineWidth: 0.5)
        )
    }

    private func fallbackPercentBadge(percent: Double) -> some View {
        let tone: Color = {
            if settings.isQuotaPaceColorEnabled(providerId: providerId),
               let live = entry.liveProvider,
               let window = live.windows.first(where: { $0.remainingPercent != nil }),
               let level = QuotaPaceEvaluator.level(
                   remainingPercent: percent,
                   windowLabel: window.label,
                   resetAt: window.resetAt
               ) {
                return level.solidColor
            }
            return QuotaTone.color(for: percent)
        }()
        return ZStack {
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(MenuBarTheme.bgCard)
                .frame(width: 38, height: 38)
            VStack(spacing: 0) {
                Text("\(Int(percent))")
                    .font(.system(size: 14, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(tone)
                Text("%")
                    .font(.system(size: 8, weight: .semibold))
                    .foregroundStyle(MenuBarTheme.textTertiary)
            }
        }
        .overlay(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .strokeBorder(MenuBarTheme.borderSubtle, lineWidth: 0.5)
        )
    }

    // MARK: - Membership pill

    private func membershipPill(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 8, weight: .bold, design: .rounded))
            .tracking(0.3)
            .textCase(.uppercase)
            .foregroundStyle(.white)
            .padding(.horizontal, 5)
            .padding(.vertical, 1.5)
            .background(MenuBarTheme.accent.opacity(0.85))
            .clipShape(Capsule(style: .continuous))
    }

    private var activePill: some View {
        HStack(spacing: 3) {
            Circle()
                .fill(MenuBarTheme.success)
                .frame(width: 5, height: 5)
            Text(L("Active", "活跃"))
                .font(.system(size: 9, weight: .bold, design: .rounded))
                .tracking(0.3)
                .textCase(.uppercase)
                .foregroundStyle(MenuBarTheme.success)
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 3)
        .background(
            Capsule(style: .continuous)
                .fill(MenuBarTheme.success.opacity(0.14))
        )
    }

    private var switchButton: some View {
        Button {
            performActivation()
        } label: {
            Text(L("Switch", "切换"))
                .font(.system(size: 9.5, weight: .semibold))
                .foregroundStyle(accentColor)
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(
                    Capsule(style: .continuous)
                        .fill(accentColor.opacity(0.16))
                )
        }
        .buttonStyle(.plain)
    }

    // MARK: - Background / actions

    private var rowBackground: Color {
        if isHovered {
            return MenuBarTheme.bgCardHigh
        }
        if isPinnedToStatusBar {
            return accentColor.opacity(0.06)
        }
        return MenuBarTheme.bgCard
    }

    @ViewBuilder
    private var pinContextMenu: some View {
        Button {
            togglePin()
        } label: {
            if isPinnedToStatusBar {
                Label(L("Unpin from Menu Bar", "从菜单栏取消固定"), systemImage: "pin.slash")
            } else {
                Label(L("Pin to Menu Bar", "固定到菜单栏"), systemImage: "pin")
            }
        }
    }

    private func togglePin() {
        if isCostProvider {
            var ids = settings.menuBarPinnedCostSourceIds
            if ids.contains(entry.id) { ids.remove(entry.id) } else { ids.insert(entry.id) }
            settings.menuBarPinnedCostSourceIds = ids
        } else {
            var ids = settings.menuBarPinnedQuotaAccountIds
            if ids.contains(entry.id) { ids.remove(entry.id) } else { ids.insert(entry.id) }
            settings.menuBarPinnedQuotaAccountIds = ids
        }
    }

    private func performActivation() {
        do {
            try activationManager.activateAccount(entry: entry)
            withAnimation(.easeInOut(duration: 0.3)) {
                activationSuccess = true
                activationMessage = L("Switched to ", "已切换至 ") + primaryLabel
            }
        } catch {
            withAnimation(.easeInOut(duration: 0.3)) {
                activationSuccess = false
                activationMessage = L("Switch failed", "切换失败")
            }
        }
    }
}
