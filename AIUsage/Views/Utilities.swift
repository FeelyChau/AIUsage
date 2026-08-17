import Foundation
import SwiftUI
import Combine
import QuotaBackend

// MARK: - Global Time Manager (单例，所有 View 共享一个 Timer)
// Relative time display is minute-granularity; 30s refresh is sufficient.

class GlobalTimeManager: ObservableObject {
    static let shared = GlobalTimeManager()

    @Published var currentTime = Date()
    private var timer: AnyCancellable?
    private var activeViewCount = 0

    private init() {}

    func startIfNeeded() {
        activeViewCount += 1
        if timer == nil {
            timer = Timer.publish(every: 30, on: .main, in: .common)
                .autoconnect()
                .sink { [weak self] time in
                    self?.currentTime = time
                }
        }
    }

    func stopIfNeeded() {
        activeViewCount -= 1
        if activeViewCount <= 0 {
            timer?.cancel()
            timer = nil
            activeViewCount = 0
        }
    }
}

// MARK: - Refreshable Time Views

struct RefreshableTimeView: View {
    let date: Date
    let language: String
    let font: Font
    let foregroundStyle: Color

    @ObservedObject private var timeManager = GlobalTimeManager.shared

    init(date: Date, language: String, font: Font = .caption2, foregroundStyle: Color = .secondary) {
        self.date = date
        self.language = language
        self.font = font
        self.foregroundStyle = foregroundStyle
    }

    private var formattedTime: String {
        _ = timeManager.currentTime
        return formatRefreshTimestamp(date, language: language)
    }

    var body: some View {
        Text(formattedTime)
            .font(font)
            .foregroundStyle(foregroundStyle)
            .onAppear {
                timeManager.startIfNeeded()
            }
            .onDisappear {
                timeManager.stopIfNeeded()
            }
    }
}

// MARK: - Shared Formatting Utilities

func formatRelativeTime(_ isoString: String, language: String) -> String {
    guard let date = parseISO8601(isoString) else { return "" }
    let interval = Date().timeIntervalSince(date)
    let isZh = language == "zh"

    if interval < 60 {
        return isZh ? "刚刚" : "Just now"
    } else if interval < 3600 {
        let minutes = Int(interval / 60)
        return isZh ? "\(minutes) 分钟前" : "\(minutes)m ago"
    } else if interval < 86400 {
        let hours = Int(interval / 3600)
        return isZh ? "\(hours) 小时前" : "\(hours)h ago"
    } else {
        let days = Int(interval / 86400)
        return isZh ? "\(days) 天前" : "\(days)d ago"
    }
}

func formatRelativeTimeFromDate(_ date: Date, language: String) -> String {
    let isZh = language == "zh"
    return isZh
        ? "最近活跃 \(date.formatted(.relative(presentation: .named)))"
        : "Last seen \(date.formatted(.relative(presentation: .named)))"
}

func formatRefreshTimestamp(_ date: Date, language: String) -> String {
    let locale = Locale(identifier: language == "zh" ? "zh_CN" : "en_US_POSIX")
    let clock = DateFormat.formatter("HH:mm:ss", timeZone: .current, locale: locale).string(from: date)
    return "\(formatRelativeRefreshTime(date, language: language)) · \(clock)"
}

func formatRefreshTimestamp(_ isoString: String, language: String) -> String {
    guard let date = parseISO8601(isoString) else { return "" }
    return formatRefreshTimestamp(date, language: language)
}

func formatRelativeRefreshTime(_ date: Date, language: String) -> String {
    let interval = max(0, Date().timeIntervalSince(date))
    let isZh = language == "zh"

    if interval < 60 {
        return isZh ? "刚刚" : "Just now"
    } else if interval < 3600 {
        let minutes = Int(interval / 60)
        return isZh ? "\(minutes) 分钟前" : "\(minutes)m ago"
    } else if interval < 86400 {
        let hours = Int(interval / 3600)
        return isZh ? "\(hours) 小时前" : "\(hours)h ago"
    } else {
        let days = Int(interval / 86400)
        return isZh ? "\(days) 天前" : "\(days)d ago"
    }
}

private enum CurrencyDisplayConstants {
    /// Approximate USD/CNY rate for display purposes only. Not used for actual billing.
    /// Users configure pricing in their preferred currency per node.
    static let approximateUsdToCnyRate: Double = 7.3
}

private enum NumberFormatterCache {
    static func currencyFormatter(symbol: String, fractionDigits: Int) -> NumberFormatter {
        let key = "Charge.CurrencyFormatter.\(symbol).\(fractionDigits)"
        if let formatter = Thread.current.threadDictionary[key] as? NumberFormatter {
            return formatter
        }

        let formatter = NumberFormatter()
        formatter.numberStyle = .currency
        formatter.currencySymbol = symbol
        formatter.minimumFractionDigits = fractionDigits
        formatter.maximumFractionDigits = fractionDigits
        Thread.current.threadDictionary[key] = formatter
        return formatter
    }

