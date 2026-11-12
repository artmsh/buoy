import BuoyCore
import Foundation
import Observation

enum Screen: String, Hashable {
    case today, talk, checkins, practice, learn, insights, memory, bestiary, bottles, settings
}

enum Sheet: Identifiable {
    case form(FormDefinition, editing: Record?)
    case result(Record, caught: [Distortion])
    case knowledge(title: String, items: [KnowledgeItem])
    case record(Record)
    case bottle(Bottle)
    case breathing
    case crisis

    var id: String {
        switch self {
        case .form(let form, let record): "form-\(form.id)-\(record?.id ?? "new")"
        case .result(let record, _): "result-\(record.id)"
        case .knowledge(let title, _): "knowledge-\(title)"
        case .record(let record): "record-\(record.id)"
        case .bottle(let bottle): "bottle-\(bottle.id)"
        case .breathing: "breathing"
        case .crisis: "crisis"
        }
    }
}

@MainActor @Observable
final class AppModel {
    let store: DataStore
    var transport: any LLMTransport = URLSessionTransport()
    /// Fixed clock for screenshots; nil means the real one.
    var frozenNow: Date?
    var now: Date { frozenNow ?? Date() }

    var settings: Settings
    var dialogs: [Dialog] = []
    var records: [Record] = []
    var notes: [MemoryNote] = []

    var screen: Screen = .today
    var sheet: Sheet?
    var openDialogID: String?

    // Conversation state for the open dialog.
    var draft = ""
    var streaming = ""
    var busy = false
    var activity: String?
    var chatError: String?
    private var pendingClosing = false

    var quizBusy = false
    var quizError: String?
    var buoyTaps = 0

    // Apple Reminders. The app creates reminders; the model has no tool for it.
    var reminders: any ReminderGateway = EventKitReminders() {
        didSet { reminderAccess = reminders.access() }
    }
    var reminderAccess: ReminderAccess = .notDetermined
    var reminderError: String?
    /// Dialogs whose experiment got a reminder in this run, with its due time.
    var experimentReminders: [String: Date] = [:]
    private var reminderWork: Task<Void, Never>?
    private var lastDailySync: String?

    init(store: DataStore) {
        self.store = store
        settings = store.loadSettings()
        L10n.current = L10n.resolve(settings.language)
        reminderAccess = reminders.access()
        reload()
    }

    func reload() {
        dialogs = (try? store.dialogs.all()) ?? []
        records = (try? store.records.all()) ?? []
        notes = store.memory.list()
        syncReminders()
    }

    // MARK: Derived

    var userName: String { Insights.latest("intake", in: records)?.answers["name"]?.text ?? "" }
    var streak: Int { Insights.streak(days: Insights.activeDays(records: records, dialogs: dialogs), now: now) }
    var plan: [PlanItem] { Insights.plan(records: records, dialogs: dialogs, now: now) }
    var sightings: [Sighting] { Insights.sightings(in: records) }
    var bestiaryUnlocked: Bool { sightings.contains { $0.count > 0 } }
    var bottlesUnlocked: Bool { Insights.bottlesUnlocked(in: records) }
    var trialUnlocked: Bool { dialogs.contains { $0.kind == DialogKind.trial.rawValue } }
    var bottleAshore: Bottle? { Insights.bottleAshore(records: records, streak: streak, now: now) }
    var openDialog: Dialog? { openDialogID.flatMap { id in dialogs.first { $0.id == id } } }

    // MARK: Forms and results

    /// Saves a filled form and shows its result, with any creatures newly sighted.
    func save(_ form: FormDefinition, answers: [String: Answer], editing: Record?) {
        let before = Set(sightings.filter { $0.count > 0 }.map(\.id))
        let record = form.makeRecord(id: editing?.id ?? IDs.make(now), answers: answers, at: editing?.at ?? now)
        try? store.records.save(record)
        reload()
        if form.id == "bottle" {
            remindBottle(record)
            sheet = nil
            screen = .bottles
            return
        }
        sheet = .result(record, caught: newlySighted(since: before))
    }

    func saveKnowledge(title: String, items: [KnowledgeItem], picked: [Int]) -> (record: Record, caught: [Distortion]) {
        let before = Set(sightings.filter { $0.count > 0 }.map(\.id))
        let record = SpotQuiz.record(title: title, items: items, picked: picked, at: now)
        try? store.records.save(record)
        reload()
        return (record, newlySighted(since: before))
    }

    private func newlySighted(since before: Set<String>) -> [Distortion] {
        sightings.filter { $0.count > 0 && !before.contains($0.id) }.map(\.distortion)
    }

    func logBreathing(cycles: Int) {
        try? store.records.save(Catalog.breathing.makeRecord(id: IDs.make(now), answers: ["cycles": .number(Double(cycles))], at: now))
        reload()
    }

    func deleteRecord(_ record: Record) {
        try? store.records.delete(record.id)
        reload()
    }

