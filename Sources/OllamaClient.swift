import Foundation

/// Immutable, Sendable snapshot of the settings the networking layer needs, so
/// it never touches `AppSettings` off the main actor.
struct OllamaConfig: Sendable {
    var endpoints: [URL]
    var cfClientId: String
    var cfClientSecret: String
    var numCtx: Int
    var think: Bool
}

struct OllamaModel: Decodable, Identifiable, Hashable {
    let name: String
    var id: String { name }
}

/// One incremental piece of a streamed reply.
struct ChatDelta: Sendable {
    var content: String = ""
    var thinking: String = ""
    var done: Bool = false
    /// The `X-LB-Backend` header from the load balancer, if present (set once).
    var backend: String?
}

enum OllamaError: LocalizedError {
    case noEndpoint
    case http(Int, String)
    case transport(String)

    var errorDescription: String? {
        switch self {
        case .noEndpoint:
            return "No endpoint configured. Set a Base URL in Settings."
        case .http(let code, let body):
            let b = body.trimmingCharacters(in: .whitespacesAndNewlines)
            return "Server returned HTTP \(code)" + (b.isEmpty ? "" : ": \(b)")
        case .transport(let m):
            return m
        }
    }
}

struct OllamaClient {
    let config: OllamaConfig

    // MARK: URL + request helpers

    private func url(_ base: URL, _ path: String) -> URL {
        var s = base.absoluteString
        if s.hasSuffix("/") { s.removeLast() }
        return URL(string: s + "/" + path) ?? base
    }

    private func request(_ base: URL, _ path: String) -> URLRequest {
        var req = URLRequest(url: url(base, path))
        if !config.cfClientId.isEmpty {
            req.setValue(config.cfClientId, forHTTPHeaderField: "CF-Access-Client-Id")
        }
        if !config.cfClientSecret.isEmpty {
            req.setValue(config.cfClientSecret, forHTTPHeaderField: "CF-Access-Client-Secret")
        }
        return req
    }

    // MARK: /api/tags

    func fetchModels() async throws -> [OllamaModel] {
        guard !config.endpoints.isEmpty else { throw OllamaError.noEndpoint }
        var lastError: Error = OllamaError.noEndpoint
        for base in config.endpoints {
            do {
                var req = request(base, "api/tags")
                req.timeoutInterval = 15
                let (data, resp) = try await URLSession.shared.data(for: req)
                guard let http = resp as? HTTPURLResponse else {
                    throw OllamaError.transport("No HTTP response from \(base.absoluteString)")
                }
                guard (200..<300).contains(http.statusCode) else {
                    throw OllamaError.http(http.statusCode, String(data: data, encoding: .utf8) ?? "")
                }
                struct TagsResponse: Decodable { let models: [OllamaModel] }
                return try JSONDecoder().decode(TagsResponse.self, from: data).models
            } catch {
                lastError = error
            }
        }
        throw lastError
    }

    /// Human-readable reachability check for the Settings screen.
    func test() async -> String {
        do {
            let models = try await fetchModels()
            let names = models.prefix(6).map(\.name).joined(separator: ", ")
            return "Connected — \(models.count) model(s): \(names)\(models.count > 6 ? "…" : "")"
        } catch {
            return "Failed: " + ((error as? LocalizedError)?.errorDescription ?? error.localizedDescription)
        }
    }

    // MARK: /api/chat (streaming NDJSON)

    func streamChat(model: String, messages: [ChatMessage]) -> AsyncThrowingStream<ChatDelta, Error> {
        let config = self.config
        return AsyncThrowingStream { continuation in
            let task = Task {
                guard !config.endpoints.isEmpty else {
                    continuation.finish(throwing: OllamaError.noEndpoint)
                    return
                }

                // Build the request body once.
                var payloadMessages: [[String: Any]] = []
                for m in messages where !m.content.isEmpty {
                    payloadMessages.append(["role": m.role.rawValue, "content": m.content])
                }
                var body: [String: Any] = [
                    "model": model,
                    "messages": payloadMessages,
                    "stream": true,
                    "options": ["num_ctx": config.numCtx],
                ]
                if config.think { body["think"] = true }
                let httpBody = (try? JSONSerialization.data(withJSONObject: body)) ?? Data()

                var lastError: Error = OllamaError.noEndpoint
                var started = false

                for base in config.endpoints {
                    if Task.isCancelled { continuation.finish(); return }
                    do {
                        var req = request(base, "api/chat")
                        req.httpMethod = "POST"
                        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
                        req.httpBody = httpBody
                        req.timeoutInterval = 600

                        let (bytes, resp) = try await URLSession.shared.bytes(for: req)
                        guard let http = resp as? HTTPURLResponse else {
                            throw OllamaError.transport("No HTTP response from \(base.absoluteString)")
                        }
                        guard (200..<300).contains(http.statusCode) else {
                            var errBody = ""
                            for try await line in bytes.lines {
                                errBody += line
                                if errBody.count > 800 { break }
                            }
                            throw OllamaError.http(http.statusCode, errBody)
                        }

                        started = true
                        let backend = http.value(forHTTPHeaderField: "X-LB-Backend")
                        var sentBackend = false

                        for try await line in bytes.lines {
                            if Task.isCancelled { break }
                            let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
                            if trimmed.isEmpty { continue }
                            guard let data = trimmed.data(using: .utf8),
                                  let chunk = try? JSONDecoder().decode(StreamChunk.self, from: data) else {
                                continue
                            }
                            var delta = ChatDelta()
                            if !sentBackend {
                                delta.backend = backend
                                sentBackend = true
                            }
                            delta.content = chunk.message?.content ?? ""
                            delta.thinking = chunk.message?.thinking ?? ""
                            delta.done = chunk.done ?? false
                            continuation.yield(delta)
                            if delta.done {
                                continuation.finish()
                                return
                            }
                        }
                        continuation.finish()
                        return
                    } catch {
                        lastError = error
                        // Once bytes have started flowing from an endpoint, don't
                        // retry a different one — it would duplicate the reply.
                        if started {
                            continuation.finish(throwing: error)
                            return
                        }
                    }
                }
                continuation.finish(throwing: lastError)
            }
            continuation.onTermination = { @Sendable _ in task.cancel() }
        }
    }

    private struct StreamChunk: Decodable {
        struct Msg: Decodable {
            let content: String?
            let thinking: String?
        }
        let message: Msg?
        let done: Bool?
    }
}