    static func decimalFormatter() -> NumberFormatter {
        let key = "Charge.DecimalFormatter"
        if let formatter = Thread.current.threadDictionary[key] as? NumberFormatter {
            return formatter
        }

        let formatter = NumberFormatter()
        formatter.numberStyle = .decimal
        Thread.current.threadDictionary[key] = formatter
        return formatter
    }
}

func formatCurrency(_ value: Double) -> String {
    let displayCurrency = UserDefaults.standard.string(forKey: DefaultsKey.displayCurrency) ?? "USD"

    let displayValue = displayCurrency == "CNY" ? value * CurrencyDisplayConstants.approximateUsdToCnyRate : value
    let symbol = displayCurrency == "CNY" ? "¥" : "$"

    // 智能精度：精确为 0 → "$0"；极小额（>0 且 <0.01）→ "<$0.01"（不再堆四位 0）；其余统一 2 位。
    if displayValue < 0.000_000_1 {
        return "\(symbol)0"
    }
    if displayValue < 0.01 {
        return "<\(symbol)0.01"
    }
    let formatter = NumberFormatterCache.currencyFormatter(symbol: symbol, fractionDigits: 2)
    return formatter.string(from: NSNumber(value: displayValue)) ?? "\(symbol)0.00"
}

/// 紧凑费用格式（菜单栏 / 状态栏图标用）：跟随「显示货币」做 USD→CNY 近似换算并换符号，
/// 同时保留紧凑档位（<1 两位、<100 一位、其余整数），兼顾省空间与币种一致。
func formatCurrencyCompact(_ usd: Double) -> String {
    let isCNY = (UserDefaults.standard.string(forKey: DefaultsKey.displayCurrency) ?? "USD") == "CNY"
    let symbol = isCNY ? "¥" : "$"
    let value = isCNY ? usd * CurrencyDisplayConstants.approximateUsdToCnyRate : usd
    if value <= 0 { return "\(symbol)0" }
    if value < 1 { return String(format: "\(symbol)%.2f", value) }
    if value < 100 { return String(format: "\(symbol)%.1f", value) }
    return String(format: "\(symbol)%.0f", value)
}

extension Int {
    func clamped(to range: ClosedRange<Int>, fallback: Int) -> Int {
        if self == 0 { return fallback }
        return Swift.min(Swift.max(self, range.lowerBound), range.upperBound)
    }
}

func formatCompactNumber(_ value: Double) -> String {
    if value >= 1_000_000_000 { return String(format: "%.1fB", value / 1_000_000_000) }
    if value >= 1_000_000 { return String(format: "%.1fM", value / 1_000_000) }
    if value >= 1_000 { return String(format: "%.1fK", value / 1_000) }
    return String(format: "%.0f", value)
}

func formatNumber(_ value: Int) -> String {
    let formatter = NumberFormatterCache.decimalFormatter()
    return formatter.string(from: NSNumber(value: value)) ?? "\(value)"
}

func stablePaletteIndex(for value: String, paletteCount: Int) -> Int {
    guard paletteCount > 0 else { return 0 }

    let hash = value.unicodeScalars.reduce(5381) { partial, scalar in
        ((partial << 5) &+ partial) &+ Int(scalar.value)
    }

    return abs(hash) % paletteCount
}

struct StatsLegendChip: View {
    let color: Color
    let title: String
    let value: String?

    init(color: Color, title: String, value: String? = nil) {
        self.color = color
        self.title = title
        self.value = value
    }

    var body: some View {
        HStack(spacing: 8) {
            Circle()
                .fill(color)
                .frame(width: 8, height: 8)

            Text(title)
                .font(.caption.weight(.medium))
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)

            if let value, !value.isEmpty {
                Text(value)
                    .font(.caption2.weight(.semibold).monospacedDigit())
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(
            RoundedRectangle(cornerRadius: 10)
                .fill(Color.primary.opacity(0.05))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10)
                .stroke(Color.primary.opacity(0.06), lineWidth: 1)
        )
    }
}

func parseISO8601(_ value: String) -> Date? {
    SharedFormatters.parseISO8601(value)
}

// MARK: - Quota Pace Coloring（“是否会用尽”配色模式）
// 颜色不再只看剩余额度绝对值，而是比较「剩余额度 % vs 剩余时间 %」：
//   绿色 safe     —— 额度消耗不快于时间流逝，撑得到窗口重置（含 100% 满额）
//   黄色 warning  —— 额度落后时间 ≤ 10 个百分点，勉强撑到，注意用量
//   红色 critical —— 额度落后时间 > 10 个百分点，按当前节奏会在重置前用尽
// 由服务商页的开关按 providerId 启用；无法评估（无重置时间/未知窗口时长）时回退常规配色。