    func keepBottle(_ bottle: Bottle) {
        guard bottle.kind != .empty else { return }
        try? store.records.save(Record(id: IDs.make(now), form: "bottle-opened", at: now, answers: ["bottle": .text(bottle.id)]))
        reload()
    }

    func startSpotQuiz() {
        let day = UInt64(Calendar.current.ordinality(of: .day, in: .era, for: now) ?? 0)
        let round = UInt64(records.count { $0.form == "knowledge-quiz" })
        let items = SpotQuiz.make(seed: day &* 1000 &+ round, preferring: Insights.weakTopics(in: records))
        // The title is stored with the result, so it stays English; it is translated when shown.
        sheet = .knowledge(title: "Spot the distortion", items: items)
    }

    func requestGeneratedQuiz() {
        guard !quizBusy else { return }
        quizBusy = true
        quizError = nil
        let engine = DialogEngine(store: store, settings: settings, transport: transport)
        Task {
            do {
                let quiz = try await engine.generateQuiz()
                sheet = .knowledge(title: quiz.title, items: quiz.items)
            } catch {
                quizError = error.localizedDescription
            }
            quizBusy = false
        }
    }

    func perform(_ action: PlanItem.Action) {
        switch action {
        case .form(let id):
            if let form = Catalog.form(id) { sheet = .form(form, editing: nil) }
        case .dialog(let kind):
            startDialog(DialogKind(rawValue: kind) ?? .free)
        case .spotQuiz:
            startSpotQuiz()
        }
    }

    // MARK: Dialogs

    func startDialog(_ kind: DialogKind, seed: String? = nil) {
        guard !busy else { return }
        // Stored titles stay English; `Dialog.displayTitle` translates them.
        let title = kind == .free ? "Open talk" : (kind == .trial || kind == .learn ? (seed.map { "\(kind.title): \($0)" } ?? kind.title) : kind.title)
        guard let dialog = try? store.dialogs.create(kind: kind.rawValue, title: String(title.prefix(70)), seed: seed, now: now) else { return }
        sheet = nil
        screen = .talk
        openDialogID = dialog.id
        draft = ""
        chatError = nil
        reload()
        if kind.companionOpens {
            _ = try? store.dialogs.append(DialogMessage(role: .event, text: "The person opened this dialog.", at: now), to: dialog.id)
            reload()
            requestReply(closing: false)
        }
    }

    func send() {
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !busy else { return }
        // Hidden command: put a thought on trial.
        if text.lowercased().hasPrefix("/trial") {
            let thought = text.dropFirst(6).trimmingCharacters(in: .whitespaces)
            draft = ""
            startDialog(.trial, seed: thought.isEmpty ? nil : thought)
            return
        }
        guard let dialog = openDialog, !dialog.isClosed else { return }
        draft = ""
        _ = try? store.dialogs.append(DialogMessage(role: .user, text: text, at: now), to: dialog.id)
        // The first thing the person says names the dialog, unless a seed already did.
        if dialog.userTurns == 0, dialog.seed == nil {
            _ = try? store.dialogs.retitle(dialog.id, title: String(text.replacingOccurrences(of: "\n", with: " ").prefix(70)))
        }
        reload()
        requestReply(closing: dialog.userTurns + 1 >= settings.turnBudget)
    }

    func wrapUp() {
        guard let dialog = openDialog, !dialog.isClosed, !busy else { return }
        if dialog.userTurns == 0 {
            // Nothing was said; closing needs no farewell.
            _ = try? store.dialogs.close(dialog.id, now: now)
            reload()
            return
        }
        _ = try? store.dialogs.append(DialogMessage(role: .event, text: "The person asked to wrap up.", at: now), to: dialog.id)
        reload()
        requestReply(closing: true)
    }

    func retry() { requestReply(closing: pendingClosing) }

    func requestReply(closing: Bool) {
        guard let id = openDialogID, !busy else { return }
        busy = true
        streaming = ""
        activity = nil
        chatError = nil
        pendingClosing = closing
        let engine = DialogEngine(store: store, settings: settings, transport: transport)
        let store = store
        Task {
            do {
                let dialog = try store.dialogs.load(id)
                let result = try await engine.reply(to: dialog, closing: closing) { [weak self] event in
                    await self?.handle(event)
                }
                try store.dialogs.append(DialogMessage(role: .assistant, text: result.text, memoryOps: result.memoryOps), to: id)
                if closing { try store.dialogs.close(id) }
            } catch {
                chatError = error.localizedDescription
            }
            streaming = ""
            activity = nil
            busy = false
            reload()
        }
    }

    private func handle(_ event: TurnEvent) {
        switch event {
        case .delta(let text):
            streaming += text
            activity = nil
        case .tool(let name):
            activity = switch name {
            case "memory_write", "memory_delete": tr("making a note")
            case "get_results": tr("looking at your results")
            default: tr("rereading an earlier dialog")
            }
        case .memory:
            notes = store.memory.list()
        }
    }

