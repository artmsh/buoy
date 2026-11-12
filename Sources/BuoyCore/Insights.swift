import Foundation

public struct PlanItem: Sendable, Identifiable, Hashable {
    public enum Action: Sendable, Hashable {
        case form(String)
        case dialog(String)
        case spotQuiz
    }

    public var id: String
    public var title: String
    public var detail: String
    public var minutes: Int
    public var action: Action
    public var done: Bool
}

public struct Sighting: Sendable, Identifiable, Hashable {
    public var distortion: Distortion
    public var count: Int
    public var id: String { distortion.id }

    public static let thresholds = [1, 3, 7, 15]
    public static let ranks = ["unseen", "spotted", "tracked", "tamed", "befriended"]

    public var level: Int { Self.thresholds.count { count >= $0 } }
    public var rank: String { Self.ranks[level] }
    public var nextAt: Int? { Self.thresholds.first { $0 > count } }
}

public struct Bottle: Sendable, Identifiable, Hashable {
    public enum Kind: String, Sendable { case ownWords, goodThing, letter, empty }
    public var id: String
    public var kind: Kind
    public var date: Date
    public var text: String
    /// What the text was about (the thought it answered), if anything.
    public var context: String
}

public enum Insights {
    // MARK: Days and streak

    public static func activeDays(records: [Record], dialogs: [Dialog], calendar: Calendar = .current) -> Set<Date> {
        var days = Set(records.filter { $0.form != "bottle-opened" }.map { calendar.startOfDay(for: $0.at) })
        for dialog in dialogs where dialog.userTurns > 0 {
            days.insert(calendar.startOfDay(for: dialog.startedAt))
        }
        return days
    }

    /// Consecutive active days ending today, or yesterday if today has not started yet.
    public static func streak(days: Set<Date>, now: Date = Date(), calendar: Calendar = .current) -> Int {
        var day = calendar.startOfDay(for: now)
        if !days.contains(day) {
            guard let yesterday = calendar.date(byAdding: .day, value: -1, to: day), days.contains(yesterday) else { return 0 }
            day = yesterday
        }
        var count = 0
        while days.contains(day) {
            count += 1
            guard let previous = calendar.date(byAdding: .day, value: -1, to: day) else { break }
            day = previous
        }
        return count
    }

    // MARK: Series

    public static func latest(_ form: String, in records: [Record]) -> Record? {
        records.last { $0.form == form }
    }

    public static func isToday(_ record: Record?, now: Date, calendar: Calendar = .current) -> Bool {
        guard let record else { return false }
        return calendar.isDate(record.at, inSameDayAs: now)
    }

    public static func scores(_ form: String, in records: [Record]) -> [(date: Date, value: Double)] {
        records.filter { $0.form == form }.compactMap { r in r.score.map { (r.at, $0) } }
    }

    public static func series(_ field: String, form: String = "checkin", in records: [Record]) -> [(date: Date, value: Double)] {
        records.filter { $0.form == form }.compactMap { r in r.answers[field]?.number.map { (r.at, $0) } }
    }

    // MARK: Distortions and belief change

    /// Sightings come from distortions tagged in thought records and from
    /// correct answers in knowledge quizzes.
    public static func sightings(in records: [Record]) -> [Sighting] {
        var counts: [String: Int] = [:]
        for record in records {
            switch record.form {
            case "thought-record":
                for row in record.answers["thoughts"]?.rows ?? [] {
                    for name in row["distortions"]?.choices ?? [] {
                        if let d = Distortions.byName(name) { counts[d.id, default: 0] += 1 }
                    }
                }
            case "knowledge-quiz":
                for row in record.answers["items"]?.rows ?? [] where row["correct"]?.number == 1 {
                    if let topic = row["topic"]?.text, Distortions.byID(topic) != nil { counts[topic, default: 0] += 1 }
                }
            default: break
            }
        }
        return Distortions.all.map { Sighting(distortion: $0, count: counts[$0.id] ?? 0) }
    }

    /// Distortion ids the person tags most in their own thoughts.
    public static func thoughtDistortionCounts(in records: [Record]) -> [(distortion: Distortion, count: Int)] {
        var counts: [String: Int] = [:]
        for record in records where record.form == "thought-record" {
            for row in record.answers["thoughts"]?.rows ?? [] {
                for name in row["distortions"]?.choices ?? [] {
                    if let d = Distortions.byName(name) { counts[d.id, default: 0] += 1 }
                }
            }
        }
        return Distortions.all.compactMap { d in counts[d.id].map { (d, $0) } }.sorted { $0.1 > $1.1 }
    }

