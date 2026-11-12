import AppKit
import BuoyCore
import SwiftUI

// MARK: - The companion's notes

struct MemoryView: View {
    @Environment(AppModel.self) private var model
    @State private var deleting: MemoryNote?

    var body: some View {
        let name = model.settings.companionName
        Page(
            title: tr("%@'s notes", "\(name)"),
            lead: tr("This is everything %@ carries from one dialog to the next. %@ writes and rewrites these notes; your dialogs and results are read-only to it. You can delete any note.", "\(name)", "\(name)")
        ) {
            if model.notes.isEmpty {
                Text(tr("No notes yet. They appear after your first dialog.")).font(.text(14)).foregroundStyle(Tone.soft)
            }
            ForEach(model.notes) { note in
                VStack(alignment: .leading, spacing: 6) {
                    HStack(alignment: .firstTextBaseline) {
                        Text(note.key).font(.display(19)).foregroundStyle(Tone.ink)
                        Text(tr("updated %@", note.updatedAt.relativeDay(to: model.now))).font(.text(12)).foregroundStyle(Tone.soft)
                        Spacer()
                        Button(tr("Delete")) { deleting = note }.buttonStyle(QuietButton())
                    }
                    Text(note.content).font(.text(14)).foregroundStyle(Tone.ink).lineSpacing(4).textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Rule()
            }

            let history = model.store.memory.history().suffix(15).reversed()
            if !history.isEmpty {
                VStack(alignment: .leading, spacing: 5) {
                    Heading(text: tr("Recent changes")).padding(.bottom, 4)
                    ForEach(Array(history.enumerated()), id: \.offset) { _, entry in
                        Text(Self.change(entry, companion: name))
                            .font(.text(12)).foregroundStyle(Tone.soft)
                    }
                }
            }
        }
        .confirmationDialog(tr("Delete the note “%@”?", "\(deleting?.key ?? "")"), isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } })) {
            Button(tr("Delete"), role: .destructive) {
                if let deleting { model.deleteNote(deleting) }
                deleting = nil
            }
        } message: {
            Text(tr("%@ will no longer remember what it says.", "\(name)"))
        }
    }
}

extension MemoryView {
    /// One line of the change log. Whole sentences per case: the verb agrees
    /// with who acted in Ukrainian.
    static func change(_ entry: MemoryLogEntry, companion: String) -> String {
        let when = entry.at.dayAndTime
        switch (entry.actor == "user", entry.action == .write) {
        case (true, true): return tr("%@: you wrote %@", when, entry.key)
        case (true, false): return tr("%@: you deleted %@", when, entry.key)
        case (false, true): return tr("%@: %@ wrote %@", when, companion, entry.key)
        case (false, false): return tr("%@: %@ deleted %@", when, companion, entry.key)
        }
    }
}

// MARK: - Settings

