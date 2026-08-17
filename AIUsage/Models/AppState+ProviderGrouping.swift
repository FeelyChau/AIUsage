import Foundation
import Combine
import QuotaBackend

// MARK: - Provider account grouping (cached)
// Cached projection over `providerCatalog`, `providers` and `accountStore`.
// The result is stored in `AppState.providerAccountGroups` and only recomputed
// when the underlying data actually changes, eliminating the O(n²) recomputation
// that previously happened on every SwiftUI render pass.

extension AppState {

    /// Wires up cache invalidation pipelines. Called once from `AppState.init()`.
    func setupProviderGroupCaching() {
        // Coalesce rapid changes: wait 80ms after the last change before recomputing.
        let debounce: RunLoop.SchedulerTimeType.Stride = .milliseconds(80)

        // Invalidate when providers list changes
        refreshCoordinator.$providers
            .receive(on: RunLoop.main)
            .debounce(for: debounce, scheduler: RunLoop.main)
            .sink { [weak self] _ in
                self?.recomputeProviderAccountGroups()
            }
            .store(in: &groupCachingCancellables)

        // Invalidate when selected provider IDs change
        $selectedProviderIds
            .receive(on: RunLoop.main)
            .debounce(for: debounce, scheduler: RunLoop.main)
            .sink { [weak self] _ in
                self?.recomputeProviderAccountGroups()
            }
            .store(in: &groupCachingCancellables)

        // Invalidate when account store changes
        accountStore.objectWillChange
            .receive(on: RunLoop.main)
            .debounce(for: debounce, scheduler: RunLoop.main)
            .sink { [weak self] _ in
                self?.recomputeProviderAccountGroups()
            }
            .store(in: &groupCachingCancellables)
    }

    // MARK: - Internal

    func recomputeProviderAccountGroups() {
        let liveProvidersById = Dictionary(grouping: providers, by: \.baseProviderId)

        providerAccountGroups = providerCatalog
            .filter { item in
                selectedProviderIds.contains(item.id)
                    || accountStore.accountRegistry.contains(where: { $0.providerId == item.id && !$0.isHidden })
                    || !(liveProvidersById[item.id] ?? []).isEmpty
            }
            .compactMap { item in
                let liveProviders = liveProvidersById[item.id] ?? []
                let storedAccounts = accountStore.accountRegistry.filter { $0.providerId == item.id && !$0.isHidden }
                let entries = refreshCoordinator.buildProviderEntries(
                    providerId: item.id,
                    providerTitle: item.title(for: language),
                    providerSubtitle: item.summary(for: language),
                    liveProviders: liveProviders,
                    storedAccounts: storedAccounts
                )

                let sortedEntries = entries.sorted { lhs, rhs in
                    if lhs.isConnected != rhs.isConnected { return lhs.isConnected && !rhs.isConnected }
                    let emailCmp = (lhs.accountEmail ?? "").localizedCaseInsensitiveCompare(rhs.accountEmail ?? "")
                    if emailCmp != .orderedSame { return emailCmp == .orderedAscending }
                    let lhsWs = lhs.workspaceLabel ?? ""
                    let rhsWs = rhs.workspaceLabel ?? ""
                    if lhsWs != rhsWs { return lhsWs < rhsWs }
                    return (lhs.storedAccount?.accountId ?? lhs.id) < (rhs.storedAccount?.accountId ?? rhs.id)
                }

                return ProviderAccountGroup(
                    id: item.id,
                    providerId: item.id,
                    title: item.title(for: language),
                    subtitle: item.summary(for: language),
                    channel: item.channel,
                    isScanningEnabled: selectedProviderIds.contains(item.id),
                    accounts: sortedEntries
                )
            }
    }

    var hiddenAccounts: [StoredProviderAccount] {
        accountStore.hiddenAccounts()
    }
}
