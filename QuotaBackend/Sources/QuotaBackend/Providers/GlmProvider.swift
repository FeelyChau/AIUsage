import Foundation

// MARK: - GLM Coding Plan Provider
// 监控智谱 AI / Z.ai GLM Coding Plan 订阅套餐的用量配额（5 小时滚动 Token 窗口 + 月度 MCP 工具限额）。
// 数据来源: GET {baseDomain}/api/monitor/usage/quota/limit
//          GET {baseDomain}/api/monitor/usage/model-usage?startTime=...&endTime=...
//   Header: Authorization: <ANTHROPIC_AUTH_TOKEN>（raw token，无 Bearer 前缀）
// 响应结构（取自 zai-org/zai-coding-plugins 官方插件）：
//   { "data": { "limits": [
//        { "type": "TOKENS_LIMIT",  "unit": 3, "number": 5, "percentage": 47, "nextResetTime": <ms> },
//        { "type": "TIME_LIMIT",    "unit": 5, "number": 1, "percentage": 19,
//          "currentValue": 198, "usage": 1000, "remaining": 802, "nextResetTime": <ms>,
//          "usageDetails": [ { "modelCode": "search-prime", "usage": 160 }, ... ] }
//   ]}}
//   - TOKENS_LIMIT → 5 小时滚动 Token 用量窗口（primary）
//   - TIME_LIMIT   → 月度 MCP 工具调用限额（secondary，含 usageDetails 明细）
//   - percentage 为已用百分比（0-100），remaining = 100 - percentage
//   - nextResetTime 为毫秒级 Unix 时间戳，对应窗口（5h / 月度）的下次重置时刻
// 认证: ANTHROPIC_AUTH_TOKEN，从 ~/.claude/settings.json 自动发现（当 ANTHROPIC_BASE_URL
//       指向 bigmodel.cn 或 api.z.ai 时），或用户手动粘贴。

public struct GlmProvider: ProviderFetcher, CredentialAcceptingProvider {
    public let id = "glm"
    public let displayName = "GLM Coding Plan"
    public let description = "GLM Coding Plan subscription usage and rate limits"

    static let glmBaseDomains = ["api.z.ai", "open.bigmodel.cn", "dev.bigmodel.cn"]
    static let userAgent = "AIUsage-GLMMonitor/1.0"

    let timeoutSeconds: Double

    public var supportedAuthMethods: [AuthMethod] { [.apiKey] }

    public init(timeoutSeconds: Double = 15) {
        self.timeoutSeconds = timeoutSeconds
    }

    // MARK: - Fetch Entry Points

    public func fetchUsage() async throws -> ProviderUsage {
        guard let local = Self.discoverLocalCredentials().first else {
            throw ProviderError(
                "not_logged_in",
                "No GLM auth token found. Connect a GLM account in Settings, or configure ANTHROPIC_BASE_URL in ~/.claude/settings.json to point to bigmodel.cn or api.z.ai."
            )
        }
        return try await fetchUsage(
            token: local.authToken,
            baseUrl: local.baseURL,
            source: SourceInfo(mode: "auto", type: "claude-settings")
        )
    }

    public func fetchUsage(with credential: AccountCredential) async throws -> ProviderUsage {
        guard supportedAuthMethods.contains(credential.authMethod) else {
            throw ProviderError(
                "unsupported_auth_method",
                "GLM Coding Plan only accepts API key / auth token credentials."
            )
        }
        let token = credential.credential.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !token.isEmpty else {
            throw ProviderError("missing_token", "GLM auth token is empty.")
        }
        // 尝试从 credential metadata 获取 base URL，否则回退默认值。
        let baseUrl = credential.metadata["baseUrl"]
            ?? credential.metadata["baseURL"]
            ?? "https://open.bigmodel.cn"
        return try await fetchUsage(
            token: token,
            baseUrl: baseUrl,
            source: SourceInfo(mode: "manual", type: "manual-api-key")
        )
    }

    // MARK: - Core

    private func fetchUsage(token: String, baseUrl: String, source: SourceInfo) async throws -> ProviderUsage {
        let quotaRoot = try await fetchQuotaLimit(token: token, baseUrl: baseUrl)

        var usage = ProviderUsage(provider: id, label: displayName)
        usage.source = source
        usage.accountPlan = "Coding Plan"
        usage.usageAccountId = "glm-\(KimiProvider.stableFingerprint(token))"

        var extra: [String: AnyCodable] = [:]

        // 解析 limits 数组
        let data = KimiProvider.dict(quotaRoot["data"]) ?? quotaRoot
        if let limits = data["limits"] as? [Any] {
            for item in limits {
                guard let entry = item as? [String: Any],
                      let type = entry["type"] as? String else { continue }

                switch type {
                case "TOKENS_LIMIT":
                    // 5 小时滚动 Token 用量窗口（primary，重置约每 5 小时一次）。
                    if let window = parseLimitWindow(entry) {
                        usage.primary = window
                        extra["primaryLabel"] = AnyCodable("5h Window")
                    }
                case "TIME_LIMIT":
                    // 月度 MCP 工具调用限额（含 search-prime / web-reader / zread 明细，重置约月底一次）。
                    if let window = parseLimitWindow(entry) {
                        usage.secondary = window
                        extra["secondaryLabel"] = AnyCodable("Monthly MCP")
                        if let currentValue = KimiProvider.num(entry["currentValue"]),
                           let total = KimiProvider.num(entry["usage"]) {
                            extra["mcpCurrentUsage"] = AnyCodable(Int(currentValue.rounded()))
                            extra["mcpTotal"] = AnyCodable(Int(total.rounded()))
                        }
                    }
                default:
                    break
                }
            }
        }

        // 可选：获取 model-usage 明细
        if let modelUsage = try? await fetchModelUsage(token: token, baseUrl: baseUrl) {
            extra["modelUsage"] = AnyCodable(modelUsage)
        }

        guard usage.primary != nil || usage.secondary != nil else {
            throw ProviderError("empty_usage", "GLM Coding Plan response did not include any quota limits.")
        }

        usage.extra = extra
        return usage
    }

