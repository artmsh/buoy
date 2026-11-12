import Foundation
import Testing

@testable import BuoyCore

/// Replays canned SSE payloads, one script per model call, and records requests.
final class ScriptedTransport: LLMTransport, @unchecked Sendable {
    private let lock = NSLock()
    private var scripts: [[JSONValue]]
    private(set) var bodies: [JSONValue] = []
    private(set) var headers: [[String: String]] = []

    init(_ scripts: [[JSONValue]]) { self.scripts = scripts }

    func events(for request: URLRequest) async throws -> AsyncThrowingStream<JSONValue, Error> {
        let script: [JSONValue] = lock.withLock {
            bodies.append(JSONValue.parse(String(decoding: request.httpBody ?? Data(), as: UTF8.self)) ?? .null)
            headers.append(request.allHTTPHeaderFields ?? [:])
            return scripts.isEmpty ? [] : scripts.removeFirst()
        }
        return AsyncThrowingStream { continuation in
            for event in script { continuation.yield(event) }
            continuation.finish()
        }
    }
}

func textEvents(_ text: String) -> [JSONValue] {
    [
        ["type": "response.output_text.delta", "delta": .string(String(text.prefix(4)))],
        ["type": "response.output_text.delta", "delta": .string(String(text.dropFirst(4)))],
        ["type": "response.output_item.done", "item": ["type": "message", "role": "assistant", "content": [["type": "output_text", "text": .string(text)]]]],
        ["type": "response.completed", "response": ["status": "completed"]],
    ]
}

func callEvents(_ name: String, _ arguments: JSONValue, id: String = "call_1") -> [JSONValue] {
    [
        ["type": "response.output_item.done", "item": ["type": "reasoning", "id": "rs_1", "encrypted_content": "opaque"]],
        ["type": "response.output_item.done", "item": ["type": "function_call", "call_id": .string(id), "name": .string(name), "arguments": .string(arguments.serialized())]],
        ["type": "response.completed", "response": ["status": "completed"]],
    ]
}

@Suite struct EngineTests {
    func setUp() throws -> (DataStore, Dialog) {
        let store = try scratchStore()
        try Fixtures.seed(store)
        var dialog = try store.dialogs.create(kind: DialogKind.free.rawValue, title: "Test")
        dialog = try store.dialogs.append(DialogMessage(role: .user, text: "I keep thinking I'm behind everyone."), to: dialog.id)
        return (store, dialog)
    }

    @Test func plainReplyCarriesPromptContextAndModelSettings() async throws {
        let (store, dialog) = try setUp()
        let transport = ScriptedTransport([textEvents("That sounds heavy. When did it last show up?")])
        let result = try await DialogEngine(store: store, settings: Settings(), transport: transport).reply(to: dialog)
        #expect(result.text == "That sounds heavy. When did it last show up?")
        #expect(result.memoryOps.isEmpty)

        let body = try #require(transport.bodies.first)
        #expect(body["model"]?.string == "gpt-6.1-sol")
        #expect(body["reasoning"]?["effort"]?.string == "high")
        #expect(body["store"] == .bool(false))
        #expect(body["instructions"]?.string?.contains("You are Sol") == true)
        #expect(transport.headers.first?["session-id"] == dialog.id)

        let input = try #require(body["input"]?.array)
        let context = try #require(input.first?["content"]?.array?.first?["text"]?.string)
        #expect(input.first?["role"]?.string == "developer")
        #expect(context.contains("### patterns"))            // memory
        #expect(context.contains("PHQ-9"))                    // quiz results
        #expect(context.contains("They think I'm incompetent")) // past dialog title
        #expect(context.contains("exchange 1 of about 8"))
        #expect(input.last?["role"]?.string == "user")
        // Tool surface: memory is writable, the archive is read-only.
        let tools = Set((body["tools"]?.array ?? []).compactMap { $0["name"]?.string })
        #expect(tools == ["memory_write", "memory_delete", "list_dialogs", "read_dialog", "search_dialogs", "get_results"])
    }

    @Test func memoryToolLoopWritesNoteAndEchoesItems() async throws {
        let (store, dialog) = try setUp()
        let transport = ScriptedTransport([
            callEvents("memory_write", ["key": "goals", "content": "Wants to stop comparing himself to colleagues."]),
            textEvents("I've made a note of that."),
        ])
        let events = EventLog()
        let result = try await DialogEngine(store: store, settings: Settings(), transport: transport).reply(to: dialog) { await events.add($0) }
        #expect(result.memoryOps == [MemoryOp(action: .write, key: "goals")])
        #expect(store.memory.list().first { $0.key == "goals" }?.content == "Wants to stop comparing himself to colleagues.")
        #expect(await events.memoryKeys == ["goals"])

        // Second request echoes the reasoning and call items, then the output.
        let second = try #require(transport.bodies.last?["input"]?.array)
        let types = second.compactMap { $0["type"]?.string }
        #expect(types == ["reasoning", "function_call", "function_call_output"])
        #expect(second.last?["output"]?.string == "Saved note 'goals'.")
    }

