import AppKit
import BuoyCore
import SwiftUI

/// `Buoy --shots <dir>` renders every screen to PNG from demo data in a
/// throwaway store, without showing a window or touching the real data.
@MainActor
enum Shots {
    static func run(into dir: URL) -> Never {
        do {
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            let root = FileManager.default.temporaryDirectory.appendingPathComponent("buoy-shots-" + UUID().uuidString, isDirectory: true)
            defer { try? FileManager.default.removeItem(at: root) }
            let store = try DataStore(root: root)
            let now = Calendar.current.date(bySettingHour: 19, minute: 40, second: 0, of: Date())!
            try Fixtures.seed(store, now: now)

            let app = NSApplication.shared
            app.setActivationPolicy(.prohibited)

            for dark in [false, true] {
                let suffix = dark ? "-dark" : ""
                let model = AppModel(store: store)
                model.frozenNow = now

                func shot(_ name: String, sheet: Bool = false, size: CGSize = CGSize(width: 1120, height: 760), _ prepare: () -> Void = {}) {
                    prepare()
                    let content: AnyView = sheet
                        ? AnyView(SheetView(sheet: model.sheet!).environment(model))
                        : AnyView(RootView().environment(model).frame(width: size.width, height: size.height))
                    render(content, size: sheet ? nil : size, dark: dark, to: dir.appendingPathComponent(name + suffix + ".png"))
                    model.sheet = nil
                }

                shot("01-today") { model.screen = .today }
                shot("02-talk-list") { model.screen = .talk; model.openDialogID = nil }
                shot("03-conversation") { model.screen = .talk; model.openDialogID = model.dialogs.last?.id }
                shot("04-checkins") { model.screen = .checkins; model.openDialogID = nil }
                shot("05-practice") { model.screen = .practice }
                shot("06-learn") { model.screen = .learn }
                shot("07-insights") { model.screen = .insights }
                shot("08-notes") { model.screen = .memory }
                shot("09-bestiary") { model.screen = .bestiary }
                shot("10-settings") { model.screen = .settings }
                if dark { continue }
                shot("11-form-phq9", sheet: true) { model.sheet = .form(Catalog.phq9, editing: nil) }
                shot("12-form-thought-record", sheet: true) {
                    model.sheet = .form(Catalog.thoughtRecord, editing: model.records.last { $0.form == "thought-record" })
                }
                shot("13-result", sheet: true) {
                    model.sheet = .result(model.records.last { $0.form == "phq9" }!, caught: [Distortions.all[5]])
                }
                shot("14-quiz", sheet: true) { model.sheet = .knowledge(title: "Spot the distortion", items: SpotQuiz.make(seed: 3)) }
                shot("15-bottle", sheet: true) {
                    model.sheet = .bottle(Insights.bottles(in: model.records, now: now).first { $0.kind == .ownWords }!)
                }
                shot("16-crisis", sheet: true) { model.sheet = .crisis }
                shot("17-form-checkin", sheet: true) { model.sheet = .form(Catalog.checkin, editing: nil) }
            }
            print("shots written to \(dir.path)")
            exit(0)
        } catch {
            FileHandle.standardError.write(Data("shots failed: \(error)\n".utf8))
            exit(1)
        }
    }

    static func render(_ view: AnyView, size: CGSize?, dark: Bool, to url: URL) {
        let appearance = NSAppearance(named: dark ? .darkAqua : .aqua)!
        let hosting = NSHostingView(rootView: view.environment(\.colorScheme, dark ? .dark : .light))
        hosting.appearance = appearance
        let fitted = size ?? hosting.fittingSize
        let window = NSWindow(contentRect: CGRect(origin: .zero, size: fitted), styleMask: [.borderless], backing: .buffered, defer: false)
        window.appearance = appearance
        window.contentView = hosting
        hosting.frame = CGRect(origin: .zero, size: fitted)
        // Let onAppear, layout and chart rendering settle.
        for _ in 0..<6 {
            hosting.layoutSubtreeIfNeeded()
            RunLoop.main.run(until: Date().addingTimeInterval(0.08))
        }
        guard let bitmap = hosting.bitmapImageRepForCachingDisplay(in: hosting.bounds) else { return }
        appearance.performAsCurrentDrawingAppearance {
            hosting.cacheDisplay(in: hosting.bounds, to: bitmap)
        }
        try? bitmap.representation(using: .png, properties: [:])?.write(to: url)
    }
}

