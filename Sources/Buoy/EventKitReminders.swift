import BuoyCore
import EventKit
import Foundation

/// Carries EventKit objects across a continuation; they never leave the actor.
private struct Carried<T>: @unchecked Sendable {
    var value: T
}

enum ReminderFailure: Error, LocalizedError {
    case noAccount
    case listExists(String)

    var errorDescription: String? {
        switch self {
        case .noAccount: tr("Reminders has no account to create a list in.")
        case .listExists(let name): tr("A Reminders list named %@ already exists.", name)
        }
    }
}

/// Apple Reminders through EventKit. Everything Buoy creates lives in one list
/// of its own, and each reminder carries a `buoy://` link that both identifies
/// it and opens the app.
actor EventKitReminders: ReminderGateway {
    static let usageKey = "NSRemindersFullAccessUsageDescription"

    let listName: String
    private var store: EKEventStore?

    init(listName: String = "Buoy") {
        self.listName = listName
    }

    /// Asking without a usage description in the bundle makes the system kill
    /// the process, so a bare SwiftPM binary must not ask.
    static var canAsk: Bool { Bundle.main.object(forInfoDictionaryKey: usageKey) != nil }

    nonisolated func access() -> ReminderAccess {
        guard Self.canAsk else { return .unavailable }
        switch EKEventStore.authorizationStatus(for: .reminder) {
        case .fullAccess: return .authorized
        case .notDetermined: return .notDetermined
        default: return .denied
        }
    }

    private func events() -> EKEventStore {
        if let store { return store }
        let made = EKEventStore()
        store = made
        return made
    }

    func requestAccess() async -> Bool {
        guard Self.canAsk else { return false }
        let asking = events()
        let granted = await withCheckedContinuation { (continuation: CheckedContinuation<Bool, Never>) in
            asking.requestFullAccessToReminders { granted, _ in continuation.resume(returning: granted) }
        }
        // A store created before access was granted can keep an empty view.
        store = nil
        // The status read by `access()` trails the answer by a moment.
        for _ in 0..<40 where granted && access() != .authorized {
            try? await Task.sleep(for: .milliseconds(50))
        }
        return granted
    }

    static func link(_ id: String) -> String { "buoy://today?r=\(id)" }

    private func list(create: Bool) throws -> EKCalendar? {
        let store = events()
        if let found = store.calendars(for: .reminder).first(where: { $0.title == listName }) { return found }
        guard create else { return nil }
        guard let source = store.defaultCalendarForNewReminders()?.source ?? store.sources.first(where: { $0.sourceType == .local }) else {
            throw ReminderFailure.noAccount
        }
        let calendar = EKCalendar(for: .reminder, eventStore: store)
        calendar.title = listName
        calendar.source = source
        try store.saveCalendar(calendar, commit: true)
        return calendar
    }

    private func open(in calendar: EKCalendar) async -> [EKReminder] {
        let store = events()
        let predicate = store.predicateForIncompleteReminders(withDueDateStarting: nil, ending: nil, calendars: [calendar])
        let carried = await withCheckedContinuation { (continuation: CheckedContinuation<Carried<[EKReminder]>, Never>) in
            store.fetchReminders(matching: predicate) { continuation.resume(returning: Carried(value: $0 ?? [])) }
        }
        return carried.value
    }

    private func find(_ id: String, in calendar: EKCalendar) async -> [EKReminder] {
        let link = Self.link(id)
        return await open(in: calendar).filter { reminder in
            reminder.url?.absoluteString == link || (reminder.notes ?? "").split(separator: "\n").contains { $0 == link }
        }
    }

    func upsert(_ spec: ReminderSpec) async throws {
        guard let calendar = try list(create: true) else { return }
        let store = events()
        let matches = await find(spec.id, in: calendar)
        let reminder = matches.first ?? EKReminder(eventStore: store)
        // Duplicates can only come from outside (a sync conflict, a copy); keep one.
        for extra in matches.dropFirst() { try store.remove(extra, commit: false) }
        reminder.calendar = calendar
        reminder.title = spec.title
        reminder.notes = spec.notes + "\n\n" + Self.link(spec.id)
        reminder.url = URL(string: Self.link(spec.id))
        reminder.dueDateComponents = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: spec.due)
        reminder.alarms = [EKAlarm(absoluteDate: spec.due)]
        reminder.recurrenceRules = spec.repeatsDaily ? [EKRecurrenceRule(recurrenceWith: .daily, interval: 1, end: nil)] : nil
        try store.save(reminder, commit: true)
    }

    func remove(id: String) async throws {
        guard let calendar = try list(create: false) else { return }
        let store = events()
        let matches = await find(id, in: calendar)
        for reminder in matches { try store.remove(reminder, commit: false) }
        if !matches.isEmpty { try store.commit() }
    }

    func due(id: String) async throws -> Date? {
        guard let calendar = try list(create: false) else { return nil }
        guard let parts = await find(id, in: calendar).first?.dueDateComponents else { return nil }
        return Calendar.current.date(from: parts)
    }

    // MARK: Used by the live self-test only

    struct Snapshot: Sendable {
        var title: String
        var due: Date?
        var alarms: Int
        var repeats: Bool
        var url: String?
        var notes: String
    }

    func snapshot() async throws -> [Snapshot] {
        guard let calendar = try list(create: false) else { return [] }
        return await open(in: calendar).map { reminder in
            Snapshot(
                title: reminder.title ?? "", due: reminder.dueDateComponents.flatMap { Calendar.current.date(from: $0) },
                alarms: reminder.alarms?.count ?? 0, repeats: reminder.hasRecurrenceRules,
                url: reminder.url?.absoluteString, notes: reminder.notes ?? "")
        }
    }

    func listExists() throws -> Bool { try list(create: false) != nil }

    /// Removes the whole list. Refuses for the real one: that list holds the
    /// person's reminders and is theirs to delete.
    func deleteList() throws {
        guard listName != "Buoy", let calendar = try list(create: false) else { return }
        try events().removeCalendar(calendar, commit: true)
    }
}
