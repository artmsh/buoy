import BuoyCore
import SwiftUI

struct TalkView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        if let dialog = model.openDialog {
            ConversationView(dialog: dialog)
        } else {
            DialogListView()
        }
    }
}

struct DialogListView: View {
    @Environment(AppModel.self) private var model
    @State private var topic = ""

    private var starters: [DialogKind] {
        DialogKind.starters + (model.trialUnlocked ? [.trial] : [])
    }

    var body: some View {
        Page(
            title: tr("Talk with %@", "\(model.settings.companionName)"),
            lead: tr("Dialogs are short on purpose, about %@ exchanges: one focus, one technique, one thing to try before next time.", "\(model.settings.turnBudget)")
        ) {
            VStack(alignment: .leading, spacing: 0) {
                Rule()
                ForEach(starters) { kind in
                    Button { model.startDialog(kind) } label: {
                        HStack(spacing: 14) {
                            Image(systemName: kind.symbol).font(.system(size: 15)).foregroundStyle(Tone.magenta).frame(width: 24)
                            Text(tr(kind.title)).font(.medium(15)).foregroundStyle(Tone.ink).frame(width: 220, alignment: .leading)
                            Text(tr(kind.blurb)).font(.text(13)).foregroundStyle(Tone.soft).lineLimit(1)
                            Spacer(minLength: 0)
                        }
                        .padding(.vertical, 10)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .disabled(model.busy)
                    Rule()
                }
            }

            let past = model.dialogs.filter { !$0.messages.isEmpty }.reversed()
            if !past.isEmpty {
                VStack(alignment: .leading, spacing: 0) {
                    Heading(text: tr("Earlier dialogs"), trailing: "\(past.count)").padding(.bottom, 10)
                    Rule()
                    ForEach(Array(past)) { dialog in
                        Button { model.openDialogID = dialog.id } label: {
                            HStack(alignment: .firstTextBaseline, spacing: 14) {
                                Text(dialog.startedAt.shortDay).font(.text(13)).foregroundStyle(Tone.soft).frame(width: 60, alignment: .leading)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(dialog.displayTitle).font(.medium(14)).foregroundStyle(Tone.ink).lineLimit(1)
                                    Text(tr(DialogKind(rawValue: dialog.kind)?.title ?? dialog.kind) + (dialog.isClosed ? "" : tr(", still open")))
                                        .font(.text(12)).foregroundStyle(Tone.soft)
                                }
                                Spacer(minLength: 0)
                            }
                            .padding(.vertical, 9)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .contextMenu {
                            Button(tr("Delete Dialog"), role: .destructive) { model.deleteDialog(dialog) }
                        }
                        Rule()
                    }
                }
            }
        }
    }
}

struct ConversationView: View {
    @Environment(AppModel.self) private var model
    var dialog: Dialog
    @FocusState private var composing: Bool

    private var kind: DialogKind { DialogKind(rawValue: dialog.kind) ?? .free }
    private var visible: [DialogMessage] { dialog.messages.filter { $0.role != .event } }