/// `Buoy --selftest` drives the same model methods the buttons call, against
/// the real LLM endpoint and a throwaway store, and reports what happened.
@MainActor
enum SelfTest {
    static func run() -> Never {
        NSApplication.shared.setActivationPolicy(.prohibited)
        Task { @MainActor in
            do {
                try await body()
                print("\nSELFTEST PASSED")
                exit(0)
            } catch {
                print("\nSELFTEST FAILED: \(error)")
                exit(1)
            }
        }
        RunLoop.main.run()
        exit(0)
    }

    struct Failure: Error, CustomStringConvertible {
        var description: String
    }

    static func check(_ condition: Bool, _ what: String) throws {
        print(condition ? "  ok: \(what)" : "  FAIL: \(what)")
        if !condition { throw Failure(description: what) }
    }

    static func idle(_ model: AppModel, _ busy: @MainActor () -> Bool) async throws {
        let deadline = Date().addingTimeInterval(240)
        while busy() {
            if Date() > deadline { throw Failure(description: "timed out waiting for the model") }
            try await Task.sleep(for: .milliseconds(150))
        }
        if let error = model.chatError ?? model.quizError { throw Failure(description: error) }
    }

    static func body() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("buoy-selftest-" + UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = try DataStore(root: root)
        try Fixtures.seed(store)
        let model = AppModel(store: store)
        if CommandLine.arguments.contains("--offline") {
            print("(offline: canned model replies)")
            model.transport = CannedTransport()
        }
        let archiveBefore = try store.dialogs.all()

        print("1. Morning launch: the companion opens")
        model.startDialog(.morning)
        try await idle(model) { model.busy }
        var dialog = try requireDialog(model)
        print("   Sol: \(dialog.messages.last?.text ?? "")")
        try check(dialog.messages.last?.role == .assistant, "companion spoke first")
        try check(dialog.messages.first?.role == .event, "opening is recorded as an event")

        print("2. One exchange")
        model.draft = "It went fine: I predicted 6 critical comments and got 1. Today I want to finish the migration script without checking Slack every five minutes."
        model.send()
        try await idle(model) { model.busy }
        dialog = try requireDialog(model)
        print("   Sol: \(dialog.messages.last?.text ?? "")")
        try check(dialog.userTurns == 1 && dialog.messages.last?.role == .assistant, "reply appended after the user's message")
        try check(dialog.title.hasPrefix("It went fine"), "dialog titled from the first message")

        print("3. Wrap up")
        model.wrapUp()
        try await idle(model) { model.busy }
        dialog = try requireDialog(model)
        print("   Sol: \(dialog.messages.last?.text ?? "")")
        print("   memory ops: \(dialog.messages.flatMap(\.memoryOps).map { "\($0.action.rawValue) \($0.key)" })")
        try check(dialog.isClosed, "dialog closed")
        try check(dialog.messages.last?.memoryOps.contains { $0.key == "session-log" } == true, "session-log updated at closing")
        model.draft = "one more thing"
        model.send()
        try check(try store.dialogs.load(dialog.id).messages.count == dialog.messages.count, "closed dialog accepts nothing further")

        print("4. Hidden command: /trial")
        model.openDialogID = nil
        model.startDialog(.free)
        model.draft = "/trial I'm the weakest engineer on the team"
        model.send()
        try await idle(model) { model.busy }
        dialog = try requireDialog(model)
        print("   Sol: \(dialog.messages.last?.text ?? "")")
        try check(dialog.kind == DialogKind.trial.rawValue && dialog.messages.last?.role == .assistant, "trial opened with a charge")
        try check(model.trialUnlocked, "trial now listed among starters")

        print("5. Generated quiz")
        model.requestGeneratedQuiz()
        try await idle(model) { model.quizBusy }
        guard case .knowledge(let title, let items)? = model.sheet else { throw Failure(description: "no quiz sheet") }
        print("   \(title): \(items.count) questions; first: \(items[0].prompt)")
        try check(items.count == 5 && items.allSatisfy { $0.options.count == 4 }, "five questions, four options each")

        print("6. Archive untouched")
        let after = try store.dialogs.all()
        try check(archiveBefore.allSatisfy { old in after.contains(old) }, "earlier dialogs are byte-for-byte what they were")
    }