    @Test func toolsCannotAlterDialogsOrRecords() async throws {
        let (store, dialog) = try setUp()
        let dialogsBefore = snapshot(of: store.dialogs.dir), recordsBefore = snapshot(of: store.records.dir)
        let other = try store.dialogs.all().first { $0.id != dialog.id }!

        // Every tool, including hostile arguments aimed at the archive.
        let attempts: [(String, JSONValue)] = [
            ("read_dialog", ["id": .string(other.id)]),
            ("read_dialog", ["id": "../records/x"]),
            ("list_dialogs", ["limit": 50, "offset": 0]),
            ("search_dialogs", ["query": "alarm"]),
            ("get_results", ["form": "phq9", "limit": 20]),
            ("memory_write", ["key": .string("../dialogs/" + other.id), "content": "overwrite"]),
            ("memory_write", ["key": .string(other.id + ".json"), "content": "overwrite"]),
            ("memory_delete", ["key": "../dialogs"]),
            ("delete_dialog", ["id": .string(other.id)]),
            ("memory_write", ["key": "session-log", "content": "ok"]),
        ]
        let executor = ToolExecutor(dialogs: store.dialogs, records: store.records, memory: store.memory)
        var outputs: [String] = []
        for (name, arguments) in attempts { outputs.append(executor.run(name: name, arguments: arguments.serialized()).output) }

        #expect(snapshot(of: store.dialogs.dir) == dialogsBefore)
        #expect(snapshot(of: store.records.dir) == recordsBefore)
        #expect(outputs[0].contains("Nine predicted, two found"))
        #expect(outputs[1].hasPrefix("Error"))
        #expect(outputs[3].contains("alarm"))
        #expect(outputs[4].contains("PHQ-9"))
        #expect(outputs[5].hasPrefix("Error") && outputs[6].hasPrefix("Error") && outputs[7].hasPrefix("Error"))
        #expect(outputs[8].hasPrefix("Unknown tool"))
        #expect(store.memory.list().contains { $0.key == "session-log" })
    }

    @Test func closingTurnAndOpeningTurnAreAnnounced() async throws {
        let (store, dialog) = try setUp()
        let transport = ScriptedTransport([textEvents("Goodbye for today."), textEvents("Good morning.")])
        let engine = DialogEngine(store: store, settings: Settings(), transport: transport)
        _ = try await engine.reply(to: dialog, closing: true)
        #expect(transport.bodies[0]["input"]?.array?.first?["content"]?.array?.first?["text"]?.string?.contains("closing turn") == true)

        let morning = try store.dialogs.create(kind: DialogKind.morning.rawValue, title: "Morning")
        _ = try await engine.reply(to: morning)
        let context = transport.bodies[1]["input"]?.array?.first?["content"]?.array?.first?["text"]?.string ?? ""
        #expect(context.contains("you speak first"))
        #expect(context.contains("Morning launch"))
    }

    @Test func failuresSurfaceAsErrors() async throws {
        let (store, dialog) = try setUp()
        let failing = ScriptedTransport([[["type": "response.failed", "response": ["error": ["message": "model at capacity"]]]]])
        await #expect(throws: LLMError.failed("model at capacity")) {
            try await DialogEngine(store: store, settings: Settings(), transport: failing).reply(to: dialog)
        }
        await #expect(throws: LLMError.empty) {
            try await DialogEngine(store: store, settings: Settings(), transport: ScriptedTransport([[]])).reply(to: dialog)
        }
        var bad = Settings()
        bad.baseURL = "not a url"
        await #expect(throws: LLMError.self) {
            try await DialogEngine(store: store, settings: bad, transport: ScriptedTransport([])).reply(to: dialog)
        }
    }

    @Test func rateLimitMessageNamesTheWait() {
        #expect(LLMError.busy(retryAfter: 2230).errorDescription?.contains("about 38 min") == true)
        #expect(LLMError.busy(retryAfter: nil).errorDescription?.contains("little while") == true)
    }

    @Test func generatedQuizIsParsedAndValidated() async throws {
        let (store, _) = try setUp()
        let payload: JSONValue = [
            "title": "Shades of grey",
            "items": [
                ["question": "Which thought shows labeling?", "options": ["a", "b", "c", "d"], "correct_index": 2, "explanation": "Because.", "topic": "labeling"],
                ["question": "Broken item", "options": ["only one"], "correct_index": 0, "explanation": "", "topic": ""],
                ["question": "Out of range", "options": ["a", "b", "c", "d"], "correct_index": 9, "explanation": "", "topic": ""],
            ],
        ]
        let transport = ScriptedTransport([callEvents("deliver_quiz", payload)])
        let quiz = try await DialogEngine(store: store, settings: Settings(), transport: transport).generateQuiz()
        #expect(quiz.title == "Shades of grey")
        #expect(quiz.items.count == 1)
        #expect(quiz.items[0].correctIndex == 2)
        #expect(transport.bodies[0]["tool_choice"]?["name"]?.string == "deliver_quiz")
    }
}

actor EventLog {
    var memoryKeys: [String] = []
    func add(_ event: TurnEvent) {
        if case .memory(let op) = event { memoryKeys.append(op.key) }
    }
}
