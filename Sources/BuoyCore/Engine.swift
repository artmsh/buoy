import Foundation

public enum TurnEvent: Sendable {
    case delta(String)
    /// The model is consulting the archive or its notes.
    case tool(String)
    case memory(MemoryOp)
}

public struct TurnResult: Sendable {
    public var text: String
    public var memoryOps: [MemoryOp]
    public var toolCalls: [String]
}

/// Runs one assistant turn: context, model call, tool loop.
public struct DialogEngine: Sendable {
    public static let maxRounds = 6

    let store: DataStore
    let settings: Settings
    let client: ResponsesClient

    public init(store: DataStore, settings: Settings, transport: any LLMTransport = URLSessionTransport()) {
        self.store = store
        self.settings = settings
        self.client = ResponsesClient(settings: settings, transport: transport)
    }

    func buildInput(for dialog: Dialog, closing: Bool, now: Date) throws -> [JSONValue] {
        let context = ContextBuilder.context(
            dialog: dialog, dialogs: try store.dialogs.all(), records: try store.records.all(),
            notes: store.memory.list(), settings: settings, closing: closing, now: now)
        var input = [ResponsesClient.message(role: "developer", text: context)]
        for message in dialog.messages {
            switch message.role {
            case .user: input.append(ResponsesClient.message(role: "user", text: message.text))
            case .assistant: input.append(ResponsesClient.message(role: "assistant", text: message.text))
            case .event: input.append(ResponsesClient.message(role: "developer", text: "[\(message.text)]"))
            }
        }
        return input
    }

    /// Produces the assistant's next message for `dialog`. The caller appends
    /// it to the transcript; the engine itself only ever writes memory.
    public func reply(
        to dialog: Dialog, closing: Bool = false, now: Date = Date(),
        onEvent: @Sendable (TurnEvent) async -> Void = { _ in }
    ) async throws -> TurnResult {
        let executor = ToolExecutor(dialogs: store.dialogs, records: store.records, memory: store.memory)
        var input = try buildInput(for: dialog, closing: closing, now: now)
        var result = TurnResult(text: "", memoryOps: [], toolCalls: [])

        for _ in 0..<Self.maxRounds {
            let request = LLMRequest(
                instructions: Prompts.system(companion: settings.companionName), input: input,
                tools: ToolExecutor.schemas, sessionID: dialog.id)
            let response = try await client.send(request) { delta in await onEvent(.delta(delta)) }
            if !response.text.isEmpty {
                result.text += (result.text.isEmpty ? "" : "\n\n") + response.text
            }
            let calls = response.calls
            if calls.isEmpty { break }

            // Stateless API: the model's own items go back with the outputs.
            input.append(contentsOf: response.items)
            if !response.text.isEmpty { await onEvent(.delta("\n\n")) }
            for call in calls {
                result.toolCalls.append(call.name)
                await onEvent(.tool(call.name))
                let outcome = executor.run(name: call.name, arguments: call.arguments)
                if let op = outcome.memoryOp {
                    result.memoryOps.append(op)
                    await onEvent(.memory(op))
                }
                input.append(["type": "function_call_output", "call_id": .string(call.callID), "output": .string(outcome.output)])
            }
        }
        result.text = result.text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !result.text.isEmpty else { throw LLMError.empty }
        return result
    }

    // MARK: Generated quiz

    static let quizTool: JSONValue = {
        let topics = Distortions.all.map(\.id).joined(separator: ", ")
        let item: JSONValue = [
            "type": "object", "additionalProperties": false,
            "required": ["question", "options", "correct_index", "explanation", "topic"],
            "properties": [
                "question": ["type": "string"],
                "options": ["type": "array", "items": ["type": "string"], "description": "Exactly four options."],
                "correct_index": ["type": "integer", "description": "0-3"],
                "explanation": ["type": "string"],
                "topic": ["type": "string", "description": .string("One of \(topics) when the question is about that distortion; otherwise a short topic label.")],
            ],
        ]
        let parameters: JSONValue = [
            "type": "object", "additionalProperties": false, "required": ["title", "items"],
            "properties": [
                "title": ["type": "string", "description": "Short title, under 50 characters."],
                "items": ["type": "array", "items": item],
            ],
        ]
        return ["type": "function", "name": "deliver_quiz", "description": "Deliver the finished quiz.", "strict": true, "parameters": parameters]
    }()

    /// A five-question quiz tailored to the person's history.
    public func generateQuiz(count: Int = 5, now: Date = Date()) async throws -> (title: String, items: [KnowledgeItem]) {
        let records = try store.records.all()
        let lang = L10n.resolve(settings.language)
        let context = L10n.english {
            """
            Write a quiz of exactly \(count) questions, in \(lang.englishName). The distortions are called, in the learner's interface: \(L10n.using(lang) { Distortions.all.map { tr($0.name) }.joined(separator: ", ") }).

            \(ContextBuilder.memorySection(store.memory.list()))

            \(ContextBuilder.digest(records: records, now: now))
            """
        }
        let request = LLMRequest(
            instructions: Prompts.quizSystem, input: [ResponsesClient.message(role: "user", text: context)],
            tools: [Self.quizTool], toolChoice: ["type": "function", "name": "deliver_quiz"], sessionID: "quiz-" + IDs.make(now))
        let response = try await client.send(request)
        guard let call = response.calls.first(where: { $0.name == "deliver_quiz" }), let payload = JSONValue.parse(call.arguments) else {
            throw LLMError.empty
        }
        let items = (payload["items"]?.array ?? []).enumerated().compactMap { index, item -> KnowledgeItem? in
            let options = (item["options"]?.array ?? []).compactMap(\.string)
            guard let question = item["question"]?.string, options.count >= 2,
                  let correct = item["correct_index"]?.int, options.indices.contains(correct)
            else { return nil }
            return KnowledgeItem(
                id: "gen-\(index)", prompt: question, options: options, correctIndex: correct,
                explanation: item["explanation"]?.string ?? "", topic: item["topic"]?.string ?? "")
        }
        guard !items.isEmpty else { throw LLMError.empty }
        return (payload["title"]?.string ?? tr("Quiz"), items)
    }
}