    /// Distortions answered wrongly more often than rightly in quizzes.
    public static func weakTopics(in records: [Record]) -> [String] {
        var right: [String: Int] = [:], wrong: [String: Int] = [:]
        for record in records where record.form == "knowledge-quiz" {
            for row in record.answers["items"]?.rows ?? [] {
                guard let topic = row["topic"]?.text else { continue }
                if row["correct"]?.number == 1 { right[topic, default: 0] += 1 } else { wrong[topic, default: 0] += 1 }
            }
        }
        return wrong.filter { $0.value > (right[$0.key] ?? 0) }.keys.sorted()
    }

    /// Mean belief in automatic thoughts before and after answering them.
    public static func beliefShift(in records: [Record]) -> (before: Double, after: Double, count: Int)? {
        var before = 0.0, after = 0.0, n = 0
        for record in records where record.form == "thought-record" {
            for row in record.answers["thoughts"]?.rows ?? [] {
                if let b = row["belief"]?.number, let a = row["beliefAfter"]?.number {
                    before += b
                    after += a
                    n += 1
                }
            }
        }
        return n > 0 ? (before / Double(n), after / Double(n), n) : nil
    }

    // MARK: Plan for today

    public static func dueScale(records: [Record], now: Date, calendar: Calendar = .current) -> FormDefinition? {
        // One scale a day keeps the plan light.
        if Catalog.scales.contains(where: { isToday(latest($0.id, in: records), now: now, calendar: calendar) }) { return nil }
        var best: (form: FormDefinition, overdue: Double)?
        for form in Catalog.scales {
            guard let cadence = form.cadenceDays else { continue }
            // Never taken counts as most overdue; ties resolve in catalog order.
            let overdue = latest(form.id, in: records).map { now.timeIntervalSince($0.at) / 86_400 } ?? .infinity
            if overdue >= Double(cadence), best == nil || overdue > best!.overdue { best = (form, overdue) }
        }
        return best?.form
    }

    /// Titles and details come back in the interface language.
    public static func plan(records: [Record], dialogs: [Dialog], now: Date = Date(), calendar: Calendar = .current) -> [PlanItem] {
        var items: [PlanItem] = []
        let today: (Record) -> Bool = { calendar.isDate($0.at, inSameDayAs: now) }
        let dayNumber = calendar.ordinality(of: .day, in: .era, for: now) ?? 0

        if latest("intake", in: records) == nil {
            let f = Catalog.intake
            items.append(PlanItem(id: "intake", title: tr("Introduce yourself"), detail: tr("So your companion starts from what matters to you"), minutes: f.minutes, action: .form(f.id), done: false))
        }

        let checkin = records.last { $0.form == "checkin" && today($0) }
        items.append(PlanItem(
            id: "checkin", title: tr("Check in"), detail: checkin.map { RecordText.brief($0) } ?? tr("Mood, energy, sleep"),
            minutes: 1, action: .form("checkin"), done: checkin != nil))

        let scaleToday = Catalog.scales.first { form in records.contains { $0.form == form.id && today($0) } }
        if let scale = scaleToday ?? dueScale(records: records, now: now, calendar: calendar) {
            let done = records.last { $0.form == scale.id && today($0) }
            items.append(PlanItem(
                id: "scale", title: tr("Take the %@", tr(scale.title)), detail: done.map { RecordText.brief($0) } ?? tr(scale.subtitle),
                minutes: scale.minutes, action: .form(scale.id), done: done != nil))
        }

        // A low mood today calls for the thought record; otherwise rotate.
        let lowMood = (checkin?.answers["mood"]?.number ?? 10) <= 4
        let sheet = lowMood ? Catalog.thoughtRecord : Catalog.worksheets[dayNumber % Catalog.worksheets.count]
        let sheetToday = records.last { r in today(r) && Catalog.worksheets.contains { $0.id == r.form } }
        let shown = sheetToday.flatMap { Catalog.form($0.form) } ?? sheet
        items.append(PlanItem(
            id: "practice", title: tr(shown.title), detail: tr(shown.subtitle), minutes: shown.minutes,
            action: .form(shown.id), done: sheetToday != nil))

        let quizToday = records.contains { $0.form == "knowledge-quiz" && today($0) }
        let lesson = Distortions.all[dayNumber % Distortions.all.count]
        items.append(PlanItem(
            id: "learn", title: tr("Spot the distortion"), detail: tr("Five thoughts. Today's creature: %@", tr(lesson.creature)),
            minutes: 2, action: .spotQuiz, done: quizToday))

        let hour = calendar.component(.hour, from: now)
        let kind: DialogKind = hour < 12 ? .morning : (hour >= 18 ? .evening : .free)
        let talked = dialogs.contains { calendar.isDate($0.startedAt, inSameDayAs: now) && $0.userTurns > 0 }
        items.append(PlanItem(
            id: "talk", title: kind == .free ? tr("Talk it over") : tr(kind.title), detail: tr(kind.blurb),
            minutes: 5, action: .dialog(kind.rawValue), done: talked))
        return items
    }