    var body: some View {
        @Bindable var model = model
        VStack(spacing: 0) {
            header
            Rule()
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 20) {
                        if visible.isEmpty, !model.busy, !dialog.isClosed {
                            Text(kind == .free ? tr("Say what is on your mind. A sentence is enough to start.") : tr(kind.blurb))
                                .font(.display(18)).foregroundStyle(Tone.soft)
                        }
                        ForEach(visible) { message in
                            MessageView(message: message, companion: model.settings.companionName)
                        }
                        if model.busy {
                            StreamingView(text: model.streaming, activity: model.activity, companion: model.settings.companionName)
                        }
                        if let error = model.chatError {
                            VStack(alignment: .leading, spacing: 8) {
                                Text(tr("No reply came back. %@", "\(error)")).font(.text(13)).foregroundStyle(Tone.red).textSelection(.enabled)
                                Text(tr("Your message is saved. Check the model address in Settings, then try again."))
                                    .font(.text(13)).foregroundStyle(Tone.soft)
                                Button(tr("Try again")) { model.retry() }.buttonStyle(ChartButton())
                            }
                        }
                        Color.clear.frame(height: 1).id("end")
                    }
                    .frame(maxWidth: 640, alignment: .leading)
                    .padding(.horizontal, 44)
                    .padding(.vertical, 26)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .onChange(of: model.streaming) { proxy.scrollTo("end", anchor: .bottom) }
                .onChange(of: dialog.messages.count) { proxy.scrollTo("end", anchor: .bottom) }
                .onAppear { proxy.scrollTo("end", anchor: .bottom) }
            }
            Rule()
            footer
        }
        .background(Tone.paper)
        .onAppear { composing = true }
    }

    private var header: some View {
        HStack(spacing: 14) {
            Button { model.openDialogID = nil } label: {
                Label(tr("All dialogs"), systemImage: "chevron.left")
            }
            .buttonStyle(QuietButton())
            .disabled(model.busy)
            Text(tr(kind.title)).font(.display(20)).foregroundStyle(Tone.ink)
            Spacer()
            if !dialog.isClosed {
                // One dot per available exchange; filled ones are used.
                HStack(spacing: 4) {
                    ForEach(0..<model.settings.turnBudget, id: \.self) { index in
                        Circle().fill(index < dialog.userTurns ? Tone.ink : Tone.ink.opacity(0.18)).frame(width: 6, height: 6)
                    }
                }
                .accessibilityLabel(tr("%@ of %@ exchanges used", "\(dialog.userTurns)", "\(model.settings.turnBudget)"))
                Button(tr("Wrap up")) { model.wrapUp() }
                    .buttonStyle(ChartButton())
                    .disabled(model.busy)
            }
        }
        .padding(.leading, 44)
        .padding(.trailing, 24)
        .padding(.top, 40)
        .padding(.bottom, 12)
    }

    @ViewBuilder private var footer: some View {
        @Bindable var model = model
        if dialog.isClosed {
            HStack {
                Text(tr("Closed %@. The transcript stays as it is.", "\(dialog.closedAt?.dayAndTime ?? "")"))
                    .font(.text(13)).foregroundStyle(Tone.soft)
                Spacer()
                if let due = model.experimentReminders[dialog.id] {
                    Text(tr("In Reminders for %@", "\(due.dayAndTime)")).font(.text(13)).foregroundStyle(Tone.glass)
                } else if model.settings.remindersEnabled, model.reminderAccess == .authorized, dialog.messages.contains(where: { $0.role == .assistant }) {
                    Button(tr("Remind me tomorrow")) { model.remindExperiment(dialog) }
                        .buttonStyle(ChartButton())
                        .help(tr("Puts the closing message in Apple Reminders for tomorrow"))
                }
                Button(tr("Start a new dialog")) { model.openDialogID = nil }.buttonStyle(ChartButton(prominent: true))
            }
            .padding(.horizontal, 44)
            .padding(.vertical, 14)
        } else {
            HStack(alignment: .bottom, spacing: 10) {
                TextField(tr("Write to %@", "\(model.settings.companionName)"), text: $model.draft, axis: .vertical)
                    .textFieldStyle(.plain)
                    .font(.text(15))
                    .lineLimit(1...6)
                    .focused($composing)
                    .onSubmit { model.send() }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 9)
                    .background(Tone.shallows.opacity(0.45), in: RoundedRectangle(cornerRadius: 8))
                Button(tr("Send")) { model.send() }
                    .buttonStyle(ChartButton(prominent: true))
                    .disabled(model.busy || model.draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    .keyboardShortcut(.return, modifiers: .command)
            }
            .padding(.horizontal, 44)
            .padding(.vertical, 14)
        }
    }
}

struct MessageView: View {
    var message: DialogMessage
    var companion: String

    var body: some View {
        if message.role == .user {
            Text(message.text)
                .font(.text(15)).foregroundStyle(Tone.ink).lineSpacing(4)
                .textSelection(.enabled)
                .padding(.horizontal, 14).padding(.vertical, 10)
                .background(Tone.shallows.opacity(0.7), in: RoundedRectangle(cornerRadius: 10))
                .frame(maxWidth: 520, alignment: .trailing)
                .frame(maxWidth: .infinity, alignment: .trailing)
        } else {
            VStack(alignment: .leading, spacing: 5) {
                Text(companion).font(.display(14)).foregroundStyle(Tone.soft)
                Text(rich(message.text))
                    .font(.serif(16)).foregroundStyle(Tone.ink).lineSpacing(5)
                    .textSelection(.enabled)
                if !message.memoryOps.isEmpty {
                    // Every memory change is shown, so nothing is noted behind the person's back.
                    Label(noted, systemImage: "note.text").font(.text(12)).foregroundStyle(Tone.soft).padding(.top, 2)
                }
            }
        }
    }

    private var noted: String {
        let written = message.memoryOps.filter { $0.action == .write }.map(\.key)
        let deleted = message.memoryOps.filter { $0.action == .delete }.map(\.key)
        var parts: [String] = []
        if !written.isEmpty { parts.append(tr("updated notes: ") + Array(Set(written)).sorted().joined(separator: ", ")) }
        if !deleted.isEmpty { parts.append(tr("removed: ") + Array(Set(deleted)).sorted().joined(separator: ", ")) }
        return parts.joined(separator: "; ")
    }
}

struct StreamingView: View {
    var text: String
    var activity: String?
    var companion: String

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(companion).font(.display(14)).foregroundStyle(Tone.soft)
            if !text.isEmpty {
                Text(rich(text)).font(.serif(16)).foregroundStyle(Tone.ink).lineSpacing(5)
            }
            if text.isEmpty || activity != nil {
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text(activity ?? tr("thinking it over")).font(.text(13)).foregroundStyle(Tone.soft)
                }
            }
        }
    }
}
