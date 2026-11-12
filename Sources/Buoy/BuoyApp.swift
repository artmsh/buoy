import AppKit
import BuoyCore
import SwiftUI

@main
struct BuoyApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @State private var model: AppModel

    init() {
        let arguments = CommandLine.arguments
        if let index = arguments.firstIndex(of: "--shots"), index + 1 < arguments.count {
            Shots.run(into: URL(fileURLWithPath: arguments[index + 1], isDirectory: true))
        }
        if arguments.contains("--selftest") { SelfTest.run() }
        if arguments.contains("--selftest-reminders") { ReminderSelfTest.run() }
        if let index = arguments.firstIndex(of: "--icon"), index + 1 < arguments.count {
            IconMaker.run(to: URL(fileURLWithPath: arguments[index + 1]))
        }
        // A store that cannot be created leaves nothing to run on.
        let store = try! DataStore(root: DataStore.defaultRoot())
        _model = State(initialValue: AppModel(store: store))
    }

    var body: some Scene {
        WindowGroup("Buoy") {
            RootView()
                .environment(model)
                .frame(minWidth: 920, minHeight: 620)
                // A reminder's buoy:// link lands on Today, in the window already open.
                .onOpenURL { _ in
                    model.sheet = nil
                    model.screen = .today
                }
                .handlesExternalEvents(preferring: ["*"], allowing: ["*"])
                .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
                    // Coming back to the app: the day may have changed, or the
                    // reminder may have been ticked off or deleted in Reminders.
                    model.syncReminders(recheck: true)
                }
        }
        .handlesExternalEvents(matching: ["*"])
        .defaultSize(width: 1120, height: 760)
        .windowStyle(.hiddenTitleBar)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("New Dialog") { model.startDialog(.free) }.keyboardShortcut("n")
                Button("Daily Check-in") { model.sheet = .form(Catalog.checkin, editing: nil) }.keyboardShortcut("d")
            }
            CommandGroup(replacing: .appSettings) {
                Button("Settings…") { model.screen = .settings }.keyboardShortcut(",")
            }
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        // Needed when launched as a bare SwiftPM binary rather than a bundle.
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}

struct RootView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        HStack(spacing: 0) {
            Sidebar()
            Rectangle().fill(Tone.rule).frame(width: 1)
            ScreenView(screen: model.screen)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background(Tone.paper)
        .ignoresSafeArea()
        .sheet(item: $model.sheet) { sheet in
            SheetView(sheet: sheet).environment(model)
        }
    }
}

struct ScreenView: View {
    var screen: Screen

    var body: some View {
        switch screen {
        case .today: TodayView()
        case .talk: TalkView()
        case .checkins:
            LibraryView(
                title: "Check-ins", lead: "Short measurements, repeated. One reading says little; the line they draw over weeks says a lot.",
                forms: [Catalog.checkin] + Catalog.scales + [Catalog.intake])
        case .practice:
            LibraryView(
                title: "Practice", lead: "Written exercises. Doing them on paper, so to speak, is what makes them work: thoughts are slippery until they are in a sentence.",
                forms: Catalog.worksheets, showsBreathing: true)
        case .learn: LearnView()
        case .insights: InsightsView()
        case .memory: MemoryView()
        case .bestiary: BestiaryView()
        case .bottles: BottlesView()
        case .settings: SettingsView()
        }
    }
}

struct Sidebar: View {
    @Environment(AppModel.self) private var model

    private var items: [(Screen, String, String)] {
        var items: [(Screen, String, String)] = [
            (.today, "Today", "sun.horizon"),
            (.talk, "Talk", "bubble.left.and.bubble.right"),
            (.checkins, "Check-ins", "gauge.with.needle"),
            (.practice, "Practice", "pencil.and.list.clipboard"),
            (.learn, "Learn", "book"),
            (.insights, "Insights", "chart.xyaxis.line"),
            (.memory, "\(model.settings.companionName)'s notes", "note.text"),
        ]
        if model.bestiaryUnlocked { items.append((.bestiary, "Bestiary", "fish")) }
        if model.bottlesUnlocked { items.append((.bottles, "Bottles", "envelope")) }
        return items
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("Buoy").font(.display(26)).foregroundStyle(Tone.ink)
                .padding(.leading, 12).padding(.top, 44).padding(.bottom, 18)
            ForEach(items, id: \.0) { screen, label, symbol in
                row(screen, label, symbol)
            }
            Spacer()
            Button { model.sheet = .crisis } label: {
                Label("Urgent help", systemImage: "lifepreserver").font(.medium(13)).foregroundStyle(Tone.red)
                    .padding(.horizontal, 12).padding(.vertical, 6)
            }
            .buttonStyle(.plain)
            row(.settings, "Settings", "gearshape")
        }
        .padding(.horizontal, 10)
        .padding(.bottom, 14)
        .frame(width: 196, alignment: .leading)
        .background(Tone.panel)
    }

    private func row(_ screen: Screen, _ label: String, _ symbol: String) -> some View {
        let selected = model.screen == screen
        return Button { model.screen = screen } label: {
            HStack(spacing: 9) {
                Image(systemName: symbol).frame(width: 18).foregroundStyle(selected ? Tone.magenta : Tone.soft)
                Text(label).font(selected ? .strong(14) : .text(14)).foregroundStyle(Tone.ink)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .background(selected ? Tone.shallows : Color.clear, in: RoundedRectangle(cornerRadius: 6))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

struct SheetView: View {
    var sheet: Sheet

    var body: some View {
        Group {
            switch sheet {
            case .form(let form, let editing): FormSheet(form: form, editing: editing)
            case .result(let record, let caught): ResultSheet(record: record, caught: caught)
            case .knowledge(let title, let items): KnowledgeSheet(title: title, items: items)
            case .record(let record): RecordSheet(record: record)
            case .bottle(let bottle): BottleSheet(bottle: bottle)
            case .breathing: BreathingSheet()
            case .crisis: CrisisSheet()
            }
        }
        .background(Tone.paper)
    }
}