struct SettingsView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        Page(title: tr("Settings")) {
            group(tr("Language")) {
                Picker("", selection: Binding(get: { model.settings.language }, set: { model.setLanguage($0) })) {
                    Text(tr("Same as this Mac")).tag("system")
                    ForEach(Lang.allCases) { lang in Text(lang.endonym).tag(lang.rawValue) }
                }
                .pickerStyle(.segmented).labelsHidden().fixedSize()
                Text(tr("Buoy's own screens change at once; the menu bar follows the next time Buoy opens. %@ answers in the language you write in.", model.settings.companionName))
                    .font(.text(13)).foregroundStyle(Tone.soft).lineSpacing(3)
            }
            group(tr("Companion")) {
                field(tr("Name"), text: $model.settings.companionName)
                HStack {
                    Text(tr("Exchanges per dialog")).font(.text(14)).foregroundStyle(Tone.ink).frame(width: 180, alignment: .leading)
                    Stepper("\(model.settings.turnBudget)", value: $model.settings.turnBudget, in: 3...20).font(.medium(14))
                }
            }
            group(tr("Model")) {
                field(tr("Model and effort"), text: $model.settings.model, hint: tr("name:effort, for example gpt-6.1-sol:high"))
                field(tr("Responses API address"), text: $model.settings.baseURL)
                field(tr("Bearer label"), text: $model.settings.bearer, hint: tr("the gateway's Codex door accepts any label; this is not a secret"))
            }
            group(tr("Reminders")) {
                Toggle(isOn: Binding(get: { model.settings.remindersEnabled }, set: { model.setReminders($0) })) {
                    Text(tr("Daily reminder in Apple Reminders")).font(.text(14)).foregroundStyle(Tone.ink)
                }
                .toggleStyle(.switch).tint(Tone.magenta)
                .disabled(model.reminderAccess == .unavailable)
                if model.settings.remindersEnabled {
                    HStack {
                        Text(tr("Time of day")).font(.text(14)).foregroundStyle(Tone.ink).frame(width: 180, alignment: .leading)
                        DatePicker("", selection: reminderTime, displayedComponents: .hourAndMinute)
                            .labelsHidden().datePickerStyle(.field).font(.medium(14)).fixedSize()
                    }
                }
                switch model.reminderAccess {
                case .denied:
                    Text(tr("Buoy is not allowed to use Reminders. Allow it under Privacy & Security, Reminders, then switch this on again."))
                        .font(.text(13)).foregroundStyle(Tone.red).lineSpacing(3)
                    Button(tr("Open Privacy settings")) {
                        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Reminders") { NSWorkspace.shared.open(url) }
                    }
                    .buttonStyle(ChartButton())
                case .unavailable:
                    Text(tr("Reminders work from the installed Buoy.app; this is a development binary."))
                        .font(.text(13)).foregroundStyle(Tone.soft)
                default:
                    EmptyView()
                }
                if let error = model.reminderError {
                    Text(tr("Reminders did not take the change. %@", "\(error)")).font(.text(13)).foregroundStyle(Tone.red).textSelection(.enabled)
                }
                Text(tr("Buoy keeps one repeating reminder in a Reminders list named Buoy and moves it to tomorrow once you have practised today. A letter to yourself gets a reminder for the day it arrives, and a closed dialog offers one for what you agreed to try. %@ cannot create or read reminders.", "\(model.settings.companionName)"))
                    .font(.text(13)).foregroundStyle(Tone.soft).lineSpacing(3)
            }
            group(tr("Urgent help text")) {
                TextEditor(text: crisisText)
                    .font(.text(14)).scrollContentBackground(.hidden)
                    .padding(8).frame(height: 150)
                    .background(Tone.shallows.opacity(0.45), in: RoundedRectangle(cornerRadius: 6))
                Text(tr("Shown when you press Urgent help. Put the numbers and names you would really use."))
                    .font(.text(12)).foregroundStyle(Tone.soft)
            }
            group(tr("Your data")) {
                Text(model.store.root.path).font(.text(13)).foregroundStyle(Tone.soft).textSelection(.enabled)
                Text(tr("Dialogs, results and notes are plain files in this folder. Dialog text is sent to the model address above when you talk; nothing else leaves this Mac."))
                    .font(.text(13)).foregroundStyle(Tone.soft).lineSpacing(3)
                Button(tr("Show in Finder")) { NSWorkspace.shared.activateFileViewerSelecting([model.store.root]) }.buttonStyle(ChartButton())
            }
            Text(Self.buildLabel).font(.text(12)).foregroundStyle(Tone.soft)
        }
        .onChange(of: model.settings) {
            model.saveSettings()
            model.syncReminders()
        }
    }

    /// Shows the built-in text in the interface language until it is edited.
    private var crisisText: Binding<String> {
        Binding(
            get: { model.settings.crisisTextShown },
            set: { model.settings.crisisText = $0 == tr(Settings.defaultCrisisText) ? Settings.defaultCrisisText : $0 })
    }

    private var reminderTime: Binding<Date> {
        Binding(
            get: {
                Calendar.current.date(bySettingHour: model.settings.reminderHour, minute: model.settings.reminderMinute, second: 0, of: model.now) ?? model.now
            },
            set: { date in
                let parts = Calendar.current.dateComponents([.hour, .minute], from: date)
                model.settings.reminderHour = parts.hour ?? 20
                model.settings.reminderMinute = parts.minute ?? 0
            })
    }

    /// Which build this is; the CI install stamps both values into the bundle.
    static var buildLabel: String {
        let info = Bundle.main.infoDictionary ?? [:]
        let build = info["CFBundleVersion"] as? String ?? tr("development")
        let commit = info["BuoyCommit"] as? String
        return tr("Buoy build %@", "\(build)") + (commit.map { " (\($0))" } ?? "")
    }

    private func group(_ title: String, @ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Heading(text: title)
            Rule()
            content()
        }
    }

    private func field(_ label: String, text: Binding<String>, hint: String = "") -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack {
                Text(label).font(.text(14)).foregroundStyle(Tone.ink).frame(width: 180, alignment: .leading)
                TextField("", text: text)
                    .textFieldStyle(.plain).font(.text(14))
                    .padding(.horizontal, 10).padding(.vertical, 6)
                    .background(Tone.shallows.opacity(0.45), in: RoundedRectangle(cornerRadius: 6))
            }
            if !hint.isEmpty {
                Text(hint).font(.text(12)).foregroundStyle(Tone.soft).padding(.leading, 188)
            }
        }
    }
}

