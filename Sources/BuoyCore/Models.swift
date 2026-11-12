import Foundation

// MARK: - Dialogs

public enum Role: String, Codable, Sendable {
    case user, assistant
    /// App-generated marker (dialog opened, wrap-up requested). Kept in the
    /// transcript so the file is a faithful account of what the model was told.
    case event
}

public struct MemoryOp: Codable, Sendable, Hashable {
    public enum Action: String, Codable, Sendable { case write, delete }
    public var action: Action
    public var key: String

    public init(action: Action, key: String) {
        self.action = action
        self.key = key
    }
}

public struct DialogMessage: Codable, Sendable, Identifiable, Hashable {
    public var id: UUID
    public var role: Role
    public var text: String
    public var at: Date
    /// Memory changes the assistant made while producing this message.
    public var memoryOps: [MemoryOp]

    public init(id: UUID = UUID(), role: Role, text: String, at: Date = Date(), memoryOps: [MemoryOp] = []) {
        self.id = id
        self.role = role
        self.text = text
        self.at = at
        self.memoryOps = memoryOps
    }
}

public struct Dialog: Codable, Sendable, Identifiable, Hashable {
    public var id: String
    public var kind: String
    public var title: String
    public var startedAt: Date
    public var closedAt: Date?
    /// What the dialog was started from: a record id (debrief), a topic (learn)
    /// or a thought (trial).
    public var seed: String?
    public var messages: [DialogMessage]

    public var isClosed: Bool { closedAt != nil }
    public var userTurns: Int { messages.count { $0.role == .user } }
}

// MARK: - Records (quiz and worksheet results)

public enum Answer: Codable, Sendable, Hashable {
    case number(Double)
    case text(String)
    case choices([String])
    case rows([[String: Answer]])

    public init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if let n = try? c.decode(Double.self) {
            self = .number(n)
        } else if let s = try? c.decode(String.self) {
            self = .text(s)
        } else if let a = try? c.decode([String].self) {
            self = .choices(a)
        } else {
            self = .rows(try c.decode([[String: Answer]].self))
        }
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        switch self {
        case .number(let n): try c.encode(n)
        case .text(let s): try c.encode(s)
        case .choices(let a): try c.encode(a)
        case .rows(let r): try c.encode(r)
        }
    }

    public var number: Double? { if case .number(let n) = self { return n }; return nil }
    public var text: String? { if case .text(let s) = self { return s }; return nil }
    // An empty JSON array decodes as `.choices([])`, so both accessors accept
    // the other's empty case.
    public var choices: [String] { if case .choices(let a) = self { return a }; return [] }
    public var rows: [[String: Answer]] { if case .rows(let r) = self { return r }; return [] }

    public var isEmpty: Bool {
        switch self {
        case .number: false
        case .text(let s): s.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        case .choices(let a): a.isEmpty
        case .rows(let r): r.allSatisfy { $0.values.allSatisfy(\.isEmpty) }
        }
    }
}

public struct Record: Codable, Sendable, Identifiable, Hashable {
    public var id: String
    /// Form id from `Catalog`, or an ad-hoc kind such as `spot-distortion`.
    public var form: String
    public var at: Date
    public var answers: [String: Answer]
    public var score: Double?
    public var band: String?

    public init(id: String, form: String, at: Date, answers: [String: Answer], score: Double? = nil, band: String? = nil) {
        self.id = id
        self.form = form
        self.at = at
        self.answers = answers
        self.score = score
        self.band = band
    }
}

// MARK: - Memory

public struct MemoryNote: Codable, Sendable, Identifiable, Hashable {
    public var key: String
    public var content: String
    public var updatedAt: Date
    public var id: String { key }
}

public struct MemoryLogEntry: Codable, Sendable, Hashable {
    public var at: Date
    public var actor: String
    public var action: MemoryOp.Action
    public var key: String
    public var chars: Int
}

