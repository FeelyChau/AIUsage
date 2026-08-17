import Foundation
import Network
import os.log
import QuotaBackend

let httpLog = Logger(subsystem: "com.aiusage.quotaserver", category: "HTTP")

enum QuotaHTTPServerError: LocalizedError {
    case invalidPort(Int)

    var errorDescription: String? {
        switch self {
        case .invalidPort(let port):
            return "Invalid server port \(port). Use a value from 1 through 65535."
        }
    }
}

// MARK: - Lightweight HTTP Server
// Uses Network.framework (no external dependencies) to serve the same JSON API
// as the original Node.js backend.

public final class QuotaHTTPServer: @unchecked Sendable {
    let host: String
    let port: Int
    let engine = ProviderEngine()
    private let lifecycleQueue = DispatchQueue(label: "com.aiusage.quotaserver.lifecycle")
    private var ipv4Listener: NWListener?
    private var ipv6Listener: NWListener?
    private var stopContinuation: CheckedContinuation<Void, Never>?

    public init(host: String, port: Int) {
        self.host = host
        self.port = port
    }

    deinit {
        stop()
    }

    public func start() async throws {
        let isRunning = lifecycleQueue.sync { ipv4Listener != nil }
        if isRunning {
            return
        }

        guard (1...65_535).contains(port),
              let nwPort = NWEndpoint.Port(rawValue: UInt16(port)) else {
            throw QuotaHTTPServerError.invalidPort(port)
        }
        let nwHost = NWEndpoint.Host(host)

        let listener4 = try await startIPv4Listener(host: nwHost, port: nwPort)
        let (listener6, ipv6Active) = startIPv6Listener(port: nwPort)

        lifecycleQueue.sync {
            ipv4Listener = listener4
            ipv6Listener = listener6
        }

        logStartup(ipv6Active: ipv6Active)
    }

    public func stop() {
        let state = lifecycleQueue.sync { () -> (NWListener?, NWListener?, CheckedContinuation<Void, Never>?) in
            let currentState = (ipv4Listener, ipv6Listener, stopContinuation)
            ipv4Listener = nil
            ipv6Listener = nil
            stopContinuation = nil
            return currentState
        }

        state.0?.cancel()
        state.1?.cancel()
        state.2?.resume()
    }

    public func run() async throws {
        try await start()
        await withCheckedContinuation { (cont: CheckedContinuation<Void, Never>) in
            let shouldResumeImmediately = lifecycleQueue.sync { () -> Bool in
                if ipv4Listener == nil {
                    return true
                }
                stopContinuation = cont
                return false
            }
            if shouldResumeImmediately {
                cont.resume()
            }
        }
    }

    private func startIPv4Listener(host: NWEndpoint.Host, port: NWEndpoint.Port) async throws -> NWListener {
        final class ListenerStartState: @unchecked Sendable {
            private let lock = NSLock()
            private var hasResolved = false

            func resolve(
                continuation: CheckedContinuation<Void, Error>,
                result: Result<Void, Error>
            ) {
                lock.lock()
                defer { lock.unlock() }
                guard !hasResolved else { return }
                hasResolved = true
                continuation.resume(with: result)
            }
        }

        let params = NWParameters.tcp
        params.requiredLocalEndpoint = NWEndpoint.hostPort(host: host, port: port)
        let listener = try NWListener(using: params)
        listener.newConnectionHandler = { [weak self] connection in
            guard let self else { return }
            Task { await self.handleConnection(connection) }
        }

        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            let startState = ListenerStartState()
            listener.stateUpdateHandler = { [weak self] state in
                switch state {
                case .ready:
                    startState.resolve(continuation: continuation, result: .success(()))
                case .failed(let error):
                    startState.resolve(continuation: continuation, result: .failure(error))
                    self?.handlePrimaryListenerExit(error: error)
                case .cancelled:
                    startState.resolve(continuation: continuation, result: .failure(CancellationError()))
                    self?.handlePrimaryListenerExit(error: nil)
                default:
                    break
                }
            }
            listener.start(queue: .global())
        }

