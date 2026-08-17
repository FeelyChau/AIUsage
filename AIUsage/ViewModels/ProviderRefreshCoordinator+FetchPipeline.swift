import Foundation
import QuotaBackend

extension ProviderRefreshCoordinator {
    // MARK: - Fetch pipeline

    @MainActor
    func fetchAccountByCredential(
        credentialId: String,
        providerId: String
    ) async -> ProviderRefreshResult {
        guard settings.backendMode == "local" else {
            return .failure()
        }
        guard let result = await engine.fetchForCredential(providerId: providerId, credentialId: credentialId),
              let summary = result.summary else {
            return .failure()
        }
        let raw = localizeProviderData(convertSummary(summary))
        let converted = enrichGlmWindowAnchors([raw]).first ?? raw
        await accountStore.reconcileAccountRegistry(with: [converted])

        if let index = providers.firstIndex(where: { $0.id == converted.id }) {
            providers[index] = converted
        } else if let index = providers.firstIndex(where: {
            $0.baseProviderId == providerId && $0.id.contains(credentialId)
        }) {
            providers[index] = converted
        } else if !isProviderHidden(converted) {
            providers.append(converted)
            providers = providers.sorted(by: providerSort)
        }

        guard result.ok,
              let refreshedProvider = currentProviderMatchingRefresh(converted) else {
            return .failure()
        }
        return .success(refreshedProviders: [refreshedProvider])
    }

    @MainActor
    func syncUnifiedManagedAccounts(for providerIds: [String]) async {
        guard settings.backendMode == "local" else { return }

        let uniqueProviderIDs = Array(Set(providerIds)).sorted()
        guard !uniqueProviderIDs.isEmpty else { return }

        for providerId in uniqueProviderIDs {
            let candidates = ProviderAuthManager.unmanagedCandidates(for: providerId)
            guard !candidates.isEmpty else { continue }

            for candidate in candidates {
                let backoffKey = discoveryBackoffKey(for: candidate)
                if let retryAfter = discoveryFailureBackoff[backoffKey], retryAfter > Date() {
                    continue
                }

                do {
                    let (credential, usage) = try await ProviderAuthManager.authenticateCandidate(candidate)
                    if shouldSuppressAutoManagedAccount(providerId: providerId, usage: usage) {
                        discoveryFailureBackoff[backoffKey] = Date().addingTimeInterval(discoveryFailureCooldown)
                        continue
                    }

                    try registerAuthenticatedCredential(
                        credential,
                        usage: usage,
                        note: nil,
                        providerDisplayTitle: providerTitleForId(providerId)
                    )
                    discoveryFailureBackoff.removeValue(forKey: backoffKey)
                } catch {
                    discoveryFailureBackoff[backoffKey] = Date().addingTimeInterval(discoveryFailureCooldown)
                }
            }
        }
    }

    func discoveryBackoffKey(for candidate: ProviderAuthCandidate) -> String {
        [
            candidate.providerId,
            candidate.sourceIdentifier,
            candidate.sessionFingerprint ?? "",
            candidate.title.lowercased()
        ].joined(separator: "|")
    }

    func normalizedAccountLookupValue(_ value: String?) -> String? {
        value?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased().nilIfBlank
    }

    func shouldSuppressAutoManagedAccount(providerId: String, usage: ProviderUsage) -> Bool {
        let normalizedEmail = normalizedAccountLookupValue(
            usage.accountEmail?.nilIfBlank
                ?? usage.accountLogin?.nilIfBlank
                ?? usage.accountName?.nilIfBlank
        )
        let normalizedAccountId = normalizedAccountLookupValue(
            usage.usageAccountId?.nilIfBlank
                ?? usage.accountLogin?.nilIfBlank
        )

        return accountStore.hasHiddenRegistryMatch(
            providerId: providerId,
            normalizedEmail: normalizedEmail,
            normalizedAccountId: normalizedAccountId
        )
    }