// MARK: - Settings

public struct Settings: Codable, Sendable, Equatable {
    public var baseURL = "https://llm-gateway.example/codex/v1"
    /// `model:effort`; the effort suffix maps to `reasoning.effort`.
    public var model = "gpt-6.1-sol:high"
    /// the gateway's Codex door takes any non-empty label here; it is not a secret.
    public var bearer = "codex"
    public var companionName = "Sol"
    /// User turns per dialog before the companion wraps up.
    public var turnBudget = 8
    public var crisisText = Settings.defaultCrisisText
    /// Keep a daily reminder in Apple Reminders, at this time of day.
    public var remindersEnabled = false
    public var reminderHour = 20
    public var reminderMinute = 0
    /// Interface language: "system", "en" or "uk".
    public var language = "system"

    /// The built-in text is shown in the interface language; text the person
    /// wrote is shown as written.
    public var crisisTextShown: String {
        crisisText == Settings.defaultCrisisText ? tr(Settings.defaultCrisisText) : crisisText
    }

    public static let defaultCrisisText = """
        If you might act on thoughts of harming yourself, or you are in danger right now, call your local emergency number (112 in Ukraine and across the EU).

        Tell someone you trust what is happening and ask them to stay with you.

        A directory of crisis lines by country: findahelpline.com

        Add the numbers and people you would actually call in Settings, so they are here when you need them.
        """

    public init() {}

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = Settings()
        baseURL = try c.decodeIfPresent(String.self, forKey: .baseURL) ?? d.baseURL
        model = try c.decodeIfPresent(String.self, forKey: .model) ?? d.model
        bearer = try c.decodeIfPresent(String.self, forKey: .bearer) ?? d.bearer
        companionName = try c.decodeIfPresent(String.self, forKey: .companionName) ?? d.companionName
        turnBudget = try c.decodeIfPresent(Int.self, forKey: .turnBudget) ?? d.turnBudget
        crisisText = try c.decodeIfPresent(String.self, forKey: .crisisText) ?? d.crisisText
        remindersEnabled = try c.decodeIfPresent(Bool.self, forKey: .remindersEnabled) ?? d.remindersEnabled
        reminderHour = try c.decodeIfPresent(Int.self, forKey: .reminderHour) ?? d.reminderHour
        reminderMinute = try c.decodeIfPresent(Int.self, forKey: .reminderMinute) ?? d.reminderMinute
        language = try c.decodeIfPresent(String.self, forKey: .language) ?? d.language
    }

    public var modelName: String { model.split(separator: ":").first.map(String.init) ?? model }
    public var effort: String {
        let parts = model.split(separator: ":")
        return parts.count > 1 ? String(parts[1]) : "high"
    }
}

// MARK: - Ids and days

public enum IDs {
    /// `yyyyMMdd-HHmmss-xxxx` in UTC, so file names sort chronologically.
    public static func make(_ date: Date = Date()) -> String {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "UTC")!
        let c = cal.dateComponents([.year, .month, .day, .hour, .minute, .second], from: date)
        let suffix = String(format: "%04x", UInt16.random(in: 0...UInt16.max))
        return String(
            format: "%04d%02d%02d-%02d%02d%02d-%@",
            c.year ?? 0, c.month ?? 0, c.day ?? 0, c.hour ?? 0, c.minute ?? 0, c.second ?? 0, suffix)
    }

    public static func isValid(_ id: String) -> Bool {
        !id.isEmpty && id.count <= 80 && id.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-") }
    }
}

public enum Stamp {
    public static func day(_ date: Date, calendar: Calendar = .current) -> String {
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }

    public static func minute(_ date: Date, calendar: Calendar = .current) -> String {
        let c = calendar.dateComponents([.hour, .minute], from: date)
        return day(date, calendar: calendar) + String(format: " %02d:%02d", c.hour ?? 0, c.minute ?? 0)
    }
}
