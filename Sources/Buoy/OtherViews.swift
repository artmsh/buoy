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
            title: "\(name)'s notes",
            lead: "This is everything \(name) carries from one dialog to the next. \(name) writes and rewrites these notes; your dialogs and results are read-only to it. You can delete any note."
        ) {
            if model.notes.isEmpty {
                Text("No notes yet. They appear after your first dialog.").font(.text(14)).foregroundStyle(Tone.soft)
            }
            ForEach(model.notes) { note in
                VStack(alignment: .leading, spacing: 6) {
                    HStack(alignment: .firstTextBaseline) {
                        Text(note.key).font(.display(19)).foregroundStyle(Tone.ink)
                        Text("updated \(note.updatedAt.relativeDay(to: model.now))").font(.text(12)).foregroundStyle(Tone.soft)
                        Spacer()
                        Button("Delete") { deleting = note }.buttonStyle(QuietButton())
                    }
                    Text(note.content).font(.text(14)).foregroundStyle(Tone.ink).lineSpacing(4).textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Rule()
            }

            let history = model.store.memory.history().suffix(15).reversed()
            if !history.isEmpty {
                VStack(alignment: .leading, spacing: 5) {
                    Heading(text: "Recent changes").padding(.bottom, 4)
                    ForEach(Array(history.enumerated()), id: \.offset) { _, entry in
                        Text("\(entry.at.dayAndTime): \(entry.actor == "user" ? "you" : name) \(entry.action == .write ? "wrote" : "deleted") \(entry.key)")
                            .font(.text(12)).foregroundStyle(Tone.soft)
                    }
                }
            }
        }
        .confirmationDialog("Delete the note “\(deleting?.key ?? "")”?", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } })) {
            Button("Delete", role: .destructive) {
                if let deleting { model.deleteNote(deleting) }
                deleting = nil
            }
        } message: {
            Text("\(name) will no longer remember what it says.")
        }
    }
}

// MARK: - Settings