    @MainActor
    func fetchSingleProviderLocal(_ providerId: String) async -> ProviderRefreshResult {
        let refreshedAt = Date()
        await syncUnifiedManagedAccounts(for: [providerId])

        if let results = await engine.fetchMultiAccountProvider(id: providerId) {
            let convertedResults = results.compactMap { result -> (provider: ProviderData, ok: Bool)? in
                guard let summary = result.summary else { return nil }
                return (localizeProviderData(convertSummary(summary)), result.ok)
            }
            let convertedProviders = enrichGlmWindowAnchors(convertedResults.map(\.provider))
            let stabilizedResults = stabilizedBulkRefreshProviders(
                convertedProviders,
                preservingExistingFor: providerId
            )
            await accountStore.reconcileAccountRegistry(with: stabilizedResults)
            let visible = visibleProviders(from: stabilizedResults)
            replaceProviderEntries(for: providerId, with: visible)
            return .classified(
                totalResults: results.count,
                refreshedProviders: timestampableProviders(
                    for: convertedResults.filter(\.ok).map(\.provider)
                ),
                at: refreshedAt
            )
        } else if let result = await engine.fetchSingle(id: providerId),
                  let summary = result.summary {
            let raw = localizeProviderData(convertSummary(summary))
            let converted = enrichGlmWindowAnchors([raw]).first ?? raw
            await accountStore.reconcileAccountRegistry(with: [converted])
            replaceProviderEntries(for: providerId, with: visibleProviders(from: [converted]))
            return .classified(
                totalResults: 1,
                refreshedProviders: result.ok ? timestampableProviders(for: [converted]) : [],
                at: refreshedAt
            )
        }
        return .failure()
    }

    @MainActor
    func fetchSingleProviderRemote(_ providerId: String) async -> ProviderRefreshResult {
        let refreshedAt = Date()
        APIService.shared.updateBaseURL("http://\(settings.remoteHost):\(settings.remotePort)")
        do {
            let results = try await APIService.shared.fetchProviderResults(providerId)
            let localizedProviders = results.map { result in
                (provider: localizeProviderData(result.summary), ok: result.ok)
            }
            await accountStore.reconcileAccountRegistry(with: localizedProviders.map(\.provider))
            replaceProviderEntries(
                for: providerId,
                with: visibleProviders(from: enrichGlmWindowAnchors(localizedProviders.map(\.provider)))
            )
            return .classified(
                totalResults: results.count,
                refreshedProviders: timestampableProviders(
                    for: localizedProviders.filter(\.ok).map(\.provider)
                ),
                at: refreshedAt
            )
        } catch {
            let redactedError = SensitiveDataRedactor.redactedMessage(for: error)
            sendErrorNotification("Remote refresh failed for \(providerId): \(redactedError)")
            return .failure(
                userMessage: !providers.contains(where: { $0.baseProviderId == providerId })
                    ? redactedError
                    : nil
            )
        }
    }

    @MainActor
    func fetchDashboardLocal() async -> ProviderRefreshResult {
        let refreshedAt = Date()
        await syncUnifiedManagedAccounts(for: selectedProviderIDList())

        let snapshot = await engine.fetchAll(ids: selectedProviderIDList())
        let localizedProviders = snapshot.providers.compactMap { result -> (provider: ProviderData, ok: Bool)? in
            guard let summary = result.summary else { return nil }
            return (localizeProviderData(convertSummary(summary)), result.ok)
        }
        let stabilizedProviders = stabilizedBulkRefreshProviders(enrichGlmWindowAnchors(localizedProviders.map(\.provider)))
        await accountStore.reconcileAccountRegistry(with: stabilizedProviders)
        providers = visibleProviders(from: stabilizedProviders)
        overview = localizeOverview(convertOverview(snapshot.overview))
        return .classified(
            totalResults: snapshot.providers.count,
            refreshedProviders: localizedProviders.filter(\.ok).map(\.provider),
            at: refreshedAt
        )
    }

