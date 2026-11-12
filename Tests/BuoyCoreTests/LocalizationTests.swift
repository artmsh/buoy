import Foundation
import Testing

@testable import BuoyCore

/// Every string the interface can show must have a Ukrainian text. The keys
/// come from two places: the data (forms, distortions, quiz bank, dialog
/// kinds) and the `tr("…")` literals in the sources.
enum LocalizationKeys {
    static let sourcesRoot = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("Sources")

    static func wordy(_ text: String) -> Bool { text.contains { $0.isLetter } }

    static func fieldKeys(_ field: Field) -> [String] {
        var keys = [field.label, field.help]
        switch field.kind {
        case .scale(let options): keys += options.map(\.label)
        case .slider(_, _, _, let low, let high): keys += [low, high]
        case .text(_, let placeholder): keys.append(placeholder)
        case .tags(let options, _): keys += options
        case .rows(let fields, let noun):
            keys += [noun, "Add another " + noun] + fields.flatMap(fieldKeys)
        }
        return keys
    }

    static var data: [String] {
        var keys: [String] = []
        for form in Catalog.all {
            keys += [form.title, form.subtitle, form.intro] + form.fields.flatMap(fieldKeys)
            for band in form.scoring?.bands ?? [] { keys += [band.label, band.note] }
        }
        for d in Distortions.all { keys += [d.name, d.definition, d.example, d.antidote, d.creature, d.lore] }
        for seed in SpotQuiz.bank { keys += [seed.thought, seed.why] }
        for kind in DialogKind.allCases { keys += [kind.title, kind.blurb] }
        keys += Sighting.ranks
        keys += ["mood", "energy", "anxiety", "sleep", "Mood", "Energy", "Tension", Settings.defaultCrisisText, "Open talk"]
        return keys.filter(wordy)
    }

    static func sources() throws -> [(path: String, text: String)] {
        let files = FileManager.default.enumerator(at: sourcesRoot, includingPropertiesForKeys: nil)?.compactMap { $0 as? URL } ?? []
        return try files.filter { $0.pathExtension == "swift" }.map { ($0.lastPathComponent, try String(contentsOf: $0, encoding: .utf8)) }
    }

    /// Swift literal body to the string it denotes (the escapes used in this code base).
    static func unescape(_ literal: String) -> String {
        literal.replacingOccurrences(of: "\\\"", with: "\"").replacingOccurrences(of: "\\n", with: "\n").replacingOccurrences(of: "\\\\", with: "\\")
    }

    static func literals(_ pattern: String, in text: String) -> [[String]] {
        let regex = try! NSRegularExpression(pattern: pattern)
        return regex.matches(in: text, range: NSRange(text.startIndex..., in: text)).map { match in
            (1..<match.numberOfRanges).map { unescape(String(text[Range(match.range(at: $0), in: text)!])) }
        }
    }

    static let string = #""((?:[^"\\]|\\.)*)""#

    static func withoutInterpolations(_ line: String) -> String {
        var out = ""
        var depth = 0
        var previous: Character = " "
        for character in line {
            if depth > 0 {
                if character == "(" { depth += 1 } else if character == ")" { depth -= 1 }
            } else if character == "(", previous == "\\" {
                depth = 1
                out.removeLast()
            } else {
                out.append(character)
            }
            previous = character
        }
        return out
    }
}

