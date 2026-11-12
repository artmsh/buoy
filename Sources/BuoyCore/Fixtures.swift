import Foundation

/// Three weeks of plausible practice data, for screenshots and tests. Never
/// written to the real data directory: callers pass a throwaway store.
public enum Fixtures {
    public static func seed(_ store: DataStore, now: Date = Date(), calendar: Calendar = .current) throws {
        func day(_ ago: Int, hour: Int = 20) -> Date {
            let start = calendar.startOfDay(for: now)
            return calendar.date(byAdding: .hour, value: hour, to: calendar.date(byAdding: .day, value: -ago, to: start)!)!
        }
        func save(_ form: FormDefinition, _ answers: [String: Answer], _ at: Date) throws {
            try store.records.save(form.makeRecord(id: IDs.make(at), answers: answers, at: at))
        }

        try save(Catalog.intake, [
            "name": .text("Art"),
            "goals": .text("Finish work by seven without the evening dread. Enjoy weekends instead of bracing for Monday."),
            "struggles": .choices(["self-criticism", "work stress or burnout", "procrastination"]),
            "thoughts": .text("I'm behind everyone else. If I slow down it will all fall apart."),
            "enjoy": .text("Cycling by the river, cooking for friends, woodworking"),
            "style": .choices(["direct", "scientific"]),
            "experience": .number(1),
        ], day(21, hour: 9))

        // Mood drifts upward with some noise; skip two days so the heat strip has gaps.
        let moods: [Double] = [3, 4, 3, 4, 5, 4, 3, 5, 5, 4, 6, 5, 6, 5, 6, 7, 6, 5, 7, 7, 6]
        for (index, mood) in moods.enumerated() {
            let ago = 20 - index
            if ago == 13 || ago == 6 { continue }
            try save(Catalog.checkin, [
                "mood": .number(mood), "energy": .number(max(2, mood - 1)), "anxiety": .number(max(1, 9 - mood)),
                "sleep": .number(6 + Double(index % 4) * 0.5),
                "emotions": .choices(mood >= 6 ? ["calm", "hopeful"] : ["tired", "anxious"]),
            ], day(ago, hour: 8))
        }

        for (week, scores) in [(20, [2, 2, 2, 2, 1, 2, 1, 1, 0]), (13, [2, 1, 2, 2, 1, 1, 1, 1, 0]), (6, [1, 1, 1, 1, 1, 1, 1, 0, 0])] {
            let answers = Dictionary(uniqueKeysWithValues: scores.enumerated().map { ("q\($0 + 1)", Answer.number(Double($1))) })
            try save(Catalog.phq9, answers, day(week, hour: 9))
        }
        for (week, scores) in [(19, [2, 2, 2, 2, 1, 2, 1]), (12, [2, 1, 2, 1, 1, 1, 1]), (5, [1, 1, 1, 1, 0, 1, 1])] {
            let answers = Dictionary(uniqueKeysWithValues: scores.enumerated().map { ("q\($0 + 1)", Answer.number(Double($1))) })
            try save(Catalog.gad7, answers, day(week, hour: 9))
        }
        for (week, scores) in [(18, [1, 2, 2, 1, 2]), (11, [2, 2, 3, 2, 3]), (4, [3, 3, 3, 2, 4])] {
            let answers = Dictionary(uniqueKeysWithValues: scores.enumerated().map { ("q\($0 + 1)", Answer.number(Double($1))) })
            try save(Catalog.who5, answers, day(week, hour: 9))
        }

        let thoughts: [(Int, String, String, [String], String, Double, Double)] = [
            (17, "Review of my design doc came back with twelve comments.", "They think I'm incompetent.",
             ["Jumping to conclusions", "Labeling"],
             "Twelve comments on a forty-page doc is a normal review. Two of them said the core idea is good. Comments are about the doc, not a verdict on me.", 85, 35),
            (12, "Missed the gym for the third day.", "I never stick to anything.",
             ["Overgeneralization", "All-or-nothing thinking"],
             "I've kept a daily check-in for nine days and cycled to work all month. Three missed days is three missed days.", 80, 30),
            (8, "Friend took a day to answer my message.", "I must have annoyed him.",
             ["Jumping to conclusions", "Personalization and blame"],
             "He has a newborn. Last time he was slow to reply he apologised and suggested dinner. I can ask instead of guessing.", 70, 20),
            (3, "Shipped the release with a small bug.", "I should have caught it. I'm careless.",
             ["Should statements", "Labeling", "Magnification and minimization"],
             "Four people reviewed it and none of us caught it. I fixed it within an hour. Careless people don't write the regression test afterwards.", 75, 40),
        ]
        for (ago, situation, thought, distortions, response, before, after) in thoughts {
            try save(Catalog.thoughtRecord, [
                "situation": .text(situation),
                "emotions": .rows([["emotion": .text("anxious"), "before": .number(before - 5), "after": .number(after)]]),
                "thoughts": .rows([[
                    "thought": .text(thought), "belief": .number(before), "distortions": .choices(distortions),
                    "response": .text(response), "beliefAfter": .number(after),
                ]]),
            ], day(ago, hour: 21))
        }

        try save(Catalog.goodThings, [
            "things": .rows([
                ["what": .text("Cooked dinner for Olha and Max"), "why": .text("I invited them instead of waiting to feel like it")],
                ["what": .text("Closed the laptop at 18:50"), "why": .text("Set an alarm and kept the promise")],
            ]),
        ], day(2, hour: 21))

        try save(Catalog.pleasurePredicting, [
            "activities": .rows([
                ["activity": .text("Cycle along the river"), "with": .text("alone"), "predicted": .number(40), "actual": .number(80)],
                ["activity": .text("Call my sister"), "predicted": .number(30), "actual": .number(70)],
            ]),
            "finding": .text("I underestimate nearly everything when I'm tired."),
        ], day(9, hour: 19))

        let quiz = SpotQuiz.make(seed: 7)
        try store.records.save(SpotQuiz.record(title: "Spot the distortion", items: quiz, picked: quiz.enumerated().map { $0 == 1 ? ($1.correctIndex + 1) % 4 : $1.correctIndex }, at: day(1, hour: 13)))

        try store.memory.write(key: "profile", content: "Art, software engineer. Prefers a direct, scientific tone; likes knowing why a technique works. New-ish to CBT, learns fast.", actor: "assistant", now: day(14))
        try store.memory.write(key: "patterns", content: "Recurring theme: reads neutral feedback as a verdict on competence (mind reading + labeling). Evening dread peaks on Sundays. Underestimates enjoyment when tired.", actor: "assistant", now: day(8))
        try store.memory.write(key: "homework", content: "Since \(Stamp.day(day(3))): before opening review comments, write down the predicted number of critical ones, then count.", actor: "assistant", now: day(3))

        var dialog = try store.dialogs.create(kind: DialogKind.untangle.rawValue, title: "They think I'm incompetent", now: day(3, hour: 21))
        let lines: [(Role, String)] = [
            (.assistant, "Good evening, Art. Before we pick something to untangle: last time you planned to predict the number of critical review comments before opening them. Did you get a chance to try it?"),
            (.user, "I did. Predicted nine harsh ones, there were two, and one of those was a typo."),
            (.assistant, "Nine predicted, two found. That is a clean result, and you ran the experiment yourself. What do you make of the gap between the prediction and the count?"),
            (.user, "That my alarm goes off well before there's any smoke."),
            (.assistant, "A sensitive alarm is a good way to put it. Psychologists call the guess about what others think **mind reading**, one form of jumping to conclusions. The alarm isn't broken, it's set too low. Shall we look at tonight's thought with the same counting approach?"),
        ]
        for (index, line) in lines.enumerated() {
            let ops = index == 4 ? [MemoryOp(action: .write, key: "patterns")] : []
            dialog = try store.dialogs.append(DialogMessage(role: line.0, text: line.1, at: day(3, hour: 21).addingTimeInterval(Double(index) * 70), memoryOps: ops), to: dialog.id)
        }
    }
}
