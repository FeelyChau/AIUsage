import Foundation

// MARK: - Claude Provider: Local JSONL Scanner
// 扫描 `~/.claude/projects/**/*.jsonl`，从 assistant 消息中提取
// `message.model` + `message.usage.{input_tokens, output_tokens,
// cache_creation_input_tokens, cache_read_input_tokens}` 聚合到日级桶。
// 无定价数据；成本保持 0（下游 UI 也按 token 展示）。

extension ClaudeProvider {

    static let projectsDirectoryName = ".claude/projects"
    static let assistantTypeNeedle = Data("\"type\":\"assistant\"".utf8)
    static let modelFieldNeedle = Data("\"model\":".utf8)
    static let usageFieldNeedle = Data("\"usage\":".utf8)

    func claudeProjectsRoot() -> String {
        (homeDirectory as NSString).appendingPathComponent(Self.projectsDirectoryName)
    }

    func scanLocalJSONLUsage() -> [String: ClaudeAggregateBucket] {
        let root = claudeProjectsRoot()
        guard FileManager.default.fileExists(atPath: root) else { return [:] }

        let files = collectJSONLFiles(under: root)
        guard !files.isEmpty else { return [:] }

        var perDay: [String: ClaudeAggregateBucket] = [:]
        for file in files {
            let parser = ClaudeJSONLUsageParser()
            parser.parse(path: file) { entry in
                guard let dayKey = dayKeyForTimestamp(entry.timestamp) else { return }
                var bucket = perDay[dayKey] ?? .empty
                var model = bucket.models[entry.model] ?? ClaudeModelAggregate(model: entry.model)
                model.totalTokens += entry.totalTokens
                model.inputTokens += entry.inputTokens
                model.outputTokens += entry.outputTokens
                model.cacheCreateTokens += entry.cacheCreateTokens
                model.cacheReadTokens += entry.cacheReadTokens
                model.estimatedCostUsd = 0
                bucket.models[entry.model] = model
                bucket.totalTokens += entry.totalTokens
                bucket.usageRows += 1
                perDay[dayKey] = bucket
            }
        }
        return perDay
    }

    private func collectJSONLFiles(under root: String) -> [String] {
        let fm = FileManager.default
        guard let enumerator = fm.enumerator(
            at: URL(fileURLWithPath: root),
            includingPropertiesForKeys: [.isRegularFileKey],
            options: [.skipsHiddenFiles]
        ) else { return [] }

        var results: [String] = []
        for case let url as URL in enumerator {
            guard url.pathExtension == "jsonl" else { continue }
            let values = try? url.resourceValues(forKeys: [.isRegularFileKey])
            guard values?.isRegularFile == true else { continue }
            results.append(url.path)
        }
        return results
    }

    private func dayKeyForTimestamp(_ timestamp: Date) -> String? {
        let cal = calendar()
        let day = cal.startOfDay(for: timestamp)
        let formatter = DateFormatter()
        formatter.calendar = cal
        formatter.timeZone = timeZone
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.string(from: day)
    }

    fileprivate struct UsageEntry {
        let model: String
        let timestamp: Date
        let inputTokens: Int
        let outputTokens: Int
        let cacheReadTokens: Int
        let cacheCreateTokens: Int
        var totalTokens: Int {
            inputTokens + outputTokens + cacheReadTokens + cacheCreateTokens
        }
    }

    fileprivate final class ClaudeJSONLUsageParser {
        private var buffer = Data()
        private let maxLineBytes = 4 * 1024 * 1024
        private let timestampFormatters: [DateFormatter] = {
            let patterns = [
                "yyyy-MM-dd'T'HH:mm:ss.SSSXXXXX",
                "yyyy-MM-dd'T'HH:mm:ssXXXXX"
            ]
            return patterns.map { p -> DateFormatter in
                let f = DateFormatter()
                f.locale = Locale(identifier: "en_US_POSIX")
                f.timeZone = TimeZone(secondsFromGMT: 0)
                f.dateFormat = p
                return f
            }
        }()

        func parse(path: String, onEntry: (UsageEntry) -> Void) {
            guard let handle = try? FileHandle(forReadingFrom: URL(fileURLWithPath: path)) else { return }
            defer { try? handle.close() }

            while true {
                let chunk = (try? handle.read(upToCount: 64 * 1024)) ?? Data()
                if chunk.isEmpty { break }
                buffer.append(chunk)

                while let newlineRange = buffer.range(of: Data([0x0A])) {
                    let line = buffer.subdata(in: 0..<newlineRange.lowerBound)
                    buffer.removeSubrange(0..<newlineRange.upperBound)
                    processLine(line, onEntry: onEntry)
                }
                if buffer.count > maxLineBytes {
                    processLine(buffer, onEntry: onEntry)
                    buffer.removeAll(keepingCapacity: false)
                }
            }
            if !buffer.isEmpty {
                processLine(buffer, onEntry: onEntry)
                buffer.removeAll(keepingCapacity: false)
            }
        }

        private func processLine(_ line: Data, onEntry: (UsageEntry) -> Void) {
            guard !line.isEmpty,
                  line.range(of: Self.assistantTypeNeedle) != nil,
                  line.range(of: Self.usageFieldNeedle) != nil else { return }

            guard let json = try? JSONSerialization.jsonObject(with: line) as? [String: Any],
                  let message = json["message"] as? [String: Any],
                  let model = message["model"] as? String,
                  let usage = message["usage"] as? [String: Any] else { return }

            let timestampString = json["timestamp"] as? String ?? ""
            guard let date = parseTimestamp(timestampString) else { return }

            let entry = UsageEntry(
                model: model,
                timestamp: date,
                inputTokens: usage["input_tokens"] as? Int ?? 0,
                outputTokens: usage["output_tokens"] as? Int ?? 0,
                cacheReadTokens: usage["cache_read_input_tokens"] as? Int ?? 0,
                cacheCreateTokens: usage["cache_creation_input_tokens"] as? Int ?? 0
            )
            onEntry(entry)
        }

        private func parseTimestamp(_ string: String) -> Date? {
            for f in timestampFormatters {
                if let d = f.date(from: string) { return d }
            }
            return nil
        }

        private static let assistantTypeNeedle = Data("\"type\":\"assistant\"".utf8)
        private static let usageFieldNeedle = Data("\"usage\":".utf8)
    }
}