    @MainActor
    func fetchDashboardRemote(showMessageOnFailure: Bool) async -> ProviderRefreshResult {
        let refreshedAt = Date()
        APIService.shared.updateBaseURL("http://\(settings.remoteHost):\(settings.remotePort)")
        do {
            let dashboard = try await APIService.shared.fetchDashboard(providerIds: selectedProviderIDList())
            let localizedProviders = dashboard.providers.map { wrapper in
                (provider: localizeProviderData(wrapper.summary), ok: wrapper.ok)
            }
            let stabilizedProviders = stabilizedBulkRefreshProviders(enrichGlmWindowAnchors(localizedProviders.map(\.provider)))
            await accountStore.reconcileAccountRegistry(with: stabilizedProviders)
            providers = visibleProviders(from: stabilizedProviders)
            overview = localizeOverview(dashboard.overview)
            return .classified(
                totalResults: dashboard.providers.count,
                refreshedProviders: localizedProviders.filter(\.ok).map(\.provider),
                at: refreshedAt
            )
        } catch {
            return .failure(
                userMessage: showMessageOnFailure
                    ? SensitiveDataRedactor.redactedMessage(for: error)
                    : nil
            )
        }
    }

    func selectedProviderIDList() -> [String] {
        providerCatalogIds().filter { selectedProviderIds().contains($0) }
    }

    func replaceProviderEntries(for providerId: String, with replacements: [ProviderData]) {
        providers.removeAll { $0.baseProviderId == providerId }
        providers.append(contentsOf: replacements)
        providers = providers.sorted(by: providerSort)
    }

    func completeGlobalRefresh(_ result: ProviderRefreshResult) {
        guard result.shouldUpdateTimestamps,
              let refreshedAt = result.refreshedAt else {
            return
        }

        let currentProviders = timestampableProviders(for: result.refreshedProviders)
        guard !currentProviders.isEmpty else { return }

        lastRefreshTime = refreshedAt
        for providerId in Set(currentProviders.map(\.baseProviderId)) {
            providerRefreshTimes[providerId] = refreshedAt
        }
        for provider in currentProviders {
            markAccountRefreshed(provider, at: refreshedAt)
        }
    }

    func completeProviderRefresh(providerId: String, result: ProviderRefreshResult) {
        guard result.shouldUpdateTimestamps,
              let refreshedAt = result.refreshedAt else {
            return
        }

        let currentProviders = timestampableProviders(for: result.refreshedProviders)
        guard !currentProviders.isEmpty else { return }

        providerRefreshTimes[providerId] = refreshedAt
        for provider in currentProviders where provider.baseProviderId == providerId {
            markAccountRefreshed(provider, at: refreshedAt)
        }
    }

    func completeAccountRefresh(refreshKey: String, result: ProviderRefreshResult) {
        guard result.shouldUpdateTimestamps,
              let refreshedAt = result.refreshedAt else {
            return
        }

        accountRefreshTimes[refreshKey] = refreshedAt
        for provider in result.refreshedProviders {
            markAccountRefreshed(provider, at: refreshedAt)
        }
    }

    func markAccountRefreshed(_ provider: ProviderData, at refreshedAt: Date) {
        for key in accountRefreshKeys(for: provider) {
            accountRefreshTimes[key] = refreshedAt
        }
    }

