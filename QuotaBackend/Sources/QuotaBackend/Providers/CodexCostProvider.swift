import Foundation
#if canImport(Darwin)
import Darwin
#endif

// MARK: - Codex Cost Provider
// Codex 用量统计 = 扫描本地 Codex JSONL 日志，提取 token_count 事件与 turn_context
// 模型名，按 (Non-Proxy) 后缀聚合到日级桶。代理轨已停用——Codex JSONL 中代理行
// 已在解析阶段丢弃；统计口径统一为本地 JSONL token 用量（无定价、成本恒 0）。
// 数据来源: ~/.codex/sessions、archived_sessions 或 $CODEX_HOME。

public struct CodexCostProvider: ProviderFetcher {
    public let id = "codex-cost"
    public let displayName = "Codex"
    public let description = "Local Codex JSONL token usage (no pricing)"

    let homeDirectory: String
    let timeZone: TimeZone
    let environment: [String: String]

    static let sessionMetaNeedle = Data("\"session_meta\"".utf8)
    static let tokenCountNeedle = Data("\"token_count\"".utf8)
    static let turnContextNeedle = Data("\"turn_context\"".utf8)
    static let compactTurnContextTypeNeedle = Data("\"type\":\"turn_context\"".utf8)
    static let compactEventMsgTypeNeedle = Data("\"type\":\"event_msg\"".utf8)
    static let fileScanCache = CodexCostFileScanCache()
    static let nonProxyArchive = CodexNonProxyUsageArchiveStore()
    static let scanCacheSchemaVersion = 4
    static let defaultScanDays = 30
    static let filenameDateRegex = try? NSRegularExpression(pattern: "(\\d{4}-\\d{2}-\\d{2})")

    public func requestFullHistoryImport() async {
        _ = await Self.nonProxyArchive.needsFullHistoryImport(homeDirectory: homeDirectory)
    }

    public func needsFullHistoryImport() async -> Bool {
        await Self.nonProxyArchive.needsFullHistoryImport(homeDirectory: homeDirectory)
    }

    public init(
        homeDirectory: String = FileManager.default.homeDirectoryForCurrentUser.path,
        timeZone: TimeZone = .current,
        environment: [String: String] = ProcessInfo.processInfo.environment
    ) {
        self.homeDirectory = homeDirectory
        self.timeZone = timeZone
        self.environment = environment
    }

    public func fetchUsage() async throws -> ProviderUsage {
        let now = Date()
        let todayKey = dayKey(now)

        let shouldImportFullHistory = await Self.nonProxyArchive.consumeFullHistoryImportRequest(homeDirectory: homeDirectory)
        let scanWindow = shouldImportFullHistory ? nil : currentScanWindow(now: now)

        let roots = resolveSessionRoots().filter { FileManager.default.fileExists(atPath: $0) }
        let files = roots.isEmpty ? [] : collectJSONLFiles(roots: roots, scanWindow: scanWindow)
        let snapshot = files.isEmpty ? CodexUsageSnapshot() : await scanFiles(files)
        relieveMallocPressure()

        let computedNonProxy = buildNonProxyDays(snapshot: snapshot)
        let nonProxyDays = await Self.nonProxyArchive.freeze(
            homeDirectory: homeDirectory,
            computed: computedNonProxy,
            todayKey: todayKey,
            completedFullHistory: shouldImportFullHistory
        )

        guard !nonProxyDays.isEmpty else {
            throw ProviderError("no_usage_data", "No Codex JSONL usage found")
        }

        let combined = nonProxyDays
        let weekRange = currentWeekRange(now)
        let monthKey = monthKeyStr(now)

        let today = combined[todayKey] ?? .empty
        let currentWeek = aggregateDays(combined) { weekRange.dayKeys.contains($0) }
        let currentMonth = aggregateDays(combined) { $0.hasPrefix(monthKey) }
        let overall = aggregateDays(combined) { _ in true }

        let fallbackDays = max(combined.count, Self.defaultScanDays)
        let archiveDayCount = archivedDayCount(combined, now: now, fallback: fallbackDays)
        let overallRangeLabel = archivedRangeLabel(combined, fallback: scanWindow?.rangeLabel ?? "All history")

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
        extra["timeline.daily"] = AnyCodable(encodeTimeline(trailingDailyTimeline(bucketsByDay: combined, now: now, dayCount: archiveDayCount)))

        extra["overall.estimatedCostUsd"] = AnyCodable(roundUsd(overall.estimatedCostUsd))
        extra["overall.totalTokens"] = AnyCodable(overall.totalTokens)
        extra["overall.usageRows"] = AnyCodable(overall.usageRows)
        extra["overall.rangeLabel"] = AnyCodable(overallRangeLabel)
        extra["overall.unpricedModels"] = AnyCodable([AnyCodable]())
        extra["overall.sessionCount"] = AnyCodable(snapshot.sessionIds.count)

        extra["currentMonth.models"] = AnyCodable(encodeModelBreakdown(currentMonth))
        extra["today.models"] = AnyCodable(encodeModelBreakdown(today))
        extra["currentWeek.models"] = AnyCodable(encodeModelBreakdown(currentWeek))
        extra["overall.models"] = AnyCodable(encodeModelBreakdown(overall))

        var modelTimelines: [AnyCodable] = []
        let archivedModelNames = Set(combined.values.flatMap { $0.models.keys })
        for modelName in archivedModelNames.sorted() {
            let daily = trailingDailyTimeline(bucketsByDay: combined, now: now, dayCount: archiveDayCount, model: modelName)
            guard !daily.isEmpty else { continue }
            modelTimelines.append(AnyCodable([
                "model": AnyCodable(modelName),
                "hourly": AnyCodable([AnyCodable]()),
                "daily": AnyCodable(encodeTimeline(daily, includeDetail: true))
            ] as [String: AnyCodable]))
        }
        extra["timeline.byModel"] = AnyCodable(modelTimelines)

        var usage = ProviderUsage(provider: id, label: displayName, extra: extra)
        var source = SourceInfo(mode: "auto", type: "codex-jsonl-local")
        source.roots = roots
        usage.source = source
        return usage
    }
}