enum QuotaPaceLevel {
    case safe
    case warning
    case critical

    /// 单色（与 QuotaTone / riskColor 同一调色板，保持视觉一致）
    var solidColor: Color {
        switch self {
        case .safe:     return Color(red: 0.15, green: 0.78, blue: 0.40)
        case .warning:  return Color(red: 0.96, green: 0.64, blue: 0.18)
        case .critical: return Color(red: 0.92, green: 0.25, blue: 0.28)
        }
    }

    /// 渐变对（与卡片语义渐变同一调色板）
    var gradientColors: [Color] {
        switch self {
        case .safe:
            return [Color(red: 0.37, green: 0.94, blue: 0.62), Color(red: 0.11, green: 0.74, blue: 0.39)]
        case .warning:
            return [Color(red: 1.00, green: 0.84, blue: 0.34), Color(red: 0.96, green: 0.56, blue: 0.17)]
        case .critical:
            return [Color(red: 1.00, green: 0.54, blue: 0.28), Color(red: 0.90, green: 0.20, blue: 0.29)]
        }
    }
}

enum QuotaPaceEvaluator {

    /// 额度落后时间多少个百分点仍算“勉强撑到”（黄色）。
    static let warningGapPercent = 10.0

    /// 从窗口标签推断窗口总时长（秒）。识别不了的标签返回 nil（调用方回退常规配色）。
    static func windowDuration(forLabel label: String?) -> TimeInterval? {
        guard let label, !label.isEmpty else { return nil }
        let lower = label.lowercased()
        if lower.contains("5h") || lower.contains("5 h") || lower.contains("5-hour") {
            return 5 * 3600
        }
        if lower.contains("week") { return 7 * 86_400 }
        if lower.contains("month") { return 30 * 86_400 }
        if lower.contains("day") || lower.contains("daily") { return 86_400 }
        return nil
    }

    /// 计算耗尽预测档位。返回 nil 表示无法评估（缺重置时间 / 未知窗口时长 / 窗口已过期）。
    static func level(
        remainingPercent: Double,
        windowLabel: String?,
        resetAt: String?,
        now: Date = Date()
    ) -> QuotaPaceLevel? {
        guard let resetAt, let resetDate = parseISO8601(resetAt) else { return nil }
        guard let duration = windowDuration(forLabel: windowLabel), duration > 0 else { return nil }

        let timeRemaining = resetDate.timeIntervalSince(now)
        guard timeRemaining > 0 else { return nil }

        let timePercent = min(max(timeRemaining / duration * 100, 0), 100)
        let quotaPercent = min(max(remainingPercent, 0), 100)
        let gap = quotaPercent - timePercent

        if gap >= 0 { return .safe }
        if gap >= -warningGapPercent { return .warning }
        return .critical
    }
}

func membershipBadgeTint(for label: String?) -> Color {
    guard let label = label?.trimmingCharacters(in: .whitespacesAndNewlines),
          !label.isEmpty else {
        return Color(red: 0.55, green: 0.60, blue: 0.68)
    }

    let normalized = label.lowercased()

    if normalized.contains("enterprise") {
        return Color(red: 0.78, green: 0.25, blue: 0.34)
    }
    if normalized.contains("business") || normalized.contains("team") {
        return Color(red: 0.85, green: 0.61, blue: 0.15)
    }
    if normalized.contains("ultra") || normalized.contains("max") || normalized.contains("premium") {
        return Color(red: 0.73, green: 0.32, blue: 0.88)
    }
    if normalized.contains("pro") {
        return Color(red: 0.16, green: 0.74, blue: 0.46)
    }
    if normalized.contains("plus") {
        return Color(red: 0.36, green: 0.47, blue: 0.98)
    }
    if normalized.contains("hobby") {
        return Color(red: 0.17, green: 0.70, blue: 0.72)
    }
    if normalized.contains("free") {
        return Color(red: 0.55, green: 0.60, blue: 0.68)
    }
    if normalized.contains("local") {
        return Color(red: 0.42, green: 0.49, blue: 0.58)
    }

    return Color(red: 0.39, green: 0.60, blue: 0.93)
}

func preferredAccountIdentityLabel(_ candidates: [String?], excluding excluded: String? = nil) -> String? {
    let normalizedExcluded = excluded?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfBlank
    let cleaned = candidates.compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfBlank }

    guard !cleaned.isEmpty else { return nil }

    let prioritized = (cleaned.first { $0.contains("@") } ?? cleaned.first)
        .flatMap { label in
            label == normalizedExcluded ? nil : label
        }

    if let prioritized {
        return prioritized
    }

    return cleaned.first { $0 != normalizedExcluded }
}

func accountIdentityIcon(for _: String?) -> String {
    "person.crop.circle"
}