    func accountRefreshKeys(for provider: ProviderData) -> [String] {
        var keys: [String] = []

        func append(_ key: String?) {
            guard let key, !keys.contains(key) else { return }
            keys.append(key)
        }

        if let credentialId = credentialID(for: provider)?.nilIfBlank {
            append(accountRefreshKey(providerId: provider.baseProviderId, credentialId: credentialId))
        }

        if let storedAccount = accountStore.accountRegistry.first(where: {
            !$0.isHidden && accountStore.matchesStoredWithLive($0, provider: provider)
        }) {
            append(accountRefreshKey(providerId: provider.baseProviderId, storedAccountId: storedAccount.id))
        }

        if let normalizedAccountId = normalizedAccountLookupValue(provider.accountId) {
            append(accountRefreshKey(providerId: provider.baseProviderId, identity: "account:\(normalizedAccountId)"))
        }

        if let normalizedLabel = normalizedAccountLookupValue(provider.accountLabel ?? provider.label) {
            append(accountRefreshKey(providerId: provider.baseProviderId, identity: "label:\(normalizedLabel)"))
        }

        append(accountRefreshKey(providerId: provider.baseProviderId, providerDataId: provider.id))
        return keys
    }

    func accountRefreshKey(providerId: String, credentialId: String) -> String {
        "\(providerId):cred:\(credentialId.lowercased())"
    }

    func accountRefreshKey(providerId: String, storedAccountId: String) -> String {
        "\(providerId):stored:\(storedAccountId.lowercased())"
    }

    func accountRefreshKey(providerId: String, identity: String) -> String {
        "\(providerId):identity:\(identity.lowercased())"
    }

    func accountRefreshKey(providerId: String, providerDataId: String) -> String {
        "\(providerId):live:\(providerDataId.trimmingCharacters(in: .whitespacesAndNewlines).lowercased())"
    }

    func timestampableProviders(for refreshedProviders: [ProviderData]) -> [ProviderData] {
        providers.filter { provider in
            refreshedProviders.contains { refreshed in
                providerMatchesRefresh(provider, refreshed: refreshed)
            }
        }
    }

    func currentProviderMatchingRefresh(_ refreshedProvider: ProviderData) -> ProviderData? {
        providers.first { provider in
            providerMatchesRefresh(provider, refreshed: refreshedProvider)
        }
    }

    func providerMatchesRefresh(_ current: ProviderData, refreshed: ProviderData) -> Bool {
        guard current.baseProviderId == refreshed.baseProviderId else { return false }

        if current.id.caseInsensitiveCompare(refreshed.id) == .orderedSame {
            return true
        }

        if let currentCredential = credentialID(for: current)?.lowercased().nilIfBlank,
           let refreshedCredential = credentialID(for: refreshed)?.lowercased().nilIfBlank,
           currentCredential == refreshedCredential {
            return true
        }

        if let currentAccountId = normalizedAccountLookupValue(current.accountId),
           let refreshedAccountId = normalizedAccountLookupValue(refreshed.accountId),
           currentAccountId == refreshedAccountId {
            return true
        }

        if let currentLabel = normalizedAccountLookupValue(current.accountLabel ?? current.label),
           let refreshedLabel = normalizedAccountLookupValue(refreshed.accountLabel ?? refreshed.label),
           currentLabel == refreshedLabel {
            return true
        }

        return false
    }

    func stabilizedBulkRefreshProviders(
        _ incomingProviders: [ProviderData],
        preservingExistingFor targetProviderId: String? = nil
    ) -> [ProviderData] {
        let groupedIncoming = Dictionary(grouping: incomingProviders, by: \.baseProviderId)
        let providerIDs = targetProviderId.map { [$0] } ?? Array(Set(incomingProviders.map(\.baseProviderId)))

        var stabilized: [ProviderData] = []
        for providerId in providerIDs {
            let incoming = groupedIncoming[providerId] ?? []
            stabilized.append(contentsOf: stabilizedBulkRefreshProviders(for: providerId, incoming: incoming))
        }

        return deduplicatedProvidersByID(stabilized).sorted(by: providerSort)
    }