// MARK: - Bestiary

struct BestiaryView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let sightings = model.sightings
        Page(
            title: tr("Bestiary"),
            lead: tr("Every distortion you name in a thought record, or spot in a quiz, is a sighting. %@ of %@ creatures seen so far.", "\(sightings.count { $0.count > 0 })", "\(sightings.count)"),
            width: 780
        ) {
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 14), GridItem(.flexible(), spacing: 14)], alignment: .leading, spacing: 14) {
                ForEach(sightings) { sighting in
                    CreatureCard(sighting: sighting)
                }
            }
        }
    }
}

struct CreatureCard: View {
    var sighting: Sighting

    var body: some View {
        let seen = sighting.count > 0
        let d = sighting.distortion
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top, spacing: 12) {
                Text(seen ? d.emoji : "?")
                    .font(seen ? .system(size: 38) : .display(34))
                    .foregroundStyle(Tone.soft)
                    .frame(width: 52, height: 52)
                    .background(seen ? Tone.shallows : Tone.shallows.opacity(0.4), in: Circle())
                VStack(alignment: .leading, spacing: 2) {
                    Text(seen ? tr(d.creature) : tr("Not yet sighted")).font(.display(18)).foregroundStyle(seen ? Tone.ink : Tone.soft)
                    Text(tr(d.name)).font(.text(12)).foregroundStyle(Tone.soft)
                    if seen {
                        Text(tr(sighting.rank) + (sighting.nextAt.map { tr(", %@ of %@ sightings to the next rank", "\(sighting.count)", "\($0)") } ?? ", \(sighting.count) " + plural(sighting.count, "sighting", "sightings")))
                            .font(.medium(12)).foregroundStyle(Tone.glass)
                    }
                }
            }
            if seen {
                Text(tr(d.lore)).font(.text(13)).foregroundStyle(Tone.ink).lineSpacing(3).fixedSize(horizontal: false, vertical: true)
                if sighting.level >= 2 {
                    Text(tr("How to tame it: ") + tr(d.antidote)).font(.text(13)).foregroundStyle(Tone.soft).lineSpacing(3).fixedSize(horizontal: false, vertical: true)
                } else {
                    Text(tr("Taming notes unlock at three sightings.")).font(.text(12)).foregroundStyle(Tone.soft)
                }
            } else {
                Text(tr(d.definition)).font(.text(13)).foregroundStyle(Tone.soft).lineSpacing(3).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(14)
        .frame(maxWidth: .infinity, minHeight: 170, alignment: .topLeading)
        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Tone.rule))
    }
}

