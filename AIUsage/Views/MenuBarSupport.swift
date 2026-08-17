import SwiftUI

// MARK: - Shared Helpers
// 菜单栏共享的颜色/格式化工具。所有具体视觉规范集中在 MenuBarTheme 里。

enum MenuBarHelpers {
    static func quotaColor(_ percent: Double) -> Color {
        QuotaTone.color(for: percent)
    }

    static func formatCostCompact(_ usd: Double) -> String {
        formatCurrencyCompact(usd)
    }
}
