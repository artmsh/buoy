import Foundation

/// Quizzes and worksheets are data: one definition drives the form UI, the
/// scoring, and the text rendering the model reads.

public struct ScaleOption: Sendable, Hashable {
    public var label: String
    public var value: Double
    public init(_ label: String, _ value: Double) {
        self.label = label
        self.value = value
    }
}

public enum FieldKind: Sendable {
    /// Single choice with a numeric value. Answer: `.number`.
    case scale([ScaleOption])
    /// Answer: `.number`. Untouched sliders stay unanswered.
    case slider(min: Double, max: Double, step: Double, low: String, high: String)
    /// Answer: `.text`.
    case text(multiline: Bool, placeholder: String)
    /// Multi-select. Answer: `.choices`.
    case tags([String], allowCustom: Bool)
    /// Repeatable group of sub-fields. Answer: `.rows`.
    case rows([Field], noun: String)
}

public struct Field: Sendable, Identifiable {
    public var id: String
    public var label: String
    public var help: String
    public var kind: FieldKind
    public var optional: Bool

    public init(_ id: String, _ label: String, help: String = "", optional: Bool = false, _ kind: FieldKind) {
        self.id = id
        self.label = label
        self.help = help
        self.kind = kind
        self.optional = optional
    }
}

public struct Band: Sendable, Hashable {
    public var upTo: Double
    public var label: String
    public var note: String
}

public struct Scoring: Sendable {
    public var fieldIDs: [String]
    public var multiplier: Double
    public var maxScore: Double
    /// Whether a higher score is the better outcome (WHO-5) or the worse one.
    public var higherIsBetter: Bool
    public var bands: [Band]
}

public enum FormCategory: String, Sendable {
    case checkin, scale, intake, worksheet, hidden
}

public struct FormDefinition: Sendable, Identifiable {
    public var id: String
    public var title: String
    public var subtitle: String
    public var intro: String
    public var category: FormCategory
    public var symbol: String
    public var minutes: Int
    /// Days between repeats for scales; nil for on-demand forms.
    public var cadenceDays: Int?
    public var fields: [Field]
    public var scoring: Scoring?

    public func field(_ id: String) -> Field? { fields.first { $0.id == id } }

    public func isComplete(_ answers: [String: Answer]) -> Bool {
        fields.allSatisfy { field in
            field.optional || !(answers[field.id]?.isEmpty ?? true)
        }
    }

    public func missing(_ answers: [String: Answer]) -> [Field] {
        fields.filter { !$0.optional && (answers[$0.id]?.isEmpty ?? true) }
    }

    public func score(_ answers: [String: Answer]) -> (score: Double, band: Band)? {
        guard let scoring else { return nil }
        let values = scoring.fieldIDs.compactMap { answers[$0]?.number }
        guard values.count == scoring.fieldIDs.count else { return nil }
        let total = values.reduce(0, +) * scoring.multiplier
        guard let band = scoring.bands.first(where: { total <= $0.upTo }) ?? scoring.bands.last else { return nil }
        return (total, band)
    }

    /// Builds a record, dropping empty answers and empty rows.
    public func makeRecord(id: String = IDs.make(), answers: [String: Answer], at: Date = Date()) -> Record {
        var cleaned: [String: Answer] = [:]
        for (key, value) in answers where !value.isEmpty {
            if case .rows(let rows) = value {
                cleaned[key] = .rows(rows.filter { row in !row.values.allSatisfy(\.isEmpty) }.map { $0.filter { !$0.value.isEmpty } })
            } else {
                cleaned[key] = value
            }
        }
        let scored = score(cleaned)
        return Record(id: id, form: self.id, at: at, answers: cleaned, score: scored?.score, band: scored?.band.label)
    }
}

// MARK: - Rendering for the model and for history views

public enum RecordText {
    static func number(_ n: Double) -> String {
        n == n.rounded() ? String(Int(n)) : String(format: "%.1f", n)
    }