struct SettingsView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        Page(title: "Settings") {
            group("Companion") {
                field("Name", text: $model.settings.companionName)
                HStack {
                    Text("Exchanges per dialog").font(.text(14)).foregroundStyle(Tone.ink).frame(width: 180, alignment: .leading)
                    Stepper("\(model.settings.turnBudget)", value: $model.settings.turnBudget, in: 3...20).font(.medium(14))
                }
            }
            group("Model") {
                field("Model and effort", text: $model.settings.model, hint: "name:effort, for example gpt-6.1-sol:high")
                field("Responses API address", text: $model.settings.baseURL)
                field("Bearer label", text: $model.settings.bearer, hint: "the gateway's Codex door accepts any label; this is not a secret")
            }
            group("Reminders") {
                Toggle(isOn: Binding(get: { model.settings.remindersEnabled }, set: { model.setReminders($0) })) {
                    Text("Daily reminder in Apple Reminders").font(.text(14)).foregroundStyle(Tone.ink)
                }
                .toggleStyle(.switch).tint(Tone.magenta)
                .disabled(model.reminderAccess == .unavailable)
                if model.settings.remindersEnabled {
                    HStack {
                        Text("Time of day").font(.text(14)).foregroundStyle(Tone.ink).frame(width: 180, alignment: .leading)
                        DatePicker("", selection: reminderTime, displayedComponents: .hourAndMinute)
                            .labelsHidden().datePickerStyle(.field).font(.medium(14)).fixedSize()
                    }
                }
                switch model.reminderAccess {
                case .denied:
                    Text("Buoy is not allowed to use Reminders. Allow it under Privacy & Security, Reminders, then switch this on again.")
                        .font(.text(13)).foregroundStyle(Tone.red).lineSpacing(3)
                    Button("Open Privacy settings") {
                        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Reminders") { NSWorkspace.shared.open(url) }
                    }
                    .buttonStyle(ChartButton())
                case .unavailable:
                    Text("Reminders work from the installed Buoy.app; this is a development binary.")
                        .font(.text(13)).foregroundStyle(Tone.soft)
                default:
                    EmptyView()
                }
                if let error = model.reminderError {
                    Text("Reminders did not take the change. \(error)").font(.text(13)).foregroundStyle(Tone.red).textSelection(.enabled)
                }
                Text("Buoy keeps one repeating reminder in a Reminders list named Buoy and moves it to tomorrow once you have practised today. A letter to yourself gets a reminder for the day it arrives, and a closed dialog offers one for what you agreed to try. \(model.settings.companionName) cannot create or read reminders.")
                    .font(.text(13)).foregroundStyle(Tone.soft).lineSpacing(3)
            }
            group("Urgent help text") {
                TextEditor(text: $model.settings.crisisText)
                    .font(.text(14)).scrollContentBackground(.hidden)
                    .padding(8).frame(height: 150)
                    .background(Tone.shallows.opacity(0.45), in: RoundedRectangle(cornerRadius: 6))
                Text("Shown when you press Urgent help. Put the numbers and names you would really use.")
                    .font(.text(12)).foregroundStyle(Tone.soft)
            }
            group("Your data") {
                Text(model.store.root.path).font(.text(13)).foregroundStyle(Tone.soft).textSelection(.enabled)
                Text("Dialogs, results and notes are plain files in this folder. Dialog text is sent to the model address above when you talk; nothing else leaves this Mac.")
                    .font(.text(13)).foregroundStyle(Tone.soft).lineSpacing(3)
                Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([model.store.root]) }.buttonStyle(ChartButton())
            }
            Text(Self.buildLabel).font(.text(12)).foregroundStyle(Tone.soft)
        }
        .onChange(of: model.settings) {
            model.saveSettings()
            model.syncReminders()
        }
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
        let build = info["CFBundleVersion"] as? String ?? "development"
        let commit = info["BuoyCommit"] as? String
        return "Buoy build \(build)" + (commit.map { " (\($0))" } ?? "")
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
            title: "Bestiary",
            lead: "Every distortion you name in a thought record, or spot in a quiz, is a sighting. \(sightings.count { $0.count > 0 }) of \(sightings.count) creatures seen so far.",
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
                    Text(seen ? d.creature : "Not yet sighted").font(.display(18)).foregroundStyle(seen ? Tone.ink : Tone.soft)
                    Text(d.name).font(.text(12)).foregroundStyle(Tone.soft)
                    if seen {
                        Text(sighting.rank + (sighting.nextAt.map { ", \(sighting.count) of \($0) sightings to the next rank" } ?? ", \(sighting.count) sightings"))
                            .font(.medium(12)).foregroundStyle(Tone.glass)
                    }
                }
            }
            if seen {
                Text(d.lore).font(.text(13)).foregroundStyle(Tone.ink).lineSpacing(3).fixedSize(horizontal: false, vertical: true)
                if sighting.level >= 2 {
                    Text("How to tame it: " + d.antidote).font(.text(13)).foregroundStyle(Tone.soft).lineSpacing(3).fixedSize(horizontal: false, vertical: true)
                } else {
                    Text("Taming notes unlock at three sightings.").font(.text(12)).foregroundStyle(Tone.soft)
                }
            } else {
                Text(d.definition).font(.text(13)).foregroundStyle(Tone.soft).lineSpacing(3).fixedSize(horizontal: false, vertical: true)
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
            title: "Bottles",
            lead: "Notes from you to you. Some you send on purpose; others are your own best answers, returned on a day you need them."
        ) {
            Button("Cast a bottle") { model.sheet = .form(Catalog.bottle, editing: nil) }.buttonStyle(ChartButton(prominent: true))
            if !adrift.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Heading(text: "Still at sea")
                    ForEach(adrift) { record in
                        let arrives = record.at.addingTimeInterval((record.answers["days"]?.number ?? 0) * 86_400)
                        Text("Cast \(record.at.shortDay), arrives \(arrives.shortDay). No peeking.").font(.text(13)).foregroundStyle(Tone.soft)
                    }
                }
            }
            if !kept.isEmpty {
                VStack(alignment: .leading, spacing: 14) {
                    Heading(text: "Kept")
                    ForEach(Array(kept)) { bottle in
                        VStack(alignment: .leading, spacing: 4) {
                            Text(bottle.text).font(.serif(16)).foregroundStyle(Tone.ink).lineSpacing(4).fixedSize(horizontal: false, vertical: true)
                            Text("You, \(bottle.date.shortDay)").font(.text(12)).foregroundStyle(Tone.soft)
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
                Text("An empty bottle").font(.display(26)).foregroundStyle(Tone.ink)
                Text("You have shown up three days running. Write a short note to the person you will be a few weeks from now: what you are working on, what you hope they remember. The sea will bring it back on the day you choose.")
                    .font(.text(15)).foregroundStyle(Tone.ink).lineSpacing(4)
                HStack {
                    Button("Not now") { model.sheet = nil }.buttonStyle(QuietButton()).keyboardShortcut(.cancelAction)
                    Spacer()
                    Button("Write the note") { model.sheet = .form(Catalog.bottle, editing: nil) }.buttonStyle(ChartButton(prominent: true))
                }
            } else {
                Text(heading).font(.text(13)).foregroundStyle(Tone.soft)
                if !bottle.context.isEmpty, bottle.kind == .ownWords {
                    Text("The thought was: “\(bottle.context)”").font(.text(13)).foregroundStyle(Tone.soft)
                }
                Text(bottle.text).font(.display(21)).foregroundStyle(Tone.ink).lineSpacing(6).fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)
                if bottle.kind == .ownWords {
                    Text("You believed this enough, that day, to drop the thought's hold by thirty points or more.")
                        .font(.text(13)).foregroundStyle(Tone.soft)
                }
                HStack {
                    Spacer()
                    Button("Keep it") {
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
        case .letter: "You wrote this on \(bottle.date.longDay), for today:"
        case .goodThing: "On \(bottle.date.longDay) you wrote down something that went well:"
        default: "On \(bottle.date.longDay) you answered a hard thought like this:"
        }
    }
}