    func stabilizedBulkRefreshProviders(
        for providerId: String,
        incoming: [ProviderData]
    ) -> [ProviderData] {
        let storedAccounts = accountStore.accountRegistry.filter { $0.providerId == providerId && !$0.isHidden }
        guard !storedAccounts.isEmpty else {
            return deduplicatedProvidersByID(incoming)
        }

        let existingProviders = providers.filter { $0.baseProviderId == providerId }
        var remainingIncoming = incoming
        var selected: [ProviderData] = []

        for storedAccount in storedAccounts {
            let incomingMatches = remainingIncoming.filter { accountStore.matchesStoredWithLive(storedAccount, provider: $0) }
            let existingMatches = existingProviders.filter { accountStore.matchesStoredWithLive(storedAccount, provider: $0) }

            let incomingBest = preferredLiveProvider(among: incomingMatches, storedAccount: storedAccount)
            let existingBest = preferredLiveProvider(among: existingMatches, storedAccount: storedAccount)
            if let chosen = preferredBulkRefreshProvider(incoming: incomingBest, existing: existingBest) {
                selected.append(chosen)
            }

            if !incomingMatches.isEmpty {
                let consumedIDs = Set(incomingMatches.map(\.id))
                remainingIncoming.removeAll { consumedIDs.contains($0.id) }
            }
        }

        let unmatchedIncoming = Dictionary(grouping: remainingIncoming, by: liveProviderIdentity(_:))
            .values
            .compactMap { preferredLiveProvider(among: Array($0), storedAccount: nil) }

        selected.append(contentsOf: unmatchedIncoming)
        return deduplicatedProvidersByID(selected)
    }

    func preferredBulkRefreshProvider(
        incoming: ProviderData?,
        existing: ProviderData?
    ) -> ProviderData? {
        if let incoming, incoming.status != .error {
            return incoming
        }

        if let existing, existing.status != .error {
            return existing
        }

        return incoming ?? existing
    }

    func deduplicatedProvidersByID(_ providers: [ProviderData]) -> [ProviderData] {
        var seen = Set<String>()
        var deduplicated: [ProviderData] = []

        for provider in providers where seen.insert(provider.id).inserted {
            deduplicated.append(provider)
        }

        return deduplicated
    }

    func providerSort(_ lhs: ProviderData, _ rhs: ProviderData) -> Bool {
        let providerOrder = providerCatalogIds()
        let lhsProviderIndex = providerOrder.firstIndex(of: lhs.baseProviderId) ?? Int.max
        let rhsProviderIndex = providerOrder.firstIndex(of: rhs.baseProviderId) ?? Int.max

        if lhsProviderIndex != rhsProviderIndex {
            return lhsProviderIndex < rhsProviderIndex
        }

        let lhsIdentity = (lhs.accountLabel ?? lhs.accountId ?? lhs.id).lowercased()
        let rhsIdentity = (rhs.accountLabel ?? rhs.accountId ?? rhs.id).lowercased()
        return lhsIdentity.localizedCaseInsensitiveCompare(rhsIdentity) == .orderedAscending
    }

    func extractCredentialId(from providerDataId: String) -> String? {
        guard let range = providerDataId.range(of: ":cred:") else { return nil }
        return String(providerDataId[range.upperBound...]).nilIfBlank
    }

    func credentialID(for provider: ProviderData) -> String? {
        if let direct = extractCredentialId(from: provider.id) {
            return direct
        }

        return accountStore.accountRegistry.first(where: {
            !$0.isHidden && accountStore.matchesStoredWithLive($0, provider: provider)
        })?.credentialId?.nilIfBlank
    }

    func visibleProviders(from providers: [ProviderData]) -> [ProviderData] {
        providers.filter { !isProviderHidden($0) }
    }

    func isProviderHidden(_ provider: ProviderData) -> Bool {
        let hasHiddenMatch = accountStore.accountRegistry.contains {
            $0.isHidden && accountStore.matchesStoredWithLive($0, provider: provider)
        }
        guard hasHiddenMatch else { return false }
        let hasVisibleMatch = accountStore.accountRegistry.contains {
            !$0.isHidden && accountStore.matchesStoredWithLive($0, provider: provider)
        }
        return !hasVisibleMatch
    }

    func normalizedLiveAccountID(for provider: ProviderData) -> String? {
        provider.accountId?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased().nilIfBlank
    }

