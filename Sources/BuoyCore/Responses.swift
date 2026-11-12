import Foundation

public enum LLMError: Error, LocalizedError, Equatable {
    case badURL(String)
    case http(Int, String)
    /// HTTP 429: every upstream account is rate-limited. Seconds until retry, if the server said.
    case busy(retryAfter: Int?)
    case failed(String)
    case empty

    public var errorDescription: String? {
        switch self {
        case .badURL(let url): tr("The model address is not a valid URL: %@", url)
        case .http(let status, let body): tr("The model endpoint answered HTTP %@. %@", "\(status)", String(body.prefix(300)))
        case .busy(let seconds):
            if let seconds, seconds > 0 {
                tr("The model is rate-limited right now (HTTP 429). It should be available again in about %@ min.", "\(max(1, Int((Double(seconds) / 60).rounded(.up))))")
            } else {
                tr("The model is rate-limited right now (HTTP 429). Try again in a little while.")
            }
        case .failed(let why): tr("The model could not finish: %@", why)
        case .empty: tr("The model returned no text.")
        }
    }
}

/// Seam for tests: yields the JSON payload of each `data:` line of the stream.
public protocol LLMTransport: Sendable {
    func events(for request: URLRequest) async throws -> AsyncThrowingStream<JSONValue, Error>
}

public struct URLSessionTransport: LLMTransport {
    public init() {}

    public func events(for request: URLRequest) async throws -> AsyncThrowingStream<JSONValue, Error> {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 300
        let session = URLSession(configuration: config)
        let (bytes, response) = try await session.bytes(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        if status == 429 {
            let header = (response as? HTTPURLResponse)?.value(forHTTPHeaderField: "Retry-After")
            session.invalidateAndCancel()
            throw LLMError.busy(retryAfter: header.flatMap { Int($0) })
        }
        guard status == 200 else {
            var body = ""
            for try await line in bytes.lines {
                body += line + "\n"
                if body.count > 2000 { break }
            }
            throw LLMError.http(status, body)
        }
        return AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    // `lines` drops blank lines, so events are delimited by
                    // their own `data:` line; each carries its type in the JSON.
                    for try await line in bytes.lines {
                        guard line.hasPrefix("data:") else { continue }
                        let payload = line.dropFirst(5).trimmingCharacters(in: .whitespaces)
                        if payload == "[DONE]" { break }
                        if let value = JSONValue.parse(payload) { continuation.yield(value) }
                    }
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
                session.invalidateAndCancel()
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }
}

public struct LLMRequest: Sendable {
    public var instructions: String
    public var input: [JSONValue]
    public var tools: [JSONValue] = []
    public var toolChoice: JSONValue?
    public var sessionID: String
}

public struct LLMResponse: Sendable {
    /// Output items exactly as received; echoed back when a tool loop continues.
    public var items: [JSONValue] = []
    public var text = ""

    public struct Call: Sendable {
        public var callID: String
        public var name: String
        public var arguments: String
    }

    public var calls: [Call] {
        items.compactMap { item in
            guard item["type"]?.string == "function_call", let id = item["call_id"]?.string, let name = item["name"]?.string else { return nil }
            return Call(callID: id, name: name, arguments: item["arguments"]?.string ?? "{}")
        }
    }
}

/// OpenAI Responses API over SSE, stateless (`store: false`, full history each call).
public struct ResponsesClient: Sendable {
    let settings: Settings
    let transport: any LLMTransport

    public init(settings: Settings, transport: any LLMTransport = URLSessionTransport()) {
        self.settings = settings
        self.transport = transport
    }

    public static func message(role: String, text: String) -> JSONValue {
        let type: JSONValue = role == "assistant" ? "output_text" : "input_text"
        return ["role": .string(role), "content": [["type": type, "text": .string(text)]]]
    }

    func body(for request: LLMRequest) -> JSONValue {
        var body: [String: JSONValue] = [
            "model": .string(settings.modelName),
            "stream": true,
            "store": false,
            "reasoning": ["effort": .string(settings.effort), "summary": "auto"],
            "include": ["reasoning.encrypted_content"],
            "instructions": .string(request.instructions),
            "input": .array(request.input),
        ]
        if !request.tools.isEmpty {
            body["tools"] = .array(request.tools)
            body["tool_choice"] = request.toolChoice ?? "auto"
            body["parallel_tool_calls"] = true
        }
        return .object(body)
    }

    func urlRequest(for request: LLMRequest) throws -> URLRequest {
        let base = settings.baseURL.hasSuffix("/") ? String(settings.baseURL.dropLast()) : settings.baseURL
        guard let url = URL(string: base + "/responses"), url.scheme?.hasPrefix("http") == true else {
            throw LLMError.badURL(settings.baseURL)
        }
        var http = URLRequest(url: url)
        http.httpMethod = "POST"
        http.setValue("application/json", forHTTPHeaderField: "Content-Type")
        http.setValue("text/event-stream", forHTTPHeaderField: "Accept")
        http.setValue("Bearer \(settings.bearer)", forHTTPHeaderField: "Authorization")
        // llm-gateway.example keeps a session on one upstream account by this header.
        http.setValue(request.sessionID, forHTTPHeaderField: "session-id")
        http.httpBody = Data(body(for: request).serialized().utf8)
        return http
    }

    public func send(_ request: LLMRequest, onDelta: @Sendable (String) async -> Void = { _ in }) async throws -> LLMResponse {
        var response = LLMResponse()
        for try await event in try await transport.events(for: urlRequest(for: request)) {
            switch event["type"]?.string {
            case "response.output_text.delta":
                if let delta = event["delta"]?.string {
                    response.text += delta
                    await onDelta(delta)
                }
            case "response.output_item.done":
                if let item = event["item"] { response.items.append(item) }
            case "response.failed", "response.incomplete":
                let error = event["response"]?["error"]?["message"]?.string
                    ?? event["response"]?["incomplete_details"]?["reason"]?.string ?? "no reason given"
                throw LLMError.failed(error)
            case "error":
                throw LLMError.failed(event["message"]?.string ?? event["error"]?["message"]?.string ?? event.serialized())
            default:
                break
            }
        }
        return response
    }
}
