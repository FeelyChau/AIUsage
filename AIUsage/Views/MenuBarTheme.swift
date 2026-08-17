import SwiftUI

// MARK: - Menu Bar Theme
// 设计目标：开发者点击状态栏弹出的"工作终端"——
//   • 深色基底（不是纯黑，而是 #121214 的"工作台面板"灰）
//   • 4 级文字层次：primary / secondary / tertiary / muted
//   • 边框只用 6% / 10% / 18% 白三档（按重要性递增）
//   • 单色调：每个 provider 一个强调色；状态色去饱和度
//   • 字体：标题 rounded semibold、正文 system、计数 tabular monospaced
// 任何变更需要同时更新：颜色、文字、间距、圆角——保持系统一致性。

enum MenuBarTheme {

    // MARK: - Surfaces (层级化表面)
    static let bgRoot     = Color(red: 0.07, green: 0.07, blue: 0.08)   // #121214 — popover 根底
    static let bgCard     = Color(red: 0.10, green: 0.10, blue: 0.11)   // #19191C — 卡片
    static let bgCardHigh = Color(red: 0.14, green: 0.14, blue: 0.16)   // #232329 — 卡片高亮/hover
    static let bgPill     = Color.white.opacity(0.05)                  // 行内胶囊

    // MARK: - Borders
    static let borderSubtle  = Color.white.opacity(0.06)
    static let borderDefault = Color.white.opacity(0.10)
    static let borderEmphasis = Color.white.opacity(0.18)

    // MARK: - Text hierarchy
    static let textPrimary   = Color(red: 0.96, green: 0.96, blue: 0.97)  // #F4F4F7
    static let textSecondary = Color(red: 0.66, green: 0.66, blue: 0.70)  // #A8A8B3
    static let textTertiary  = Color(red: 0.45, green: 0.45, blue: 0.50)  // #737380
    static let textMuted     = Color(red: 0.30, green: 0.30, blue: 0.34)  // #4D4D57

    // MARK: - Semantic
    static let success = Color(red: 0.18, green: 0.78, blue: 0.45)
    static let warning = Color(red: 0.96, green: 0.62, blue: 0.18)
    static let danger  = Color(red: 0.95, green: 0.30, blue: 0.32)
    static let accent  = Color(red: 0.40, green: 0.62, blue: 1.00)

    // MARK: - Spacing
    static let space1: CGFloat = 4
    static let space2: CGFloat = 6
    static let space3: CGFloat = 8
    static let space4: CGFloat = 10
    static let space5: CGFloat = 12
    static let space6: CGFloat = 16
    static let space7: CGFloat = 20

    // MARK: - Radius
    static let radiusSm: CGFloat = 5
    static let radiusMd: CGFloat = 8
    static let radiusLg: CGFloat = 10
    static let radiusXl: CGFloat = 14

    // MARK: - Provider Accent
    static func accent(for providerId: String) -> Color {
        switch providerId {
        case "antigravity": return Color(red: 0.30, green: 0.78, blue: 0.92)
        case "copilot":     return Color(red: 0.30, green: 0.45, blue: 0.95)
        case "claude":      return Color(red: 0.92, green: 0.55, blue: 0.32)
        case "cursor":      return Color(red: 0.18, green: 0.78, blue: 0.55)
        case "gemini":      return Color(red: 0.96, green: 0.62, blue: 0.20)
        case "kimi":        return Color(red: 0.20, green: 0.55, blue: 0.95)
        case "kiro":        return Color(red: 0.65, green: 0.45, blue: 0.95)
        case "codex":       return Color(red: 0.40, green: 0.55, blue: 0.95)
        case "droid":       return Color(red: 0.95, green: 0.72, blue: 0.20)
        case "minimax":     return Color(red: 0.92, green: 0.30, blue: 0.55)
        case "warp":        return Color(red: 0.92, green: 0.42, blue: 0.62)
        case "glm":         return Color(red: 0.20, green: 0.55, blue: 0.95)
        case "zai":         return Color(red: 0.20, green: 0.55, blue: 0.95)
        default:            return MenuBarTheme.textTertiary
        }
    }
}

// MARK: - Quota color logic (复用 — 单一入口)

enum QuotaTone {
    static func color(for percent: Double) -> Color {
        if percent >= 70 { return MenuBarTheme.success }
        if percent >= 35 { return MenuBarTheme.warning }
        return MenuBarTheme.danger
    }
}