    static func requireDialog(_ model: AppModel) throws -> Dialog {
        model.reload()
        guard let dialog = model.openDialog else { throw Failure(description: "no open dialog") }
        return dialog
    }
}

/// `Buoy --icon <png>` draws the 1024-pixel app icon.
@MainActor
enum IconMaker {
    static func run(to url: URL) -> Never {
        NSApplication.shared.setActivationPolicy(.prohibited)
        let icon = ZStack {
            RoundedRectangle(cornerRadius: 116).fill(Color(red: 0.81, green: 0.89, blue: 0.90))
            Canvas { context, size in
                // Two depth contours, as on the Today header.
                for (inset, opacity) in [(0.50, 0.55), (0.72, 1.0)] {
                    var path = Path()
                    path.move(to: CGPoint(x: size.width, y: 0))
                    for step in 0...40 {
                        let y = size.height * CGFloat(step) / 40
                        path.addLine(to: CGPoint(x: size.width * inset + sin(Double(step) * 0.45 + inset * 9) * 26 + y * 0.18, y: y))
                    }
                    path.addLine(to: CGPoint(x: size.width, y: size.height))
                    path.closeSubpath()
                    context.fill(path, with: .color(Color(red: 0.71, green: 0.84, blue: 0.85).opacity(opacity)))
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 116))
            BuoyMark(lit: true).frame(width: 64, height: 96).scaleEffect(4.4).offset(x: -20, y: 30)
        }
        .frame(width: 512, height: 512)
        .padding(0)
        .environment(\.colorScheme, .light)
        let renderer = ImageRenderer(content: icon)
        renderer.scale = 2
        guard let image = renderer.cgImage else { exit(1) }
        let bitmap = NSBitmapImageRep(cgImage: image)
        do {
            try bitmap.representation(using: .png, properties: [:])?.write(to: url)
            exit(0)
        } catch {
            exit(1)
        }
    }
}

/// Stands in for the model in `--selftest --offline`: answers by looking at
/// what the request asks for, so the app's own plumbing can be checked without
/// the network.
struct CannedTransport: LLMTransport {
    func events(for request: URLRequest) async throws -> AsyncThrowingStream<JSONValue, Error> {
        let body = JSONValue.parse(String(decoding: request.httpBody ?? Data(), as: UTF8.self)) ?? .null
        let input = body["input"]?.array ?? []
        let context = input.first?["content"]?.array?.first?["text"]?.string ?? ""
        let toolRan = input.contains { $0["type"]?.string == "function_call_output" }
        var events: [JSONValue]
        if body["tool_choice"]?["name"]?.string == "deliver_quiz" {
            let item: JSONValue = ["question": "Which thought is labeling?", "options": ["a", "b", "c", "d"], "correct_index": 1, "explanation": "A noun replaces a description.", "topic": "labeling"]
            let quiz: JSONValue = ["title": "Canned quiz", "items": .array(Array(repeating: item, count: 5))]
            events = [["type": "response.output_item.done", "item": ["type": "function_call", "call_id": "c1", "name": "deliver_quiz", "arguments": .string(quiz.serialized())]]]
        } else if context.contains("closing turn"), !toolRan {
            let note: JSONValue = ["key": "session-log", "content": "Canned closing note."]
            events = [["type": "response.output_item.done", "item": ["type": "function_call", "call_id": "c2", "name": "memory_write", "arguments": .string(note.serialized())]]]
        } else {
            let text = context.contains("Thought on trial") ? "The court is in session. The charge stands." : "A canned reply, streamed in two parts."
            events = [
                ["type": "response.output_text.delta", "delta": .string(String(text.prefix(8)))],
                ["type": "response.output_text.delta", "delta": .string(String(text.dropFirst(8)))],
            ]
        }
        events.append(["type": "response.completed"])
        let script = events
        return AsyncThrowingStream { continuation in
            for event in script { continuation.yield(event) }
            continuation.finish()
        }
    }
}
