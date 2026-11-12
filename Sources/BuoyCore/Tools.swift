import Foundation

/// The model's tool surface. Archive tools read; memory tools write. Nothing
/// here can reach a dialog or record mutation, because the executor only holds
/// the read-only protocols.
public struct ToolExecutor: Sendable {
    let dialogs: any DialogReading
    let records: any RecordReading
    let memory: MemoryStore

    public init(dialogs: any DialogReading, records: any RecordReading, memory: MemoryStore) {
        self.dialogs = dialogs
        self.records = records
        self.memory = memory
    }

    public struct Outcome: Sendable {
        public var output: String
        public var memoryOp: MemoryOp?
    }

    static func function(_ name: String, _ description: String, _ properties: [String: JSONValue]) -> JSONValue {
        [
            "type": "function", "name": .string(name), "description": .string(description), "strict": true,
            "parameters": [
                "type": "object", "properties": .object(properties),
                "required": .array(properties.keys.sorted().map { .string($0) }),
                "additionalProperties": false,
            ],
        ]
    }

    public static let schemas: [JSONValue] = [
        function("memory_write", "Create or replace one of your memory notes. The whole note is replaced, so include everything it should contain.", [
            "key": ["type": "string", "description": "Lowercase slug: a-z, 0-9, '-' or '_'. Example: session-log"],
            "content": ["type": "string", "description": "Full new text of the note, at most 4000 characters."],
        ]),
        function("memory_delete", "Delete one of your memory notes.", [
            "key": ["type": "string"],
        ]),
        function("list_dialogs", "List past dialogs, newest first: id, date, kind, title, number of user turns.", [
            "limit": ["type": "integer", "description": "How many to return, 1-50."],
            "offset": ["type": "integer", "description": "How many of the newest to skip."],
        ]),
        function("read_dialog", "Read the transcript of a past dialog. Read-only.", [
            "id": ["type": "string"],
        ]),
        function("search_dialogs", "Find past dialog messages containing a phrase (case-insensitive). Returns short excerpts with dialog ids.", [
            "query": ["type": "string"],
        ]),
        function("get_results", "Read quiz and worksheet results in full, newest first. Read-only.", [
            "form": ["type": "string", "description": "Form id to filter by (checkin, phq9, gad7, who5, intake, thought-record, pleasure-predicting, activity-log, cost-benefit, small-steps, good-things, knowledge-quiz), a result id, or an empty string for all."],
            "limit": ["type": "integer", "description": "How many to return, 1-20."],
        ]),
    ]

    public func run(name: String, arguments: String) -> Outcome {
        // Tool output is for the model: English labels, as in the context.
        L10n.english { execute(name: name, arguments: arguments) }
    }

    func execute(name: String, arguments: String) -> Outcome {
        let args = JSONValue.parse(arguments) ?? .object([:])
        do {
            switch name {
            case "memory_write":
                let key = args["key"]?.string ?? ""
                try memory.write(key: key, content: args["content"]?.string ?? "", actor: "assistant")
                return Outcome(output: "Saved note '\(key)'.", memoryOp: MemoryOp(action: .write, key: key))
            case "memory_delete":
                let key = args["key"]?.string ?? ""
                try memory.delete(key: key, actor: "assistant")
                return Outcome(output: "Deleted note '\(key)'.", memoryOp: MemoryOp(action: .delete, key: key))
            case "list_dialogs":
                let limit = min(max(args["limit"]?.int ?? 20, 1), 50)
                let offset = max(args["offset"]?.int ?? 0, 0)
                let all = try dialogs.all().filter { $0.userTurns > 0 }.reversed().dropFirst(offset).prefix(limit)
                if all.isEmpty { return Outcome(output: "No dialogs.") }
                return Outcome(output: all.map {
                    "[\($0.id)] \(Stamp.minute($0.startedAt)) \(DialogKind(rawValue: $0.kind)?.title ?? $0.kind): \($0.title) (\($0.userTurns) user turns)"
                }.joined(separator: "\n"))
            case "read_dialog":
                let dialog = try dialogs.load(args["id"]?.string ?? "")
                return Outcome(output: Self.transcript(dialog, limit: 12_000))
            case "search_dialogs":
                let query = (args["query"]?.string ?? "").lowercased()
                guard query.count >= 2 else { return Outcome(output: "Query too short.") }
                var hits: [String] = []
                for dialog in try dialogs.all().reversed() {
                    for message in dialog.messages where message.role != .event && message.text.lowercased().contains(query) {
                        hits.append("[\(dialog.id)] \(Stamp.day(dialog.startedAt)) \(message.role.rawValue): \(Self.excerpt(message.text, around: query))")
                        if hits.count >= 12 { break }
                    }
                    if hits.count >= 12 { break }
                }
                return Outcome(output: hits.isEmpty ? "No matches." : hits.joined(separator: "\n"))
            case "get_results":
                let form = args["form"]?.string ?? ""
                let limit = min(max(args["limit"]?.int ?? 5, 1), 20)
                let matching = try records.all()
                    .filter { $0.form != "bottle-opened" && (form.isEmpty || $0.form == form || $0.id == form) }
                    .reversed().prefix(limit)
                if matching.isEmpty { return Outcome(output: "No results.") }
                return Outcome(output: matching.map(RecordText.full).joined(separator: "\n\n"))
            default:
                return Outcome(output: "Unknown tool '\(name)'.")
            }
        } catch {
            return Outcome(output: "Error: \(error.localizedDescription)")
        }
    }

    static func transcript(_ dialog: Dialog, limit: Int) -> String {
        var out = "\(DialogKind(rawValue: dialog.kind)?.title ?? dialog.kind), \(Stamp.minute(dialog.startedAt)): \(dialog.title)\n"
        for message in dialog.messages where message.role != .event {
            out += "\n\(message.role == .user ? "Person" : "You"): \(message.text)\n"
        }
        return out.count > limit ? String(out.prefix(limit)) + "\n[truncated]" : out
    }

    static func excerpt(_ text: String, around query: String) -> String {
        let flat = text.replacingOccurrences(of: "\n", with: " ")
        guard let range = flat.lowercased().range(of: query) else { return String(flat.prefix(160)) }
        let lower = flat.lowercased()
        let start = lower.distance(from: lower.startIndex, to: range.lowerBound)
        let from = max(0, start - 70)
        let chars = Array(flat)
        let to = min(chars.count, start + query.count + 90)
        return (from > 0 ? "…" : "") + String(chars[from..<to]) + (to < chars.count ? "…" : "")
    }
}