        return listener
    }

    private func startIPv6Listener(port: NWEndpoint.Port) -> (NWListener?, Bool) {
        do {
            let params = NWParameters.tcp
            params.requiredLocalEndpoint = NWEndpoint.hostPort(host: "::1", port: port)
            let listener = try NWListener(using: params)
            listener.newConnectionHandler = { [weak self] connection in
                guard let self else { return }
                Task { await self.handleConnection(connection) }
            }
            listener.stateUpdateHandler = { state in
                if case .failed(let error) = state {
                    httpLog.debug("IPv6 listener unavailable: \(error.localizedDescription, privacy: .public)")
                }
            }
            listener.start(queue: .global())
            return (listener, true)
        } catch {
            return (nil, false)
        }
    }

    private func handlePrimaryListenerExit(error: Error?) {
        if let error {
            httpLog.error("Listener failed: \(error.localizedDescription, privacy: .public)")
        }

        let continuation = lifecycleQueue.sync { () -> CheckedContinuation<Void, Never>? in
            ipv4Listener = nil
            ipv6Listener = nil
            let waiter = stopContinuation
            stopContinuation = nil
            return waiter
        }
        continuation?.resume()
    }

    private func logStartup(ipv6Active: Bool) {
        let proto = ipv6Active ? "(IPv4 + IPv6)" : "(IPv4)"
        httpLog.info("QuotaServer listening on \(self.host):\(self.port) \(proto)")
        httpLog.info("Endpoints:")
        httpLog.info("  GET /api/dashboard")
        httpLog.info("  GET /api/provider/:id")
        httpLog.info("  GET /api/providers")
        httpLog.info("  GET /api/health")
        httpLog.info("  GET /health")
    }

    // MARK: - Connection Handling

    func handleConnection(_ connection: NWConnection) async {
        connection.start(queue: .global())
        guard let requestData = await receiveData(connection) else {
            connection.cancel()
            return
        }

        let request = parseHTTPRequest(requestData)
        let response = await routeRequest(request)
        await sendResponse(connection, response: response)
        connection.cancel()
    }

    private func routeRequest(_ request: HTTPRequest) async -> HTTPResponse {
        let path = request.path.split(separator: "?").first.map(String.init) ?? request.path
        let queryItems = parseQueryItems(request.path)
        let corsHeaders = [
            "Access-Control-Allow-Origin": "*",
            "Access-Control-Allow-Methods": "GET, POST, DELETE, OPTIONS",
            "Access-Control-Allow-Headers": "Content-Type, x-api-key, authorization, anthropic-version, anthropic-beta"
        ]

        if request.method == "OPTIONS" {
            return HTTPResponse(status: 204, headers: corsHeaders, body: "")
        }

        switch (request.method, path) {
        case ("GET", "/health"), ("GET", "/api/health"):
            let generatedAt = SharedFormatters.iso8601String(from: Date())
            return jsonResponse(
                [
                    "ok": true,
                    "generatedAt": generatedAt
                ],
                headers: corsHeaders
            )

        case ("GET", "/api/providers"):
            let providers = ProviderRegistry.allProviders().map { ["id": $0.id, "displayName": $0.displayName, "description": $0.description] }
            return jsonResponse(providers, headers: corsHeaders)

        case ("GET", "/api/dashboard"):
            httpLog.debug("→ GET /api/dashboard")
            let ids = queryItems["ids"]?
                .split(separator: ",")
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
            let snapshot = await engine.fetchAll(ids: ids)
            return jsonResponse(encodable: snapshot, headers: corsHeaders)

        case ("GET", _) where path.hasPrefix("/api/provider/"):
            let providerId = String(path.dropFirst("/api/provider/".count))
            httpLog.debug("→ GET /api/provider/\(providerId)")
            guard let result = await engine.fetchSingle(id: providerId) else {
                return jsonResponse(["error": "Provider '\(providerId)' not found"], status: 404, headers: corsHeaders)
            }
            return jsonResponse(encodable: result, headers: corsHeaders)

        default:
            return jsonResponse(["error": "Not found"], status: 404, headers: corsHeaders)
        }
    }

    // MARK: - HTTP Helpers

    struct HTTPRequest {
        let method: String
        let path: String
        let headers: [String: String]
        let body: Data

        var bodyString: String {
            String(data: body, encoding: .utf8) ?? ""
        }
    }

    struct HTTPResponse {
        let status: Int
        let headers: [String: String]
        let body: Data

        init(status: Int, headers: [String: String], body: String) {
            self.status = status
            self.headers = headers
            self.body = Data(body.utf8)
        }

        init(status: Int, headers: [String: String], bodyData: Data) {
            self.status = status
            self.headers = headers
            self.body = bodyData
        }
    }

    func parseHTTPRequest(_ data: Data) -> HTTPRequest {
        let headerSeparator = Data([13, 10, 13, 10])
        let headerRange = data.range(of: headerSeparator)
        let headerData = headerRange.map { Data(data[..<($0.lowerBound)]) } ?? data
        let bodyData = headerRange.map { Data(data[$0.upperBound...]) } ?? Data()
        let text = String(data: headerData, encoding: .utf8) ?? ""
        let lines = text.components(separatedBy: "\r\n")
        let firstLine = lines.first ?? ""
        let parts = firstLine.components(separatedBy: " ")
        let method = parts.count > 0 ? parts[0] : "GET"
        let path = parts.count > 1 ? parts[1] : "/"

        // Parse headers
        var headers: [String: String] = [:]
        for (index, line) in lines.enumerated() {
            if line.isEmpty {
                break
            }
            if index > 0, let colonIndex = line.firstIndex(of: ":") {
                let key = String(line[..<colonIndex]).trimmingCharacters(in: .whitespaces).lowercased()
                let value = String(line[line.index(after: colonIndex)...]).trimmingCharacters(in: .whitespaces)
                headers[key] = value
            }
        }

        return HTTPRequest(method: method, path: path, headers: headers, body: bodyData)
    }

    private func parseQueryItems(_ path: String) -> [String: String] {
        guard let questionMark = path.firstIndex(of: "?") else { return [:] }
        let query = String(path[path.index(after: questionMark)...])
        var result: [String: String] = [:]

        for pair in query.split(separator: "&") {
            let parts = pair.split(separator: "=", maxSplits: 1).map(String.init)
            guard let key = parts.first, !key.isEmpty else { continue }
            let value = parts.count > 1 ? parts[1].removingPercentEncoding ?? parts[1] : ""
            result[key] = value
        }

        return result
    }

    func jsonResponse(_ object: Any, status: Int = 200, headers: [String: String] = [:]) -> HTTPResponse {
        let body: String
        if let data = try? JSONSerialization.data(withJSONObject: object, options: [.prettyPrinted]),
           let str = String(data: data, encoding: .utf8) {
            body = str
        } else {
            body = "{}"
        }
        var h = headers
        h["Content-Type"] = "application/json"
        h["Content-Length"] = "\(body.utf8.count)"
        return HTTPResponse(status: status, headers: h, body: body)
    }

    func jsonResponse<T: Encodable>(encodable: T, status: Int = 200, headers: [String: String] = [:]) -> HTTPResponse {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .prettyPrinted
        let body: String
        if let data = try? encoder.encode(encodable), let str = String(data: data, encoding: .utf8) {
            body = str
        } else {
            body = "{}"
        }
        var h = headers
        h["Content-Type"] = "application/json"
        h["Content-Length"] = "\(body.utf8.count)"
        return HTTPResponse(status: status, headers: h, body: body)
    }

    private func receiveData(_ connection: NWConnection) async -> Data? {
        // Support larger payloads (up to 10MB) with chunked reading
        let maxSize = 10 * 1024 * 1024 // 10MB
        let headerSeparator = Data([13, 10, 13, 10])
        var accumulated = Data()

        while accumulated.count < maxSize {
            guard let chunk = await receiveChunk(connection) else {
                break
            }
            accumulated.append(chunk)

            // Check if we have a complete HTTP request (headers + body)
            if let headerRange = accumulated.range(of: headerSeparator) {
                let headerText = String(data: accumulated[..<headerRange.lowerBound], encoding: .utf8) ?? ""
                if let contentLength = extractContentLength(from: headerText) {
                    let bodySize = accumulated.count - headerRange.upperBound
                    if bodySize >= contentLength {
                        break
                    }
                } else {
                    // No Content-Length, assume complete once headers are fully received.
                    break
                }
            }
        }

        return accumulated.isEmpty ? nil : accumulated
    }

    private func receiveChunk(_ connection: NWConnection) async -> Data? {
        return await withCheckedContinuation { continuation in
            connection.receive(minimumIncompleteLength: 1, maximumLength: 65536) { data, _, isComplete, error in
                continuation.resume(returning: data)
            }
        }
    }

    private func extractContentLength(from text: String) -> Int? {
        let lines = text.components(separatedBy: "\r\n")
        for line in lines {
            let lower = line.lowercased()
            if lower.hasPrefix("content-length:") {
                let value = line.dropFirst("content-length:".count).trimmingCharacters(in: .whitespaces)
                return Int(value)
            }
        }
        return nil
    }

    func sendResponse(_ connection: NWConnection, response: HTTPResponse) async {
        let statusText = httpStatusText(response.status)
        var headerLines = "HTTP/1.1 \(response.status) \(statusText)\r\n"
        for (key, value) in response.headers {
            headerLines += "\(key): \(value)\r\n"
        }
        headerLines += "\r\n"
        var full = Data(headerLines.utf8)
        full.append(response.body)

        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            connection.send(content: full, completion: .contentProcessed { _ in
                continuation.resume()
            })
        }
    }

    private func httpStatusText(_ code: Int) -> String {
        [
            200: "OK",
            204: "No Content",
            400: "Bad Request",
            401: "Unauthorized",
            404: "Not Found",
            500: "Internal Server Error",
            501: "Not Implemented",
            503: "Service Unavailable",
        ][code] ?? "OK"
    }
}
