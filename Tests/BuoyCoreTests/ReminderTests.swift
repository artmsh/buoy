import Foundation
import Testing

@testable import BuoyCore

@Suite struct ReminderTests {
    let calendar = Calendar.current

    func at(_ hour: Int, _ minute: Int = 0, daysFromNow: Int = 0) -> Date {
        let day = calendar.date(byAdding: .day, value: daysFromNow, to: Date())!
        return calendar.date(bySettingHour: hour, minute: minute, second: 0, of: day)!
    }

    @Test func nextDueIsTodayOnlyWhileUsefulToday() {
        // Time still ahead, nothing practised: today.
        #expect(ReminderPlanner.nextDue(hour: 20, minute: 0, now: at(9), practicedToday: false) == at(20))
        // Already practised: tomorrow, whatever the hour.
        #expect(ReminderPlanner.nextDue(hour: 20, minute: 0, now: at(9), practicedToday: true) == at(20, daysFromNow: 1))
        // Time already passed: tomorrow, so enabling at night does not create an overdue item.
        #expect(ReminderPlanner.nextDue(hour: 20, minute: 0, now: at(21), practicedToday: false) == at(20, daysFromNow: 1))
    }

    @Test func dailyUpdateCreatesMovesOrLeaves() {
        // No reminder yet: create.
        #expect(ReminderPlanner.dailyUpdate(existingDue: nil, hour: 20, minute: 0, now: at(9), practicedToday: false) == at(20))
        // Due today, not practised: leave it, even once it is overdue.
        #expect(ReminderPlanner.dailyUpdate(existingDue: at(20), hour: 20, minute: 0, now: at(9), practicedToday: false) == nil)
        #expect(ReminderPlanner.dailyUpdate(existingDue: at(20), hour: 20, minute: 0, now: at(22), practicedToday: false) == nil)
        #expect(ReminderPlanner.dailyUpdate(existingDue: at(20, daysFromNow: -2), hour: 20, minute: 0, now: at(9), practicedToday: false) == nil)
        // Practised: today's (or an overdue) reminder moves to tomorrow.
        #expect(ReminderPlanner.dailyUpdate(existingDue: at(20), hour: 20, minute: 0, now: at(9), practicedToday: true) == at(20, daysFromNow: 1))
        #expect(ReminderPlanner.dailyUpdate(existingDue: at(20, daysFromNow: -2), hour: 20, minute: 0, now: at(9), practicedToday: true) == at(20, daysFromNow: 1))
        // Already tomorrow: nothing to do.
        #expect(ReminderPlanner.dailyUpdate(existingDue: at(20, daysFromNow: 1), hour: 20, minute: 0, now: at(9), practicedToday: true) == nil)
        // The person changed the time: reschedule.
        #expect(ReminderPlanner.dailyUpdate(existingDue: at(20), hour: 8, minute: 30, now: at(7), practicedToday: false) == at(8, 30))
    }

    @Test func bottleAndExperimentSpecs() throws {
        let cast = at(10, daysFromNow: -1)
        let record = Catalog.bottle.makeRecord(answers: ["letter": .text("Keep going."), "days": .number(7)], at: cast)
        let bottle = try #require(ReminderPlanner.bottle(record, hour: 20, minute: 0))
        #expect(bottle.id == "bottle-\(record.id)")
        #expect(bottle.due == at(20, daysFromNow: 6))
        #expect(!bottle.repeatsDaily)
        #expect(ReminderPlanner.bottle(Catalog.checkin.makeRecord(answers: [:]), hour: 20, minute: 0) == nil)

        let store = try scratchStore()
        var dialog = try store.dialogs.create(kind: "free", title: "T")
        #expect(ReminderPlanner.experiment(dialog, hour: 20, minute: 0, now: at(21)) == nil)
        dialog = try store.dialogs.append(DialogMessage(role: .assistant, text: "Try 25 minutes with Slack closed."), to: dialog.id)
        let experiment = try #require(ReminderPlanner.experiment(dialog, hour: 20, minute: 0, now: at(21)))
        #expect(experiment.notes == "Try 25 minutes with Slack closed.")
        #expect(experiment.due == at(20, daysFromNow: 1))
    }

    @Test func settingsKeepReminderFields() throws {
        var settings = Settings()
        settings.remindersEnabled = true
        settings.reminderHour = 7
        settings.reminderMinute = 45
        let decoded = try JSONDecoder().decode(Settings.self, from: JSONEncoder().encode(settings))
        #expect(decoded == settings)
        #expect(try JSONDecoder().decode(Settings.self, from: Data("{}".utf8)).remindersEnabled == false)
    }
}
