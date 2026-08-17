import Foundation

extension UsageNormalizer {

    // MARK: - GLM Coding Plan
    // 把 GLM `/api/monitor/usage/quota/limit` 的 5 小时滚动 Token 窗口 + 月度 MCP 工具限额规整成统一卡片，
    // 排版与 MiniMax / Kimi 对齐：primary → 5h Window，secondary → Monthly MCP。

    static func normalizeGlm(base: inout ProviderSummary, usage: ProviderUsage) -> ProviderSummary {
        var windows: [WindowInfo] = []
        if let w = usage.primary {
            let label = extraString(usage, "primaryLabel").flatMap { $0.isEmpty ? nil : $0 } ?? "5h Window"
            windows.append(createPercentWindow(label: label, window: w))
        }
        if let w = usage.secondary {
            let label = extraString(usage, "secondaryLabel").flatMap { $0.isEmpty ? nil : $0 } ?? "Monthly MCP"
            windows.append(createPercentWindow(label: label, window: w))
        }

        let remainingPercent = pickSmallestRemaining(windows)
        let (status, statusLabel) = resolveStatus(remainingPercent)

        let planName = usage.accountPlan?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty ?? "Coding Plan"
        let primaryReset = usage.primary?.resetAt
        let secondaryReset = usage.secondary?.resetAt

        var metrics: [MetricInfo] = [
            MetricInfo(label: "Plan", value: planName)
        ]
        if let email = usage.accountEmail?.nilIfEmpty {
            metrics.append(MetricInfo(label: "Account", value: email))
        }
        if let mcpUsage = extraInt(usage, "mcpCurrentUsage"),
           let mcpTotal = extraInt(usage, "mcpTotal") {
            metrics.append(MetricInfo(label: "MCP Usage", value: "\(mcpUsage) / \(mcpTotal)"))
        }
        if let reset = formatShortDateTime(primaryReset) {
            metrics.append(MetricInfo(label: "5h Reset", value: reset))
        }
        if let reset = formatShortDateTime(secondaryReset) {
            metrics.append(MetricInfo(label: "Monthly Reset", value: reset))
        }
        metrics.append(MetricInfo(label: "Source", value: formatSourceLabel(usage.source)))

        base.accountLabel = preferredAccountEmail(usage)
        base.membershipLabel = membershipBadge(from: usage.accountPlan)
        base.category = "quota"
        base.status = status
        base.statusLabel = statusLabel
        base.remainingPercent = remainingPercent
        base.nextResetAt = primaryReset ?? secondaryReset
        base.nextResetLabel = formatShortDateTime(primaryReset ?? secondaryReset)
        base.headline = HeadlineInfo(
            eyebrow: "Plan · \(planName)",
            primary: remainingPercent.map { formatPercent($0) } ?? "Tracked",
            secondary: remainingPercent == nil ? "GLM Coding Plan usage" : "tightest GLM window",
            supporting: usage.accountEmail?.nilIfEmpty ?? "GLM Coding Plan"
        )
        base.metrics = metrics
        base.windows = windows
        base.spotlight = "GLM Coding Plan provides token quotas on a 5-hour rolling window plus a monthly MCP tool cap. Usage is read from the official monitoring API at /api/monitor/usage/quota/limit."
        return base
    }
}

private extension String {
    var nilIfEmpty: String? {
        isEmpty ? nil : self
    }
}
