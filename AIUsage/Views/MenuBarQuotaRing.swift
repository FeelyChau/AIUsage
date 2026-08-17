import SwiftUI
import QuotaBackend

// MARK: - 5h Ring (signature element)
// 菜单栏「工作终端」仪表盘的签名元素：环形进度条表示 5h 窗口剩余百分比，
// 弧尾紧贴重置时间。视觉重心居中、扫描成本最低，
// 不需要文字标签就能在远视野里识别 5h 窗口状态。
//
// 构造：使用 SwiftUI Circle + trim，配合 strokeStyle 让弧尾呈圆头。
// 弧长 = remainingPercent，底圈 = 10% 白（borderSubtle），前景圈 = 状态色。

struct MenuBarQuotaRing: View {
    let window: QuotaWindow           // 期望传入 5h Window；其他窗口 fallback
    let accent: Color                  // provider 强调色（用于较低时仍可识别）
    var size: CGFloat = 38
    var lineWidth: CGFloat = 4
    /// 耗尽预警配色开关（服务商页按 providerId 开启）：
    /// 开启后弧线/数字颜色按「剩余额度 vs 剩余时间」预测是否会用尽。
    var paceModeEnabled: Bool = false

    private var percent: Double {
        guard let r = window.remainingPercent else { return 0 }
        return min(max(r, 0), 100)
    }

    private var toneColor: Color {
        if window.remainingPercent == nil { return MenuBarTheme.textTertiary }
        if paceModeEnabled,
           let level = QuotaPaceEvaluator.level(
               remainingPercent: percent,
               windowLabel: window.label,
               resetAt: window.resetAt
           ) {
            return level.solidColor
        }
        return QuotaTone.color(for: percent)
    }

    private var resetDate: Date? {
        guard let raw = window.resetAt else { return nil }
        return SharedFormatters.parseISO8601(raw)
    }

    var body: some View {
        ZStack {
            // 底圈
            Circle()
                .stroke(MenuBarTheme.borderSubtle, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))

            // 进度弧
            if percent > 0 {
                Circle()
                    .trim(from: 0, to: percent / 100)
                    .stroke(toneColor, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .animation(.easeInOut(duration: 0.4), value: percent)
            }

            // 中心数字
            VStack(spacing: 0) {
                if window.remainingPercent == nil {
                    Image(systemName: "infinity")
                        .font(.system(size: size * 0.32, weight: .semibold))
                        .foregroundStyle(MenuBarTheme.textSecondary)
                } else {
                    Text("\(Int(percent))")
                        .font(.system(size: size * 0.36, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(toneColor)
                }
            }
        }
        .frame(width: size, height: size)
        .help(ringTooltip)
        .accessibilityLabel(Text(accessibilityLabel))
    }

    private var ringTooltip: String {
        let windowLabel = window.label
        if let raw = window.resetAt, let date = SharedFormatters.parseISO8601(raw) {
            let rel = resetRelativeText(to: date)
            return "\(windowLabel) · \(Int(percent))% · \(rel)"
        }
        return "\(windowLabel) · \(Int(percent))%"
    }

    private var accessibilityLabel: String {
        ringTooltip
    }

    private func resetRelativeText(to target: Date) -> String {
        let now = Date()
        let remaining = Int(target.timeIntervalSince(now))
        if remaining <= 0 { return "resets now" }

        let days = remaining / 86_400
        let hours = (remaining % 86_400) / 3_600
        let minutes = (remaining % 3_600) / 60

        if days > 0 { return "resets in \(days)d\(hours)h" }
        if hours > 0 { return "resets in \(hours)h\(minutes)m" }
        if minutes > 0 { return "resets in \(minutes)m" }
        return "resets in <1m"
    }
}

// MARK: - Reset pill (辅助)
/// 单行胶囊：「resets 14:32」紧凑格式。用于卡片角标。
struct ResetPill: View {
    let resetAt: String?
    var compact: Bool = true

    private var date: Date? {
        guard let raw = resetAt else { return nil }
        return SharedFormatters.parseISO8601(raw)
    }

    private var text: String? {
        guard let date else { return nil }
        let rel = relative(to: date)
        let abs = absoluteText(for: date)
        return compact ? rel : "\(rel) · \(abs)"
    }

    var body: some View {
        if let text {
            HStack(spacing: 3) {
                Image(systemName: "arrow.counterclockwise")
                    .font(.system(size: 8, weight: .semibold))
                Text(text)
                    .font(.system(size: 9.5, weight: .medium, design: .rounded))
                    .monospacedDigit()
            }
            .foregroundStyle(MenuBarTheme.textTertiary)
            .padding(.horizontal, 6)
            .padding(.vertical, 2.5)
            .background(MenuBarTheme.bgPill)
            .clipShape(Capsule(style: .continuous))
        }
    }

    private func relative(to target: Date) -> String {
        let remaining = Int(target.timeIntervalSince(Date()))
        if remaining <= 0 { return "resets now" }
        let days = remaining / 86_400
        let hours = (remaining % 86_400) / 3_600
        let minutes = (remaining % 3_600) / 60
        if days > 0 { return "\(days)d\(hours)h" }
        if hours > 0 { return "\(hours)h\(minutes)m" }
        if minutes > 0 { return "\(minutes)m" }
        return "<1m"
    }

    private func absoluteText(for date: Date) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "MM-dd HH:mm"
        formatter.timeZone = .current
        return formatter.string(from: date)
    }
}