// MARK: - Bottles

struct BottlesView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let opened = Insights.openedBottleIDs(in: model.records)
        let kept = Insights.bottles(in: model.records, now: model.now).filter { opened.contains($0.id) }.reversed()
        let adrift = model.records.filter { record in
            guard record.form == "bottle", let days = record.answers["days"]?.number else { return false }
            return record.at.addingTimeInterval(days * 86_400) > model.now
        }
        Page(
            title: tr("Bottles"),
            lead: tr("Notes from you to you. Some you send on purpose; others are your own best answers, returned on a day you need them.")
        ) {
            Button(tr("Cast a bottle")) { model.sheet = .form(Catalog.bottle, editing: nil) }.buttonStyle(ChartButton(prominent: true))
            if !adrift.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Heading(text: tr("Still at sea"))
                    ForEach(adrift) { record in
                        let arrives = record.at.addingTimeInterval((record.answers["days"]?.number ?? 0) * 86_400)
                        Text(tr("Cast %@, arrives %@. No peeking.", "\(record.at.shortDay)", "\(arrives.shortDay)")).font(.text(13)).foregroundStyle(Tone.soft)
                    }
                }
            }
            if !kept.isEmpty {
                VStack(alignment: .leading, spacing: 14) {
                    Heading(text: tr("Kept"))
                    ForEach(Array(kept)) { bottle in
                        VStack(alignment: .leading, spacing: 4) {
                            Text(bottle.text).font(.serif(16)).foregroundStyle(Tone.ink).lineSpacing(4).fixedSize(horizontal: false, vertical: true)
                            Text(tr("You, %@", bottle.date.shortDay)).font(.text(12)).foregroundStyle(Tone.soft)
                        }
                        Rule()
                    }
                }
            }
        }
    }
}

struct BottleSheet: View {
    @Environment(AppModel.self) private var model
    var bottle: Bottle

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            if bottle.kind == .empty {
                Text(tr("An empty bottle")).font(.display(26)).foregroundStyle(Tone.ink)
                Text(tr("You have shown up three days running. Write a short note to the person you will be a few weeks from now: what you are working on, what you hope they remember. The sea will bring it back on the day you choose."))
                    .font(.text(15)).foregroundStyle(Tone.ink).lineSpacing(4)
                HStack {
                    Button(tr("Not now")) { model.sheet = nil }.buttonStyle(QuietButton()).keyboardShortcut(.cancelAction)
                    Spacer()
                    Button(tr("Write the note")) { model.sheet = .form(Catalog.bottle, editing: nil) }.buttonStyle(ChartButton(prominent: true))
                }
            } else {
                Text(heading).font(.text(13)).foregroundStyle(Tone.soft)
                if !bottle.context.isEmpty, bottle.kind == .ownWords {
                    Text(tr("The thought was: “%@”", "\(bottle.context)")).font(.text(13)).foregroundStyle(Tone.soft)
                }
                Text(bottle.text).font(.display(21)).foregroundStyle(Tone.ink).lineSpacing(6).fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)
                if bottle.kind == .ownWords {
                    Text(tr("You believed this enough, that day, to drop the thought's hold by thirty points or more."))
                        .font(.text(13)).foregroundStyle(Tone.soft)
                }
                HStack {
                    Spacer()
                    Button(tr("Keep it")) {
                        model.keepBottle(bottle)
                        model.sheet = nil
                    }
                    .buttonStyle(ChartButton(prominent: true)).keyboardShortcut(.defaultAction)
                }
            }
        }
        .padding(30)
        .frame(width: 520)
    }

    private var heading: String {
        switch bottle.kind {
        case .letter: tr("You wrote this on %@, for today:", "\(bottle.date.longDay)")
        case .goodThing: tr("On %@ you wrote down something that went well:", "\(bottle.date.longDay)")
        default: tr("On %@ you answered a hard thought like this:", "\(bottle.date.longDay)")
        }
    }
}