    static func value(_ answer: Answer, field: Field?) -> String {
        switch answer {
        case .number(let n):
            if case .scale(let options)? = field?.kind, let option = options.first(where: { $0.value == n }) {
                return "\(tr(option.label)) (\(number(n)))"
            }
            return number(n)
        case .text(let s):
            return s.trimmingCharacters(in: .whitespacesAndNewlines)
        case .choices(let a):
            return a.map { tr($0) }.joined(separator: ", ")
        case .rows(let rows):
            var subfields: [Field] = []
            if case .rows(let fields, _)? = field?.kind { subfields = fields }
            return rows.enumerated().map { index, row in
                let ordered = subfields.isEmpty ? row.keys.sorted() : subfields.map(\.id)
                let parts = ordered.compactMap { key -> String? in
                    guard let v = row[key] else { return nil }
                    let sub = subfields.first { $0.id == key }
                    return "\(sub.map { tr($0.label) } ?? key): \(value(v, field: sub))"
                }
                return "\n  \(index + 1). " + parts.joined(separator: "; ")
            }.joined()
        }
    }

    /// The band of a record in the interface language. Bands are stored in
    /// English; a quiz stores "3 of 5".
    public static func band(_ record: Record) -> String? {
        guard let band = record.band else { return nil }
        let parts = band.components(separatedBy: " of ")
        if parts.count == 2, Int(parts[0]) != nil, Int(parts[1]) != nil { return tr("%@ of %@", parts[0], parts[1]) }
        return tr(band)
    }

    /// Multi-line rendering of one record, in the interface language (the
    /// model's context and tools force English around it).
    public static func full(_ record: Record) -> String {
        let form = Catalog.form(record.form)
        var lines = ["\(form.map { tr($0.title) } ?? record.form), \(Stamp.minute(record.at)) (id \(record.id))"]
        if let score = record.score {
            let scored = form?.scoring.map { tr("%@ of %@", number(score), number($0.maxScore)) } ?? number(score)
            lines.append(tr("Score: %@", scored) + (band(record).map { ", \($0)" } ?? ""))
        }
        let keys = form.map { $0.fields.map(\.id) } ?? record.answers.keys.sorted()
        for key in keys {
            guard let answer = record.answers[key] else { continue }
            let field = form?.field(key)
            lines.append("\(field.map { tr($0.label) } ?? key): \(value(answer, field: field))")
        }
        return lines.joined(separator: "\n")
    }

    /// One line, for lists and digests.
    public static func brief(_ record: Record) -> String {
        let form = Catalog.form(record.form)
        var parts: [String] = []
        if let score = record.score {
            parts.append(tr("score %@", number(score)) + (band(record).map { " (\($0))" } ?? ""))
        }
        switch record.form {
        case "checkin":
            for key in ["mood", "energy", "anxiety", "sleep"] {
                if let n = record.answers[key]?.number { parts.append("\(tr(key)) \(number(n))") }
            }
            let emotions = record.answers["emotions"]?.choices ?? []
            if !emotions.isEmpty { parts.append(emotions.map { tr($0) }.joined(separator: "/")) }
            if let note = record.answers["note"]?.text, !note.isEmpty { parts.append("“\(note)”") }
        default:
            let firstText = (form?.fields ?? []).lazy.compactMap { field -> String? in
                guard let answer = record.answers[field.id] else { return nil }
                switch answer {
                case .text(let s): return s
                case .rows(let rows):
                    return rows.first.flatMap { row in row.values.lazy.compactMap(\.text).first }
                default: return nil
                }
            }.first
            if let firstText, record.score == nil {
                let flat = firstText.replacingOccurrences(of: "\n", with: " ")
                parts.append(flat.count > 90 ? String(flat.prefix(90)) + "…" : flat)
            }
        }
        return parts.joined(separator: ", ")
    }
}