    // MARK: Bottles

    /// Everything that can wash ashore: the person's own strongest rational
    /// responses, good things they noted, and letters whose time has come.
    public static func bottles(in records: [Record], now: Date = Date()) -> [Bottle] {
        var out: [Bottle] = []
        for record in records {
            switch record.form {
            case "thought-record":
                for (index, row) in (record.answers["thoughts"]?.rows ?? []).enumerated() {
                    guard let response = row["response"]?.text, !response.isEmpty,
                          let before = row["belief"]?.number, let after = row["beliefAfter"]?.number,
                          before - after >= 30
                    else { continue }
                    out.append(Bottle(id: "\(record.id)-t\(index)", kind: .ownWords, date: record.at, text: response, context: row["thought"]?.text ?? ""))
                }
            case "good-things":
                for (index, row) in (record.answers["things"]?.rows ?? []).enumerated() {
                    guard let what = row["what"]?.text, !what.isEmpty else { continue }
                    out.append(Bottle(id: "\(record.id)-g\(index)", kind: .goodThing, date: record.at, text: what, context: row["why"]?.text ?? ""))
                }
            case "bottle":
                guard let letter = record.answers["letter"]?.text, let days = record.answers["days"]?.number else { continue }
                if record.at.addingTimeInterval(days * 86_400) <= now {
                    out.append(Bottle(id: record.id, kind: .letter, date: record.at, text: letter, context: ""))
                }
            default: break
            }
        }
        return out
    }

    public static func openedBottleIDs(in records: [Record]) -> Set<String> {
        Set(records.filter { $0.form == "bottle-opened" }.compactMap { $0.answers["bottle"]?.text })
    }

    /// The bottle to show on Today, if any. A due letter always arrives. Own
    /// words arrive on a low-mood day. An empty bottle invites the first letter
    /// once a three-day streak exists.
    public static func bottleAshore(records: [Record], streak: Int, now: Date = Date(), calendar: Calendar = .current) -> Bottle? {
        let opened = openedBottleIDs(in: records)
        let all = bottles(in: records, now: now)
        if let letter = all.first(where: { $0.kind == .letter && !opened.contains($0.id) }) { return letter }

        let openedToday = records.contains { $0.form == "bottle-opened" && calendar.isDate($0.at, inSameDayAs: now) }
        let checkin = records.last { $0.form == "checkin" && calendar.isDate($0.at, inSameDayAs: now) }
        if !openedToday, let mood = checkin?.answers["mood"]?.number, mood <= 4 {
            // Words written today are not a message from the past.
            let candidates = all.filter { $0.kind != .letter && !calendar.isDate($0.date, inSameDayAs: now) }
            let unseen = candidates.filter { !opened.contains($0.id) }
            let pool = unseen.isEmpty ? candidates : unseen
            if !pool.isEmpty {
                let day = calendar.ordinality(of: .day, in: .era, for: now) ?? 0
                return pool[day % pool.count]
            }
        }

        let wroteLetter = records.contains { $0.form == "bottle" }
        if streak >= 3, !wroteLetter {
            return Bottle(id: "empty", kind: .empty, date: now, text: "", context: "")
        }
        return nil
    }

    public static func bottlesUnlocked(in records: [Record]) -> Bool {
        records.contains { $0.form == "bottle-opened" || $0.form == "bottle" }
    }
}
