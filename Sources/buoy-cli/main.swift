import BuoyCore
import Foundation

// Headless driver for live checks against the real model. Uses the data
// directory from BUOY_HOME (or the app's default), exactly like the app.
//
//   buoy-cli talk <kind> [--seed TEXT] [--close] MESSAGE...   one exchange in a new or continued dialog
//   buoy-cli continue <dialog-id> [--close] MESSAGE...
//   buoy-cli quiz                                             generate a personalised quiz
//   buoy-cli context <kind>                                   print the context the model would get
//   buoy-cli seed                                             write demo data (refuses the default directory)

func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data((message + "\n").utf8))
    exit(1)
}

var args = Array(CommandLine.arguments.dropFirst())
guard let command = args.first else { fail("usage: buoy-cli talk|continue|quiz|context|seed …") }
args.removeFirst()

@MainActor func flag(_ name: String) -> Bool {
    if let index = args.firstIndex(of: name) {
        args.remove(at: index)
        return true
    }
    return false
}

@MainActor func option(_ name: String) -> String? {
    guard let index = args.firstIndex(of: name), index + 1 < args.count else { return nil }
    let value = args[index + 1]
    args.removeSubrange(index...index + 1)
    return value
}

let store = try DataStore(root: DataStore.defaultRoot())
let settings = store.loadSettings()
let engine = DialogEngine(store: store, settings: settings)

@MainActor func exchange(_ dialog: Dialog, text: String, closing: Bool) async throws {
    var dialog = dialog
    if !text.isEmpty {
        dialog = try store.dialogs.append(DialogMessage(role: .user, text: text), to: dialog.id)
    }
    let result = try await engine.reply(to: dialog, closing: closing) { event in
        switch event {
        case .delta(let text): FileHandle.standardOutput.write(Data(text.utf8))
        case .tool(let name): FileHandle.standardError.write(Data("\n[tool: \(name)]\n".utf8))
        case .memory(let op): FileHandle.standardError.write(Data("[memory \(op.action.rawValue): \(op.key)]\n".utf8))
        }
    }
    try store.dialogs.append(DialogMessage(role: .assistant, text: result.text, memoryOps: result.memoryOps), to: dialog.id)
    if closing { try store.dialogs.close(dialog.id) }
    print("\n\n[dialog \(dialog.id); tools: \(result.toolCalls.joined(separator: ", "))]")
}

switch command {
case "talk":
    let seed = option("--seed")
    let closing = flag("--close")
    guard let kindName = args.first, let kind = DialogKind(rawValue: kindName) else {
        fail("kinds: " + DialogKind.allCases.map(\.rawValue).joined(separator: ", "))
    }
    let text = args.dropFirst().joined(separator: " ")
    let dialog = try store.dialogs.create(kind: kind.rawValue, title: text.isEmpty ? kind.title : String(text.prefix(60)), seed: seed)
    try await exchange(dialog, text: text, closing: closing)
case "continue":
    let closing = flag("--close")
    guard let id = args.first else { fail("usage: buoy-cli continue <dialog-id> MESSAGE...") }
    try await exchange(try store.dialogs.load(id), text: args.dropFirst().joined(separator: " "), closing: closing)
case "quiz":
    let quiz = try await engine.generateQuiz()
    print(quiz.title)
    for item in quiz.items {
        print("\n\(item.prompt)  [\(item.topic)]")
        for (index, option) in item.options.enumerated() { print("  \(index == item.correctIndex ? "*" : " ") \(option)") }
        print("  → \(item.explanation)")
    }
case "context":
    let kind = args.first.flatMap(DialogKind.init(rawValue:)) ?? .free
    let dialog = try store.dialogs.create(kind: kind.rawValue, title: "context preview")
    defer { try? store.dialogs.delete(dialog.id) }
    print(ContextBuilder.context(
        dialog: dialog, dialogs: try store.dialogs.all(), records: try store.records.all(),
        notes: store.memory.list(), settings: settings, closing: false))
case "seed":
    guard ProcessInfo.processInfo.environment["BUOY_HOME"] != nil else { fail("seed writes demo data; set BUOY_HOME to a scratch directory first") }
    try Fixtures.seed(store)
    print("seeded \(store.root.path)")
default:
    fail("unknown command \(command)")
}