    // MARK: - API Calls

    private func fetchQuotaLimit(token: String, baseUrl: String) async throws -> [String: Any] {
        let baseDomain = Self.normalizeBaseDomain(baseUrl)
        let urlString = "\(baseDomain)/api/monitor/usage/quota/limit"

        guard let url = URL(string: urlString) else {
            throw ProviderError("invalid_url", "Invalid GLM API URL: \(urlString)")
        }

        var request = URLRequest(url: url, timeoutInterval: timeoutSeconds)
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue(token, forHTTPHeaderField: "Authorization")
        request.setValue(Self.userAgent, forHTTPHeaderField: "User-Agent")

        let (data, response) = try await URLSession.shared.data(for: request)

        if let http = response as? HTTPURLResponse {
            guard (200..<300).contains(http.statusCode) else {
                if http.statusCode == 401 || http.statusCode == 403 {
                    throw ProviderError("invalid_credentials", "GLM auth token is invalid or unauthorized.")
                }
                throw ProviderError("http_error", "GLM quota request failed (HTTP \(http.statusCode)).")
            }
        }

        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw ProviderError("parse_failed", "GLM quota endpoint returned invalid JSON.")
        }

        return json
    }

    private func fetchModelUsage(token: String, baseUrl: String) async throws -> [[String: Any]] {
        let baseDomain = Self.normalizeBaseDomain(baseUrl)
        let now = Date()
        let startDate = Calendar.current.date(byAdding: .day, value: -1, to: Calendar.current.date(bySettingHour: Calendar.current.component(.hour, from: now), minute: 0, second: 0, of: now)!)!
        let endDate = Calendar.current.date(bySettingHour: Calendar.current.component(.hour, from: now), minute: 59, second: 59, of: now)!

        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss"
        let startTime = formatter.string(from: startDate)
        let endTime = formatter.string(from: endDate)

        let urlString = "\(baseDomain)/api/monitor/usage/model-usage?startTime=\(startTime.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? startTime)&endTime=\(endTime.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? endTime)"

        guard let url = URL(string: urlString) else { return [] }

        var request = URLRequest(url: url, timeoutInterval: timeoutSeconds)
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue(token, forHTTPHeaderField: "Authorization")
        request.setValue(Self.userAgent, forHTTPHeaderField: "User-Agent")

        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            return []
        }

        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return []
        }
        return (json["data"] as? [[String: Any]]) ?? []
    }

    // MARK: - Parsing

    private func parseLimitWindow(_ entry: [String: Any]) -> RawQuotaWindow? {
        guard let percentage = KimiProvider.num(entry["percentage"]) else { return nil }

        let usedPct = min(100, max(0, percentage))
        let remainingPct = 100 - usedPct

        var window = RawQuotaWindow()
        window.usedPercent = usedPct
        window.remainingPercent = remainingPct

        // TIME_LIMIT 条目可能包含绝对值
        if let currentValue = KimiProvider.num(entry["currentValue"]),
           let total = KimiProvider.num(entry["usage"]), total > 0 {
            window.entitlement = Int(total.rounded())
            window.remaining = Int(max(0, total - currentValue).rounded())
        }

        // nextResetTime（毫秒级时间戳）→ 该窗口的下次重置时刻；由 normalizer 透出到卡片。
        if let resetMs = KimiProvider.num(entry["nextResetTime"]), resetMs > 0 {
            window.resetAt = SharedFormatters.iso8601String(from: Date(timeIntervalSince1970: resetMs / 1000))
        }

        return window
    }

    // MARK: - URL Helpers

    /// 从 ANTHROPIC_BASE_URL 提取 protocol + host 部分（去掉 /api/anthropic 等路径）。
    static func normalizeBaseDomain(_ urlString: String) -> String {
        guard let parsed = URL(string: urlString) else {
            return urlString
        }
        return "\(parsed.scheme ?? "https")://\(parsed.host ?? "open.bigmodel.cn")"
    }

    /// 检查 URL 是否指向 GLM 平台。
    static func isGlmBaseURL(_ urlString: String) -> Bool {
        let lower = urlString.lowercased()
        return glmBaseDomains.contains(where: { lower.contains($0) })
    }

    // MARK: - Local Credential Discovery

    public struct GlmLocalCredential: Sendable {
        public let authToken: String
        public let baseURL: String
        public let sourcePath: String
    }

    /// 从 `~/.claude/settings.json` 发现 GLM Coding Plan 的 ANTHROPIC_AUTH_TOKEN + ANTHROPIC_BASE_URL。
    public static func discoverLocalCredentials() -> [GlmLocalCredential] {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        let path = "\(home)/.claude/settings.json"
        guard let data = try? Data(contentsOf: URL(fileURLWithPath: path)),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let env = json["env"] as? [String: Any] else {
            return []
        }

        guard let authToken = (env["ANTHROPIC_AUTH_TOKEN"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
              !authToken.isEmpty,
              let baseURL = (env["ANTHROPIC_BASE_URL"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
              !baseURL.isEmpty,
              isGlmBaseURL(baseURL) else {
            return []
        }

        return [GlmLocalCredential(
            authToken: authToken,
            baseURL: normalizeBaseDomain(baseURL),
            sourcePath: path
        )]
    }
}
