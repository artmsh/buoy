import Foundation

/// Reminders are created by the app, never by the model: the model's reach
/// stays limited to dialogs, results and its own notes.

public enum ReminderAccess: Sendable, Equatable {
    /// `unavailable`: this build cannot ask at all (a bare binary without the app bundle).
    case notDetermined, denied, authorized, unavailable
}

public struct ReminderSpec: Sendable, Equatable, Identifiable {
    /// Stable key; saving a spec with the same id updates the existing reminder.
    public var id: String
    public var title: String
    public var notes: String
    public var due: Date
    public var repeatsDaily: Bool

    public init(id: String, title: String, notes: String, due: Date, repeatsDaily: Bool = false) {
        self.id = id
        self.title = title
        self.notes = notes
        self.due = due
        self.repeatsDaily = repeatsDaily
    }
}

/// Seam over Apple Reminders (EventKit lives in the app target).
public protocol ReminderGateway: Sendable {
    func access() -> ReminderAccess
    func requestAccess() async -> Bool
    func upsert(_ spec: ReminderSpec) async throws
    func remove(id: String) async throws
    /// Due date of the open reminder with this id, or nil if there is none.
    func due(id: String) async throws -> Date?
}

public enum ReminderPlanner {
    public static let dailyID = "daily"

    static func at(_ hour: Int, _ minute: Int, on day: Date, calendar: Calendar) -> Date {
        calendar.date(bySettingHour: hour, minute: minute, second: 0, of: calendar.startOfDay(for: day)) ?? day
    }

    /// Today at the chosen time if that is still ahead and nothing has been
    /// practised yet; otherwise tomorrow.
    public static func nextDue(hour: Int, minute: Int, now: Date, practicedToday: Bool, calendar: Calendar = .current) -> Date {
        let today = at(hour, minute, on: now, calendar: calendar)
        if !practicedToday, today > now { return today }
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: now) ?? now
        return at(hour, minute, on: tomorrow, calendar: calendar)
    }

    /// What the daily reminder's due date should become, or nil to leave it.
    ///
    /// An overdue reminder on a day without practice is left alone: being
    /// overdue is the nudge. Practising moves it to tomorrow, so it never nags
    /// about something already done.
    public static func dailyUpdate(
        existingDue: Date?, hour: Int, minute: Int, now: Date, practicedToday: Bool, calendar: Calendar = .current
    ) -> Date? {
        let fresh = nextDue(hour: hour, minute: minute, now: now, practicedToday: practicedToday, calendar: calendar)
        guard let existingDue else { return fresh }
        let parts = calendar.dateComponents([.hour, .minute], from: existingDue)
        if parts.hour != hour || parts.minute != minute { return fresh }
        let startOfTomorrow = calendar.startOfDay(for: calendar.date(byAdding: .day, value: 1, to: now) ?? now)
        if practicedToday, existingDue < startOfTomorrow { return fresh }
        return nil
    }

    public static func daily(due: Date) -> ReminderSpec {
        ReminderSpec(
            id: dailyID, title: tr("Buoy: today's practice"),
            notes: tr("Check in, one exercise, a few minutes of talk. Opening Buoy and doing any one of them counts."),
            due: due, repeatsDaily: true)
    }

    /// A reminder for the day a letter to yourself arrives.
    public static func bottle(_ record: Record, hour: Int, minute: Int, calendar: Calendar = .current) -> ReminderSpec? {
        guard record.form == "bottle", let days = record.answers["days"]?.number else { return nil }
        let arrival = record.at.addingTimeInterval(days * 86_400)
        return ReminderSpec(
            id: "bottle-\(record.id)", title: tr("Buoy: a bottle washes ashore today"),
            notes: tr("A note you wrote to yourself on %@ is waiting on the Today screen.", Stamp.day(record.at, calendar: calendar)),
            due: at(hour, minute, on: arrival, calendar: calendar))
    }

    /// A follow-up on the experiment agreed at the end of a dialog, due the next day.
    public static func experiment(_ dialog: Dialog, hour: Int, minute: Int, now: Date, calendar: Calendar = .current) -> ReminderSpec? {
        guard let closing = dialog.messages.last(where: { $0.role == .assistant }) else { return nil }
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: now) ?? now
        let text = closing.text.count > 700 ? String(closing.text.prefix(700)) + "…" : closing.text
        return ReminderSpec(
            id: "experiment-\(dialog.id)", title: tr("Buoy: try your experiment"),
            notes: text, due: at(hour, minute, on: tomorrow, calendar: calendar))
    }
}