@Suite struct LocalizationTests {
    @Test func everyKeyHasUkrainianText() throws {
        var keys = LocalizationKeys.data
        var plurals: [String] = []
        for (_, text) in try LocalizationKeys.sources() {
            keys += LocalizationKeys.literals(#"\btr\("# + LocalizationKeys.string, in: text).map { $0[0] }.filter(LocalizationKeys.wordy)
            plurals += LocalizationKeys.literals(#"\bplural\([^"]*"# + LocalizationKeys.string + #",\s*"# + LocalizationKeys.string, in: text).map { $0[0] + "|" + $0[1] }
        }
        // A key built by interpolation cannot be looked up.
        #expect(keys.filter { $0.contains("\\(") } == [])
        let missing = Array(Set(keys.filter { Ukrainian.table[$0] == nil })).sorted()
        if !missing.isEmpty, let out = ProcessInfo.processInfo.environment["BUOY_MISSING_KEYS"] {
            try missing.map { $0.replacingOccurrences(of: "\n", with: "\\n") }.joined(separator: "\n").write(toFile: out, atomically: true, encoding: .utf8)
        }
        #expect(missing == [], "no Ukrainian text for \(missing.count) keys")
        #expect(Ukrainian.quizTexts.count == SpotQuiz.bank.count)
        // A table entry nothing asks for is usually a mistyped key.
        let unused = Set(Ukrainian.table.keys).subtracting(keys).sorted()
        #expect(unused == [])
        let missingPlurals = Array(Set(plurals.filter { Ukrainian.plurals[$0]?.count != 3 })).sorted()
        #expect(missingPlurals == [])
    }

    @Test func translationsKeepTheirPlaceholders() {
        func markers(_ text: String) -> Int {
            LocalizationKeys.literals(#"(%@|%\d\$@)"#, in: text).count
        }
        for (english, ukrainian) in Ukrainian.table where markers(english) > 0 {
            // A translation may drop an argument (a plural it does not need), never add one.
            #expect(markers(ukrainian) <= markers(english) && markers(ukrainian) > 0, "placeholders differ in: \(english)")
        }
        let pairs = Ukrainian.sections.flatMap { $0 }
        let clashes = Dictionary(grouping: pairs, by: \.0).filter { Set($0.value.map(\.1)).count > 1 }.keys.sorted()
        #expect(clashes == [], "one key, two translations")
    }

    @Test func noBareLiteralsInViews() throws {
        // User-visible literals in the SwiftUI sources go through tr(); this
        // catches a new one added without it.
        let patterns = [#"\b(?:Text|Button|Label|Toggle|TextField|Picker|Heading)\((?:text: )?"[^"]*[A-Za-z]{3}"#, #"\b(?:title|lead|trailing|hint): "[^"]*[A-Za-z]{3}"#, #"\.(?:help|accessibilityLabel|confirmationDialog)\("[^"]*[A-Za-z]{3}"#]
        var found: [String] = []
        for (path, text) in try LocalizationKeys.sources() where !["Shots.swift", "main.swift"].contains(path) {
            guard text.contains("import SwiftUI") else { continue }
            for raw in text.split(separator: "\n") where !raw.contains("Text(\"Buoy\")") && !raw.contains("WindowGroup") {
                // Letters inside \( … ) are code, not text.
                let line = LocalizationKeys.withoutInterpolations(String(raw))
                for pattern in patterns where line.range(of: pattern, options: .regularExpression) != nil {
                    found.append("\(path): \(line.trimmingCharacters(in: .whitespaces))")
                }
            }
        }
        #expect(found == [])
    }

    @Test func pluralsAndArguments() {
        #expect(L10n.fill("%@ of %@", ["3", "5"]) == "3 of 5")
        #expect(L10n.fill("%2$@ before %1$@, 100%", ["a", "b"]) == "b before a, 100%")
        #expect(L10n.fill("%@ and %@", ["%@", "x"]) == "%@ and x")
        #expect([1, 21, 101].allSatisfy { L10n.ukrainianForm($0) == 0 })
        #expect([2, 3, 4, 22, 34].allSatisfy { L10n.ukrainianForm($0) == 1 })
        #expect([0, 5, 11, 12, 13, 14, 20, 111, 112].allSatisfy { L10n.ukrainianForm($0) == 2 })
        #expect(plural(1, "day", "days") == "day" && plural(4, "day", "days") == "days")
        L10n.using(.uk) {
            #expect([1, 3, 7].map { plural($0, "day", "days") } == ["день", "дні", "днів"])
        }
    }

    @Test func languageSetting() {
        #expect(L10n.resolve("uk", preferred: ["en-US"]) == .uk)
        #expect(L10n.resolve("system", preferred: ["en-US", "uk-UA"]) == .en)
        #expect(L10n.resolve("system", preferred: ["uk-UA", "en-US"]) == .uk)
        #expect(L10n.resolve("system", preferred: ["de-DE", "uk"]) == .uk)
        #expect(L10n.resolve("system", preferred: ["de-DE"]) == .en)
    }

    @Test func storedValuesStayEnglishAndTheModelReadsEnglish() throws {
        let store = try scratchStore()
        let record = Catalog.checkin.makeRecord(answers: ["mood": .number(4), "emotions": .choices(["anxious", "tired"])])
        try store.records.save(record)
        let phq = Catalog.phq9.makeRecord(answers: Dictionary(uniqueKeysWithValues: (1...9).map { ("q\($0)", Answer.number(1)) }))
        #expect(phq.band == "mild")
        var settings = Settings()
        settings.language = "uk"
        let dialog = try store.dialogs.create(kind: "untangle", title: DialogKind.untangle.title)
        L10n.using(.uk) {
            // What the person sees.
            #expect(RecordText.brief(record).contains("тривога/втома"))
            #expect(RecordText.band(phq) == Ukrainian.table["mild"])
            #expect(dialog.displayTitle == Ukrainian.table["Untangle a thought"])
            #expect(Insights.plan(records: [record], dialogs: []).allSatisfy { $0.title.contains { ("а"..."я").contains($0) } || $0.title.contains("PHQ") || $0.title.contains("WHO") || $0.title.contains("GAD") })
            // What the model reads, built while the interface is Ukrainian.
            let context = ContextBuilder.context(dialog: dialog, dialogs: [dialog], records: [record], notes: [], settings: settings, closing: false)
            #expect(context.contains("anxious/tired"))
            #expect(context.contains("mood 4"))
            #expect(!context.contains("тривога"))
            #expect(context.contains("## Interface language") && context.contains("Thought record = "))
            let tools = ToolExecutor(dialogs: store.dialogs, records: store.records, memory: store.memory)
            #expect(tools.run(name: "get_results", arguments: #"{"form":"checkin","limit":1}"#).output.contains("Mood right now: 4"))
        }
        // English interface: no language note at all.
        let plain = ContextBuilder.context(dialog: dialog, dialogs: [dialog], records: [record], notes: [], settings: Settings(), closing: false)
        #expect(!plain.contains("Interface language"))
        // The quiz is written in the interface language; its topic stays an id.
        let items = L10n.using(.uk) { SpotQuiz.make(seed: 7) }
        #expect(items.allSatisfy { Distortions.byID($0.topic) != nil })
        #expect(items.allSatisfy { item in Distortions.all.contains { Ukrainian.table[$0.name] == item.options[item.correctIndex] && $0.id == item.topic } })
    }
}