    func normalizedAccountIdentifier(for provider: ProviderData) -> String? {
        guard let raw = provider.accountLabel?.trimmingCharacters(in: .whitespacesAndNewlines),
              !raw.isEmpty else { return nil }
        return raw.lowercased()
    }

    func liveProviderIdentity(_ provider: ProviderData) -> String {
        let pid = provider.baseProviderId
        if AccountIdentityPolicy.isMultiWorkspace(pid) {
            if let path = provider.sourceFilePath?.nilIfBlank {
                return "\(pid):path:\(AccountCredentialStore.normalizedAuthFilePath(path))"
            }
            return "\(pid):result:\(provider.id.trimmingCharacters(in: .whitespacesAndNewlines).lowercased())"
        }
        if let accountId = normalizedLiveAccountID(for: provider) {
            return "\(pid):id:\(accountId)"
        }
        if let label = normalizedAccountIdentifier(for: provider) {
            return "\(pid):label:\(label)"
        }
        return "\(pid):result:\(provider.id.trimmingCharacters(in: .whitespacesAndNewlines).lowercased())"
    }

    func preferredLiveProvider(
        among candidates: [ProviderData],
        storedAccount: StoredProviderAccount?
    ) -> ProviderData? {
        candidates.max { lhs, rhs in
            let lhsScore = liveProviderScore(lhs, storedAccount: storedAccount)
            let rhsScore = liveProviderScore(rhs, storedAccount: storedAccount)
            if lhsScore != rhsScore {
                return lhsScore < rhsScore
            }
            return providerSort(lhs, rhs)
        }
    }

    func liveProviderScore(
        _ provider: ProviderData,
        storedAccount: StoredProviderAccount?
    ) -> Int {
        var score = 0

        if provider.status != .error {
            score += 80
        }
        if provider.accountId?.nilIfBlank != nil {
            score += 20
        }
        if provider.accountLabel?.nilIfBlank != nil {
            score += 20
        }
        if provider.membershipLabel?.nilIfBlank != nil {
            score += 10
        }
        if provider.remainingPercent != nil {
            score += 5
        }
        score += min(provider.metrics.count, 3) * 2
        score += min(provider.windows.count, 3) * 3

        if provider.id.contains(":cred:") {
            score += 8
        }
        if provider.id.contains(":auto:") {
            score += 4
        }

        guard let storedAccount else { return score }

        let liveID = provider.id.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()

        if let credentialId = storedAccount.credentialId?.nilIfBlank,
           extractCredentialId(from: provider.id) == credentialId {
            score += 400
        }

        if let storedResultId = storedAccount.normalizedProviderResultId {
            if storedResultId == liveID {
                score += 300
            } else if liveID.hasPrefix(storedResultId + ":") || storedResultId.hasPrefix(liveID + ":") {
                score += 240
            }
        }

        if let storedAccountId = storedAccount.normalizedAccountId,
           let liveAccountId = normalizedLiveAccountID(for: provider),
           storedAccountId == liveAccountId {
            score += 160
        }

        if storedAccount.normalizedEmail == normalizedAccountIdentifier(for: provider) {
            score += 120
        }

        return score
    }

    // MARK: - GLM 5-hour rolling window anchor inference
    //
    // GLM Coding Plan 的 `/api/monitor/usage/quota/limit` 对 `TOKENS_LIMIT`（5 小时滚动 Token 窗口）
    // 只返回已用百分比，不返回重置时间，因此 `nextResetAt` 一路为 nil、卡片没有重置倒计时。
    // 这里在 App 端通过比对「本次刷新的剩余%」与「上一次的剩余%」，检测剩余从满额跳变为非满额的
    // 那一刻，记为 5 小时周期起点（持久化），并合成 resetAt = 起点 + 5h 写回 `nextResetAt` /
    // `windows[0].resetAt`，让既有的 `QuotaIndicatorView` 自动渲染倒计时。

