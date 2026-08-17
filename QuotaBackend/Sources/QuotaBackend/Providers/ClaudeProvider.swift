import Foundation

// MARK: - Claude Provider
// Claude Code 用量统计：直接扫描本地 `~/.claude/projects/**/*.jsonl` 日志，
// 提取每条 assistant 消息的 `message.usage`（input_tokens / output_tokens /
// cache_creation_input_tokens / cache_read_input_tokens）并按 model 聚合到天。
// 注：代理相关的归档已停用，统计口径统一为本地 JSONL token 用量（无定价信息，
//     成本列保持 0；下游 UI 仍按 token / cache 命中率 / 趋势展示）。

public struct ClaudeProvider: ProviderFetcher {
    public let id = "claude"
    public let displayName = "Claude Code"
    public let description = "Local Claude Code JSONL token usage (no pricing)"

    static let defaultScanDays = 30

    let homeDirectory: String
    let timeZone: TimeZone

    public init(homeDirectory: String = FileManager.default.homeDirectoryForCurrentUser.path,
                timeZone: TimeZone = .current) {
        self.homeDirectory = homeDirectory
        self.timeZone = timeZone
    }

    public func fetchUsage() async throws -> ProviderUsage {
        let now = Date()
        let archivedDays = scanLocalJSONLUsage()
        guard !archivedDays.isEmpty else {
            throw ProviderError("no_usage_data", "No Claude Code JSONL usage found")
        }

        let todayKey = dayKey(now)
        let weekRange = currentWeekRange(now)
        let monthKey = monthKeyStr(now)

        let today = archivedDays[todayKey] ?? .empty
        let currentWeek = aggregateDays(archivedDays) { weekRange.dayKeys.contains($0) }
        let currentMonth = aggregateDays(archivedDays) { $0.hasPrefix(monthKey) }
        let overall = aggregateDays(archivedDays) { _ in true }
        let archiveDayCount = archivedDayCount(archivedDays, now: now, fallback: max(archivedDays.count, Self.defaultScanDays))
        let overallRangeLabel = archivedRangeLabel(archivedDays, fallback: "All JSONL history")

        var extra: [String: AnyCodable] = [:]
        extra["today.estimatedCostUsd"] = AnyCodable(roundUsd(today.estimatedCostUsd))
        extra["today.totalTokens"] = AnyCodable(today.totalTokens)
        extra["today.key"] = AnyCodable(todayKey)

        extra["currentWeek.estimatedCostUsd"] = AnyCodable(roundUsd(currentWeek.estimatedCostUsd))
        extra["currentWeek.totalTokens"] = AnyCodable(currentWeek.totalTokens)
        extra["currentWeek.key"] = AnyCodable("\(weekRange.start)..\(weekRange.end)")

        extra["currentMonth.estimatedCostUsd"] = AnyCodable(roundUsd(currentMonth.estimatedCostUsd))
        extra["currentMonth.totalTokens"] = AnyCodable(currentMonth.totalTokens)
        extra["currentMonth.key"] = AnyCodable(monthKey)

        extra["timeline.hourly"] = AnyCodable([AnyCodable]())
        extra["timeline.daily"] = AnyCodable(encodeTimeline(trailingDailyTimeline(bucketsByDay: archivedDays, now: now, dayCount: archiveDayCount)))

        let unpricedModels = today.unpricedModels
        extra["overall.estimatedCostUsd"] = AnyCodable(roundUsd(overall.estimatedCostUsd))
        extra["overall.totalTokens"] = AnyCodable(overall.totalTokens)
        extra["overall.usageRows"] = AnyCodable(overall.usageRows)
        extra["overall.duplicateRowsRemoved"] = AnyCodable(0)
        extra["overall.rangeLabel"] = AnyCodable(overallRangeLabel)
        extra["overall.unpricedModels"] = AnyCodable(unpricedModels.sorted().map { AnyCodable($0) })

        extra["currentMonth.models"] = AnyCodable(encodeModelBreakdown(currentMonth))
        extra["today.models"] = AnyCodable(encodeModelBreakdown(today))
        extra["currentWeek.models"] = AnyCodable(encodeModelBreakdown(currentWeek))
        extra["overall.models"] = AnyCodable(encodeModelBreakdown(overall))

        var modelTimelines: [AnyCodable] = []
        let archivedModelNames = Set(archivedDays.values.flatMap { $0.models.keys })
        for modelName in archivedModelNames.sorted() {
            let daily = trailingDailyTimeline(bucketsByDay: archivedDays, now: now, dayCount: archiveDayCount, model: modelName)
            guard !daily.isEmpty else { continue }
            modelTimelines.append(AnyCodable([
                "model": AnyCodable(modelName),
                "hourly": AnyCodable([AnyCodable]()),
                "daily": AnyCodable(encodeTimeline(daily, includeDetail: true))
            ] as [String: AnyCodable]))
        }
        extra["timeline.byModel"] = AnyCodable(modelTimelines)

        var usage = ProviderUsage(provider: id, label: displayName, extra: extra)
        usage.source = SourceInfo(mode: "auto", type: "claude-jsonl-local")
        return usage
    }
}
