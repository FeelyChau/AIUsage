import Foundation
import os.log
import QuotaBackend
import QuotaServerCore

private let startupLog = Logger(subsystem: "com.aiusage.quotaserver", category: "Startup")

setbuf(stdout, nil)
setbuf(stderr, nil)

// MARK: - QuotaServer Entry Point
// Usage: swift run QuotaServer [--port 4318] [--host 0.0.0.0]
//
// 仅提供 provider 用量查询（GET /api/dashboard、GET /api/provider/:id、/api/providers），
// 不再提供 Claude Code / Codex 代理转发能力——用量统计由 AIUsage 通过本地 JSONL 完成。

let args = parseArgs()
let host = args["host"] ?? "127.0.0.1"
let port = Int(args["port"] ?? "4318") ?? 4318

startupLog.info("QuotaServer starting on \(host):\(port)")

let server = QuotaHTTPServer(host: host, port: port)
try await server.run()

private func parseArgs() -> [String: String] {
    var result: [String: String] = [:]
    let args = CommandLine.arguments.dropFirst()
    var index = args.startIndex

    while index < args.endIndex {
        let arg = args[index]
        if arg.hasPrefix("--") {
            let key = String(arg.dropFirst(2))
            let nextIndex = args.index(after: index)
            if nextIndex < args.endIndex && !args[nextIndex].hasPrefix("--") {
                result[key] = args[nextIndex]
                index = args.index(after: nextIndex)
                continue
            }
        }
        index = args.index(after: index)
    }

    return result
}