    func deleteDialog(_ dialog: Dialog) {
        try? store.dialogs.delete(dialog.id)
        if openDialogID == dialog.id { openDialogID = nil }
        reload()
    }

    func tapBuoy() {
        buoyTaps += 1
        if buoyTaps >= 5 {
            buoyTaps = 0
            startDialog(.trial)
        }
    }

    // MARK: Memory and settings

    func deleteNote(_ note: MemoryNote) {
        try? store.memory.delete(key: note.key, actor: "user")
        reload()
    }

    func saveSettings() {
        try? store.saveSettings(settings)
    }

    /// `value` is "system", "en" or "uk". Buoy's own screens switch at once;
    /// the system-drawn parts (menu bar, date picker) read the app's language
    /// list at launch, so that is updated for the next start.
    func setLanguage(_ value: String) {
        settings.language = value
        L10n.current = L10n.resolve(value)
        saveSettings()
        if Bundle.main.bundleIdentifier != nil {
            if let lang = Lang(rawValue: value) {
                UserDefaults.standard.set([lang.rawValue], forKey: "AppleLanguages")
            } else {
                UserDefaults.standard.removeObject(forKey: "AppleLanguages")
            }
        }
        // The reminder already in Reminders is reworded too.
        syncReminders(rewrite: true)
    }

    // MARK: Apple Reminders

    var practicedToday: Bool {
        Insights.activeDays(records: records, dialogs: dialogs).contains(Calendar.current.startOfDay(for: now))
    }

    /// Runs reminder changes one after another, so two of them cannot both
    /// find "no reminder yet" and create it twice.
    private func enqueue(_ work: @escaping @MainActor (any ReminderGateway) async throws -> Void) {
        let previous = reminderWork
        let gateway = reminders
        reminderWork = Task { [weak self] in
            await previous?.value
            do {
                try await work(gateway)
            } catch {
                self?.reminderError = error.localizedDescription
                self?.lastDailySync = nil
            }
            self?.reminderAccess = gateway.access()
        }
    }

    /// Waits until every queued reminder change has been applied.
    func remindersSettled() async {
        while let work = reminderWork {
            await work.value
            if work == reminderWork { break }
        }
    }

    private func refreshDaily(_ gateway: any ReminderGateway, rewrite: Bool, allowed: Bool = false) async throws {
        guard allowed || gateway.access() == .authorized else { return }
        let (hour, minute) = (settings.reminderHour, settings.reminderMinute)
        let existing = try await gateway.due(id: ReminderPlanner.dailyID)
        var due = ReminderPlanner.dailyUpdate(existingDue: existing, hour: hour, minute: minute, now: now, practicedToday: practicedToday)
        if rewrite, due == nil { due = existing }
        if let due { try await gateway.upsert(ReminderPlanner.daily(due: due)) }
    }

    /// Keeps the daily reminder where it should be: created if missing, moved
    /// to tomorrow once today's practice is done. `rewrite` also refreshes its
    /// wording. Cheap to call often; it does nothing unless something changed.
    func syncReminders(rewrite: Bool = false, recheck: Bool = false) {
        guard settings.remindersEnabled else { return }
        let state = "\(Stamp.day(now)) \(practicedToday) \(settings.reminderHour):\(settings.reminderMinute)"
        if !rewrite, !recheck, state == lastDailySync { return }
        lastDailySync = state
        enqueue { [weak self] gateway in try await self?.refreshDaily(gateway, rewrite: rewrite) }
    }

    func setReminders(_ on: Bool) {
        reminderError = nil
        guard on else {
            settings.remindersEnabled = false
            saveSettings()
            lastDailySync = nil
            enqueue { gateway in
                if gateway.access() == .authorized { try await gateway.remove(id: ReminderPlanner.dailyID) }
            }
            return
        }
        enqueue { [weak self] gateway in
            // The answer to the question is trusted over the status, which can trail it.
            var allowed = gateway.access() == .authorized
            if gateway.access() == .notDetermined { allowed = await gateway.requestAccess() }
            guard let self, allowed else { return }
            settings.remindersEnabled = true
            saveSettings()
            try await refreshDaily(gateway, rewrite: true, allowed: true)
        }
    }

    private func remindBottle(_ record: Record) {
        guard settings.remindersEnabled,
            let spec = ReminderPlanner.bottle(record, hour: settings.reminderHour, minute: settings.reminderMinute)
        else { return }
        enqueue { gateway in
            if gateway.access() == .authorized { try await gateway.upsert(spec) }
        }
    }

    /// The person asked to be reminded of what was agreed at the end of a dialog.
    func remindExperiment(_ dialog: Dialog) {
        guard settings.remindersEnabled,
            let spec = ReminderPlanner.experiment(dialog, hour: settings.reminderHour, minute: settings.reminderMinute, now: now)
        else { return }
        reminderError = nil
        enqueue { [weak self] gateway in
            guard gateway.access() == .authorized else { return }
            try await gateway.upsert(spec)
            self?.experimentReminders[dialog.id] = spec.due
        }
    }
}
