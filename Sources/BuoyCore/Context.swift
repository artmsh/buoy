import Foundation

/// Builds the per-turn context message: date, dialog brief, memory, results digest.
public enum ContextBuilder {
    static let memoryBudget = 16_000

    public static func digest(records: [Record], now: Date, calendar: Calendar = .current) -> String {
        var lines: [String] = []

        if let intake = Insights.latest("intake", in: records) {
            lines.append("## About the person (their own intake answers)\n" + RecordText.full(intake))
        } else {
            lines.append("## About the person\nThey have not filled in the intake questionnaire yet. Learn about them as you go, and suggest the \"About you\" form once.")
        }

        let checkins = records.filter { $0.form == "checkin" }.suffix(14)
        if !checkins.isEmpty {
            lines.append("## Daily check-ins, most recent \(checkins.count) (0–10 scales)\n" + checkins.map { "- \(Stamp.minute($0.at)): \(RecordText.brief($0))" }.joined(separator: "\n"))
        }

        var scaleLines: [String] = []
        for form in Catalog.scales {
            let history = records.filter { $0.form == form.id }.suffix(8)
            guard let scoring = form.scoring, !history.isEmpty else { continue }
            let trail = history.map { r in "\(Stamp.day(r.at)): \(RecordText.number(r.score ?? 0))\(r.band.map { " \($0)" } ?? "")" }.joined(separator: "; ")
            scaleLines.append("- \(form.title) (0–\(RecordText.number(scoring.maxScore)), \(scoring.higherIsBetter ? "higher is better" : "lower is better")): \(trail)")
            if form.id == "phq9", let last = history.last, (last.answers["q9"]?.number ?? 0) > 0 {
                scaleLines.append("  Note: on the latest PHQ-9 they reported thoughts of being better off dead or of self-harm (item 9 above zero). Ask about safety with care.")
            }
        }
        if !scaleLines.isEmpty { lines.append("## Scales\n" + scaleLines.joined(separator: "\n")) }

        let sheets = records.filter { r in Catalog.worksheets.contains { $0.id == r.form } }.suffix(6)
        if !sheets.isEmpty {
            lines.append("## Recent worksheets (read one in full with get_results)\n" + sheets.map { r in
                "- \(Stamp.day(r.at)) \(Catalog.form(r.form)?.title ?? r.form) [\(r.id)]: \(RecordText.brief(r))"
            }.joined(separator: "\n"))
        }

        let quizzes = records.filter { $0.form == "knowledge-quiz" }.suffix(5)
        if !quizzes.isEmpty {
            var line = "## Knowledge quizzes\n" + quizzes.map { "- \(Stamp.day($0.at)): \($0.band ?? "")" }.joined(separator: "\n")
            let weak = Insights.weakTopics(in: records).compactMap { Distortions.byID($0)?.name }
            if !weak.isEmpty { line += "\nOften missed: \(weak.joined(separator: ", "))" }
            lines.append(line)
        }

        let common = Insights.thoughtDistortionCounts(in: records).prefix(4)
        if !common.isEmpty {
            lines.append("## Distortions they tag most in their own thoughts\n" + common.map { "\($0.distortion.name) ×\($0.count)" }.joined(separator: ", "))
        }
        if let shift = Insights.beliefShift(in: records) {
            lines.append("Across \(shift.count) answered thoughts, mean belief went from \(Int(shift.before))% to \(Int(shift.after))%.")
        }

        let days = Insights.activeDays(records: records, dialogs: [], calendar: calendar)
        lines.append("Practice streak: \(Insights.streak(days: days, now: now, calendar: calendar)) day(s); \(days.count) active day(s) in total.")
        return lines.joined(separator: "\n\n")
    }

    public static func memorySection(_ notes: [MemoryNote]) -> String {
        guard !notes.isEmpty else {
            return "## Your memory notes\nEmpty. This may be your first dialog with this person. Start the case file today."
        }
        var out = "## Your memory notes"
        var used = 0
        for note in notes {
            let block = "\n\n### \(note.key) (updated \(Stamp.day(note.updatedAt)))\n\(note.content)"
            if used + block.count > memoryBudget {
                out += "\n\n(Further notes omitted for length: \(notes.map(\.key).joined(separator: ", ")). Condense your notes.)"
                break
            }
            out += block
            used += block.count
        }
        return out
    }

    public static func dialogList(_ dialogs: [Dialog], excluding id: String) -> String {
        let recent = dialogs.filter { $0.id != id && $0.userTurns > 0 }.suffix(10)
        guard !recent.isEmpty else { return "## Past dialogs\nNone yet." }
        return "## Past dialogs, most recent \(recent.count) (read with read_dialog)\n" + recent.map {
            "- [\($0.id)] \(Stamp.minute($0.startedAt)) \(DialogKind(rawValue: $0.kind)?.title ?? $0.kind): \($0.title)"
        }.joined(separator: "\n")
    }

    /// The developer message placed before the transcript.
    public static func context(
        dialog: Dialog, dialogs: [Dialog], records: [Record], notes: [MemoryNote],
        settings: Settings, closing: Bool, now: Date = Date(), calendar: Calendar = .current
    ) -> String {
        // The model reads English labels whatever the interface language is.
        L10n.english {
            build(dialog: dialog, dialogs: dialogs, records: records, notes: notes, settings: settings, closing: closing, now: now, calendar: calendar)
        }
    }

    static func build(
        dialog: Dialog, dialogs: [Dialog], records: [Record], notes: [MemoryNote],
        settings: Settings, closing: Bool, now: Date, calendar: Calendar
    ) -> String {
        let kind = DialogKind(rawValue: dialog.kind) ?? .free
        let weekday = calendar.weekdaySymbols[calendar.component(.weekday, from: now) - 1]
        var parts = ["Now: \(weekday), \(Stamp.minute(now, calendar: calendar)) (the person's local time)."]

        var brief = "## This dialog\n" + kind.brief
        if let seed = dialog.seed, !seed.isEmpty {
            if kind == .debrief, let record = records.first(where: { $0.id == seed }) {
                brief += "\n\nThe result to debrief:\n" + RecordText.full(record)
            } else if kind == .trial {
                brief += "\n\nThe accused thought: “\(seed)”"
            } else {
                brief += "\n\nTopic or starting point given by the person: \(seed)"
            }
        }
        let turn = dialog.userTurns
        if closing {
            brief += "\n\nThis is the closing turn. Follow the closing instructions: no new question, takeaway, one small experiment, update session-log and homework, warm goodbye."
        } else if turn == 0 {
            brief += "\n\nThe dialog is just opening and you speak first. About \(settings.turnBudget) exchanges are available. Keep the opening to two or three sentences and end with one question."
        } else {
            brief += "\n\nThis is exchange \(turn) of about \(settings.turnBudget)."
            if settings.turnBudget - turn == 1 { brief += " The next one is the last, so start steering towards a takeaway." }
        }
        parts.append(brief)
        if let note = Prompts.languageNote(L10n.resolve(settings.language)) { parts.append(note) }
        parts.append(memorySection(notes))
        parts.append(digest(records: records, now: now, calendar: calendar))
        parts.append(dialogList(dialogs, excluding: dialog.id))
        return parts.joined(separator: "\n\n")
    }
}