    /// GLM 5 小时滚动窗口的时长（秒）。
    static let glmWindowDuration: TimeInterval = 5 * 3600

    /// remaining% ≥ 此阈值视为「满额」（窗口未开始消耗或刚重置）。用容差吸收 GLM `percentage`
    /// 的浮点 / 微小波动——严格判 100 会漏掉 99.99 这类刚重置的边缘值。
    static let glmFullThreshold: Double = 99.5

    /// 对一批刚抓取的 incoming provider 做 GLM 窗口起点推断与 resetAt 合成。
    ///
    /// - 非 GLM、或处于 error 态的项：原样透传（error 态交给 `stabilizedBulkRefreshProviders`
    ///   回退到 existing，保留上次的 resetAt）。
    /// - 冷启动（无历史起点且已部分使用）→ resetAt 留空，显示未知，直到首次观测到「满额→非满额」。
    /// - 起点已过期（窗口已滚过且未观测到新跳变，例如 App 长期关闭）→ 清空，同样显示未知。
    ///
    /// 必须在写入 `providers` 之前调用，以便从旧 `providers` 读取上一次的剩余%。
    @MainActor
    func enrichGlmWindowAnchors(_ incoming: [ProviderData]) -> [ProviderData] {
        guard incoming.contains(where: { $0.baseProviderId == "glm" }) else {
            return incoming
        }

        let now = Date()
        let previousById = Dictionary(providers.map { ($0.id, $0) }, uniquingKeysWith: { current, _ in current })
        var anchors = settings.glmWindowStartById
        var anchorsChanged = false

        let enriched = incoming.map { provider -> ProviderData in
            guard provider.baseProviderId == "glm", provider.status != .error else {
                return provider
            }

            let id = provider.id
            let currRemaining = provider.remainingPercentValue
            let prevRemaining = previousById[id]?.remainingPercentValue

            var anchor = anchors[id]

            if currRemaining >= Self.glmFullThreshold {
                // 满额：清空起点，等待下次「满额 → 非满额」跳变。
                anchor = nil
            } else {
                // 检测到「满额 → 非满额」跳变 → 记录新窗口起点。
                if let prev = prevRemaining, prev >= Self.glmFullThreshold {
                    anchor = now
                }
                // 起点已过期 → 清空（避免拿上一个窗口的起点算出已经过去的 resetAt）。
                if let existing = anchor, now >= existing.addingTimeInterval(Self.glmWindowDuration) {
                    anchor = nil
                }
            }

            // 同步持久化状态（仅在变化时标记，最后一次性写回以减少 sink 抖动）。
            if let anchor {
                if anchors[id] != anchor {
                    anchors[id] = anchor
                    anchorsChanged = true
                }
            } else if anchors.removeValue(forKey: id) != nil {
                anchorsChanged = true
            }

            // 合成 resetAt：仅当起点有效且尚未过期。
            let resetAt: String?
            if let anchor, now < anchor.addingTimeInterval(Self.glmWindowDuration) {
                resetAt = SharedFormatters.iso8601String(from: anchor.addingTimeInterval(Self.glmWindowDuration))
            } else {
                resetAt = nil
            }

            return applyGlmReset(provider, resetAt: resetAt)
        }

        if anchorsChanged {
            settings.glmWindowStartById = anchors
        }

        return enriched
    }

    /// 写入 GLM provider 的 `nextResetAt` 与 primary 窗口（`windows[0]`）。
    /// API 已提供真实 resetAt（parseLimitWindow 从 nextResetTime 解析）时优先保留，合成值仅作回退。
    private func applyGlmReset(_ provider: ProviderData, resetAt: String?) -> ProviderData {
        var updated = provider
        if updated.nextResetAt == nil {
            updated.nextResetAt = resetAt
        }
        if !updated.windows.isEmpty, updated.windows[0].resetAt == nil {
            updated.windows[0].resetAt = resetAt
        }
        return updated
    }
}
