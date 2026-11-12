import Foundation
import Testing

@testable import BuoyCore

func scratchStore() throws -> DataStore {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent("buoy-tests-" + UUID().uuidString, isDirectory: true)
    return try DataStore(root: root)
}

func snapshot(of dir: URL) -> [String: Data] {
    let urls = (try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? []
    return Dictionary(uniqueKeysWithValues: urls.map { ($0.lastPathComponent, (try? Data(contentsOf: $0)) ?? Data()) })
}

@Suite struct StoreTests {
    @Test func dialogRoundTripAndAppendOnly() throws {
        let store = try scratchStore()
        let dialog = try store.dialogs.create(kind: "free", title: "Hello")
        try store.dialogs.append(DialogMessage(role: .user, text: "first"), to: dialog.id)
        try store.dialogs.append(DialogMessage(role: .assistant, text: "second", memoryOps: [MemoryOp(action: .write, key: "profile")]), to: dialog.id)
        let loaded = try store.dialogs.load(dialog.id)
        #expect(loaded.messages.map(\.text) == ["first", "second"])
        #expect(loaded.messages[1].memoryOps == [MemoryOp(action: .write, key: "profile")])
        #expect(loaded.userTurns == 1)

        try store.dialogs.close(dialog.id)
        #expect(throws: StoreError.closed(dialog.id)) {
            try store.dialogs.append(DialogMessage(role: .user, text: "late"), to: dialog.id)
        }
    }

    @Test func dialogIDsCannotEscapeTheDirectory() throws {
        let store = try scratchStore()
        #expect(throws: StoreError.self) { try store.dialogs.load("../settings") }
        #expect(throws: StoreError.self) { try store.dialogs.load("") }
    }

    @Test func memoryValidatesKeysAndSizes() throws {
        let store = try scratchStore()
        try store.memory.write(key: "session-log", content: "  met today  ", actor: "assistant")
        #expect(store.memory.list().map(\.content) == ["met today"])
        #expect(throws: StoreError.self) { try store.memory.write(key: "../evil", content: "x", actor: "assistant") }
        #expect(throws: StoreError.self) { try store.memory.write(key: "Bad Key", content: "x", actor: "assistant") }
        #expect(throws: StoreError.self) { try store.memory.write(key: "big", content: String(repeating: "a", count: 4001), actor: "assistant") }
        #expect(throws: StoreError.self) { try store.memory.write(key: "empty", content: "  ", actor: "assistant") }
        try store.memory.delete(key: "session-log", actor: "assistant")
        #expect(store.memory.list().isEmpty)
        #expect(store.memory.history().map(\.action) == [.write, .delete])
    }

    @Test func settingsDecodeWithMissingKeys() throws {
        let partial = Data(#"{"companionName":"Marta"}"#.utf8)
        let settings = try JSONDecoder().decode(Settings.self, from: partial)
        #expect(settings.companionName == "Marta")
        #expect(settings.modelName == "gpt-6.1-sol")
        #expect(settings.effort == "high")
        #expect(settings.turnBudget == 8)
    }

    @Test func answersSurviveEncoding() throws {
        let record = Record(id: IDs.make(), form: "thought-record", at: Date(timeIntervalSince1970: 1_700_000_000), answers: [
            "n": .number(2.5), "t": .text("hi"), "c": .choices(["a", "b"]),
            "r": .rows([["x": .number(1), "y": .choices(["q"])]]),
        ])
        let data = try Coding.encoder().encode(record)
        #expect(try Coding.decoder().decode(Record.self, from: data) == record)
    }
}

@Suite struct FormTests {
    func answers(_ form: FormDefinition, _ values: [Double]) -> [String: Answer] {
        Dictionary(uniqueKeysWithValues: values.enumerated().map { ("q\($0 + 1)", Answer.number($1)) })
    }

    @Test(arguments: [
        ([0, 0, 0, 0, 0, 0, 0, 0, 0], 0.0, "minimal"),
        ([1, 1, 1, 1, 1, 0, 0, 0, 0], 5.0, "mild"),
        ([2, 2, 2, 1, 1, 1, 1, 0, 0], 10.0, "moderate"),
        ([3, 3, 3, 2, 2, 1, 1, 0, 0], 15.0, "moderately severe"),
        ([3, 3, 3, 3, 3, 3, 2, 0, 0], 20.0, "severe"),
        ([3, 3, 3, 3, 3, 3, 3, 3, 3], 27.0, "severe"),
    ])
    func phq9Bands(values: [Double], total: Double, band: String) {
        let scored = Catalog.phq9.score(answers(Catalog.phq9, values))
        #expect(scored?.score == total)
        #expect(scored?.band.label == band)
    }

    @Test func gad7AndWho5Scoring() {
        #expect(Catalog.gad7.score(answers(Catalog.gad7, [3, 3, 3, 2, 2, 1, 1]))?.band.label == "severe")
        #expect(Catalog.gad7.score(answers(Catalog.gad7, [1, 1, 1, 1, 0, 0, 0]))?.band.label == "minimal")
        // WHO-5 raw 0-25 is multiplied by 4.
        let who = Catalog.who5.score(answers(Catalog.who5, [3, 3, 3, 2, 2]))
        #expect(who?.score == 52)
        #expect(who?.band.label == "fair")
        #expect(Catalog.who5.score(answers(Catalog.who5, [1, 1, 2, 1, 2]))?.band.label == "low")
    }

    @Test func incompleteScaleIsNotScored() {
        #expect(Catalog.phq9.score(["q1": .number(1)]) == nil)
        #expect(!Catalog.phq9.isComplete(["q1": .number(1)]))
        #expect(Catalog.phq9.missing(["q1": .number(1)]).count == 8)
    }

    @Test func recordsDropEmptyRowsAndRenderForTheModel() {
        let record = Catalog.thoughtRecord.makeRecord(answers: [
            "situation": .text("Review came back"),
            "emotions": .rows([["emotion": .text("anxious"), "before": .number(80)], ["emotion": .text("")]]),
            "thoughts": .rows([["thought": .text("They think I'm useless"), "belief": .number(90), "distortions": .choices(["Labeling"]), "response": .text("One review is not a verdict"), "beliefAfter": .number(40)]]),
        ])
        #expect(record.answers["emotions"]?.rows.count == 1)
        let text = RecordText.full(record)
        #expect(text.contains("Thought record"))
        #expect(text.contains("Belief, %: 90"))
        #expect(text.contains("Distortions: Labeling"))
    }

    @Test func formIDsAreUniqueAndFieldsToo() {
        #expect(Set(Catalog.all.map(\.id)).count == Catalog.all.count)
        for form in Catalog.all {
            #expect(Set(form.fields.map(\.id)).count == form.fields.count, "\(form.id)")
        }
    }

    @Test func spotQuizIsStableAndWellFormed() {
        let a = SpotQuiz.make(seed: 42), b = SpotQuiz.make(seed: 42)
        #expect(a == b)
        #expect(a.count == 5)
        for item in a {
            #expect(item.options.count == 4)
            #expect(Set(item.options).count == 4)
            #expect(Distortions.byName(item.options[item.correctIndex])?.id == item.topic)
        }
        // Every bank entry names real distortions.
        for seed in SpotQuiz.bank {
            #expect(Distortions.byID(seed.answer) != nil)
            #expect(seed.alsoFits.allSatisfy { Distortions.byID($0) != nil })
        }
        let preferred = SpotQuiz.make(seed: 1, preferring: ["labeling"])
        #expect(preferred.count { $0.topic == "labeling" } == 2)
    }
}

@Suite struct InsightTests {
    let calendar = Calendar.current
    let now = Calendar.current.date(bySettingHour: 15, minute: 0, second: 0, of: Date())!

    func day(_ ago: Int) -> Date { calendar.date(byAdding: .day, value: -ago, to: now)! }

    @Test func streakCountsBackFromTodayOrYesterday() {
        let days = { (agos: [Int]) in Set(agos.map { calendar.startOfDay(for: day($0)) }) }
        #expect(Insights.streak(days: days([0, 1, 2]), now: now) == 3)
        #expect(Insights.streak(days: days([1, 2, 3]), now: now) == 3)
        #expect(Insights.streak(days: days([2, 3]), now: now) == 0)
        #expect(Insights.streak(days: days([0, 2, 3]), now: now) == 1)
        #expect(Insights.streak(days: [], now: now) == 0)
    }

    @Test func planStartsWithIntakeAndMarksDoneItems() throws {
        var plan = Insights.plan(records: [], dialogs: [], now: now)
        #expect(plan.first?.id == "intake")
        #expect(plan.contains { $0.id == "scale" && $0.title.contains("WHO-5") })

        let checkin = Catalog.checkin.makeRecord(answers: ["mood": .number(3), "energy": .number(4), "anxiety": .number(7)], at: now)
        let intake = Catalog.intake.makeRecord(answers: ["name": .text("A")], at: day(1))
        plan = Insights.plan(records: [intake, checkin], dialogs: [], now: now)
        #expect(plan.first?.id == "checkin")
        #expect(plan.first?.done == true)
        // A low mood today puts the thought record in the practice slot.
        #expect(plan.first { $0.id == "practice" }?.action == .form("thought-record"))
    }

    @Test func oneScaleADayAndCadenceRespected() {
        let who = Catalog.who5.makeRecord(answers: Dictionary(uniqueKeysWithValues: (1...5).map { ("q\($0)", Answer.number(3)) }), at: now)
        #expect(Insights.dueScale(records: [who], now: now) == nil)
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: now)!
        #expect(Insights.dueScale(records: [who], now: tomorrow)?.id == "phq9")
    }

    @Test func fixturesProduceSightingsBottlesAndShift() throws {
        let store = try scratchStore()
        try Fixtures.seed(store, now: now)
        let records = try store.records.all()
        let sightings = Insights.sightings(in: records)
        #expect(sightings.first { $0.id == "jumping-to-conclusions" }!.count >= 2)
        #expect(sightings.first { $0.id == "labeling" }!.level >= 1)
        let shift = try #require(Insights.beliefShift(in: records))
        #expect(shift.count == 4)
        #expect(shift.after < shift.before)
        // Own words qualify when belief dropped by 30 or more.
        #expect(Insights.bottles(in: records, now: now).filter { $0.kind == .ownWords }.count == 4)
    }

    @Test func bottleArrivesOnLowDayAndLettersWhenDue() throws {
        let store = try scratchStore()
        try Fixtures.seed(store, now: now)
        var records = try store.records.all()
        // The fixture's check-in today is mood 6: nothing washes ashore.
        #expect(Insights.bottleAshore(records: records, streak: 1, now: now) == nil)

        records.append(Catalog.checkin.makeRecord(answers: ["mood": .number(2), "energy": .number(2), "anxiety": .number(8)], at: now))
        let ashore = try #require(Insights.bottleAshore(records: records, streak: 1, now: now))
        #expect(ashore.kind == .ownWords || ashore.kind == .goodThing)

        let letter = Catalog.bottle.makeRecord(answers: ["letter": .text("Keep going."), "days": .number(7)], at: day(8))
        records.append(letter)
        #expect(Insights.bottleAshore(records: records, streak: 1, now: now)?.id == letter.id)
        records.append(Record(id: IDs.make(now), form: "bottle-opened", at: now, answers: ["bottle": .text(letter.id)]))
        #expect(Insights.bottleAshore(records: records, streak: 1, now: now) == nil, "one bottle a day")

        // An empty bottle invites the first letter after a three-day streak.
        #expect(Insights.bottleAshore(records: [], streak: 3, now: now)?.kind == .empty)
        #expect(Insights.bottleAshore(records: [], streak: 2, now: now) == nil)
    }
}
