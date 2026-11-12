import BuoyCore
import SwiftUI

/// A list of forms to start, followed by the history of their results.
struct LibraryView: View {
    @Environment(AppModel.self) private var model
    var title: String
    var lead: String
    var forms: [FormDefinition]
    var showsBreathing = false

    var body: some View {
        let ids = Set(forms.map(\.id))
        let history = model.records.filter { ids.contains($0.form) }.reversed().prefix(40)
        Page(title: title, lead: lead) {
            VStack(alignment: .leading, spacing: 0) {
                Rule()
                ForEach(forms) { form in
                    FormRow(form: form)
                    Rule()
                }
                if showsBreathing {
                    HStack(spacing: 14) {
                        Image(systemName: "lungs").foregroundStyle(Tone.magenta).frame(width: 24)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(tr("Slow breathing")).font(.medium(15)).foregroundStyle(Tone.ink)
                            Text(tr("Two minutes with a longer out-breath, for when the body is ahead of the mind")).font(.text(13)).foregroundStyle(Tone.soft)
                        }
                        Spacer()
                        Button(tr("Start")) { model.sheet = .breathing }.buttonStyle(ChartButton())
                    }
                    .padding(.vertical, 11)
                    Rule()
                }
            }

            if !history.isEmpty {
                VStack(alignment: .leading, spacing: 0) {
                    Heading(text: tr("History")).padding(.bottom, 10)
                    Rule()
                    ForEach(Array(history)) { record in
                        Button { model.sheet = .record(record) } label: {
                            HStack(alignment: .firstTextBaseline, spacing: 14) {
                                Text(record.at.shortDay).font(.text(13)).foregroundStyle(Tone.soft).frame(width: 60, alignment: .leading)
                                Text(tr(Catalog.form(record.form)?.title ?? record.form)).font(.medium(14)).foregroundStyle(Tone.ink).frame(width: 170, alignment: .leading)
                                Text(RecordText.brief(record)).font(.text(13)).foregroundStyle(Tone.soft).lineLimit(1)
                                Spacer(minLength: 0)
                            }
                            .padding(.vertical, 8)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        Rule()
                    }
                }
            }
        }
    }
}

struct FormRow: View {
    @Environment(AppModel.self) private var model
    var form: FormDefinition

    var body: some View {
        let last = Insights.latest(form.id, in: model.records)
        HStack(spacing: 14) {
            Image(systemName: form.symbol).foregroundStyle(Tone.magenta).frame(width: 24)
            VStack(alignment: .leading, spacing: 2) {
                Text(tr(form.title)).font(.medium(15)).foregroundStyle(Tone.ink)
                Text(tr(form.subtitle)).font(.text(13)).foregroundStyle(Tone.soft)
            }
            Spacer()
            Text(status(last)).font(.text(12)).foregroundStyle(Tone.soft)
            Button(form.id == "intake" && last != nil ? tr("Redo") : tr("Start")) {
                // Redoing the intake starts from the previous answers.
                let prefill = form.id == "intake" ? last.map { Record(id: IDs.make(model.now), form: $0.form, at: model.now, answers: $0.answers) } : nil
                model.sheet = .form(form, editing: prefill)
            }
            .buttonStyle(ChartButton())
        }
        .padding(.vertical, 11)
    }

    private func status(_ last: Record?) -> String {
        guard let last else { return tr("not yet taken") }
        let when = last.at.relativeDay(to: model.now)
        guard let cadence = form.cadenceDays, cadence > 1 else { return tr("last: %@", when) }
        let due = model.now.timeIntervalSince(last.at) >= Double(cadence) * 86_400
        return due ? tr("due, last %@", when) : tr("last: %@", when)
    }
}

// MARK: - Learn

struct LearnView: View {
    @Environment(AppModel.self) private var model
    @State private var expanded: String?

    var body: some View {
        Page(
            title: tr("Learn"),
            lead: tr("Ten habits of thought account for most of the pain that thinking adds to events. Knowing their names is half of catching them.")
        ) {
            HStack(spacing: 10) {
                Button(tr("Spot the distortion, 5 questions")) { model.startSpotQuiz() }.buttonStyle(ChartButton(prominent: true))
                Button(model.quizBusy ? tr("%@ is writing…", "\(model.settings.companionName)") : tr("Ask %@ for a fresh quiz", "\(model.settings.companionName)")) { model.requestGeneratedQuiz() }
                    .buttonStyle(ChartButton())
                    .disabled(model.quizBusy)
                if model.quizBusy { ProgressView().controlSize(.small) }
            }
            if let error = model.quizError {
                Text(tr("The quiz did not arrive. %@", "\(error)")).font(.text(13)).foregroundStyle(Tone.red)
            }

            VStack(alignment: .leading, spacing: 0) {
                Heading(text: tr("Field guide")).padding(.bottom, 10)
                Rule()
                ForEach(Distortions.all) { distortion in
                    DistortionRow(distortion: distortion, open: expanded == distortion.id) {
                        expanded = expanded == distortion.id ? nil : distortion.id
                    }
                    Rule()
                }
            }
        }
    }
}

struct DistortionRow: View {
    @Environment(AppModel.self) private var model
    var distortion: Distortion
    var open: Bool
    var toggle: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Button(action: toggle) {
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    Text(tr(distortion.name)).font(.medium(15)).foregroundStyle(Tone.ink).frame(width: 240, alignment: .leading)
                    Text(tr(distortion.definition)).font(.text(13)).foregroundStyle(Tone.soft).lineLimit(open ? nil : 1)
                        .multilineTextAlignment(.leading)
                    Spacer(minLength: 0)
                    Image(systemName: open ? "chevron.up" : "chevron.down").font(.system(size: 10)).foregroundStyle(Tone.soft)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            if open {
                VStack(alignment: .leading, spacing: 8) {
                    Text(tr(distortion.example)).font(.display(16)).foregroundStyle(Tone.ink)
                    Text(tr(distortion.antidote)).font(.text(14)).foregroundStyle(Tone.ink).lineSpacing(3)
                    Button(tr("Learn this with %@", "\(model.settings.companionName)")) { model.startDialog(.learn, seed: distortion.name) }
                        .buttonStyle(ChartButton())
                }
                .padding(.leading, 252)
            }
        }
        .padding(.vertical, 10)
    }
}

struct KnowledgeSheet: View {
    @Environment(AppModel.self) private var model
    var title: String
    var items: [KnowledgeItem]
    @State private var index = 0
    @State private var picked: [Int] = []
    @State private var outcome: (record: Record, caught: [Distortion])?

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(alignment: .firstTextBaseline) {
                Text(tr(title)).font(.display(24)).foregroundStyle(Tone.ink)
                Spacer()
                if outcome == nil { Text(tr("%@ of %@", "\(index + 1)", "\(items.count)")).font(.text(13)).foregroundStyle(Tone.soft) }
            }
            if let outcome {
                summary(outcome)
            } else {
                question(items[index])
            }
        }
        .padding(28)
        .frame(width: 600, height: 520, alignment: .topLeading)
    }

    @ViewBuilder private func question(_ item: KnowledgeItem) -> some View {
        let answered = picked.count > index
        Text(item.prompt).font(.serif(18)).foregroundStyle(Tone.ink).lineSpacing(4).fixedSize(horizontal: false, vertical: true)
        VStack(alignment: .leading, spacing: 8) {
            ForEach(item.options.indices, id: \.self) { option in
                Button {
                    if !answered { picked.append(option) }
                } label: {
                    HStack {
                        Text(item.options[option]).font(.text(14)).foregroundStyle(Tone.ink).multilineTextAlignment(.leading)
                        Spacer()
                        if answered, option == item.correctIndex {
                            Image(systemName: "checkmark").foregroundStyle(Tone.glass)
                        } else if answered, option == picked[index] {
                            Image(systemName: "xmark").foregroundStyle(Tone.red)
                        }
                    }
                    .padding(.horizontal, 12).padding(.vertical, 9)
                    .background(background(option, item: item, answered: answered), in: RoundedRectangle(cornerRadius: 6))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        if answered {
            Text((picked[index] == item.correctIndex ? tr("Yes. ") : tr("Not quite. ")) + item.explanation)
                .font(.text(14)).foregroundStyle(Tone.ink).lineSpacing(3).fixedSize(horizontal: false, vertical: true)
        }
        Spacer(minLength: 0)
        HStack {
            Button(tr("Close")) { model.sheet = nil }.buttonStyle(QuietButton()).keyboardShortcut(.cancelAction)
            Spacer()
            Button(index + 1 == items.count ? tr("Finish") : tr("Next")) {
                if index + 1 == items.count {
                    outcome = model.saveKnowledge(title: title, items: items, picked: picked)
                } else {
                    index += 1
                }
            }
            .buttonStyle(ChartButton(prominent: true))
            .disabled(!answered)
        }
    }

    private func background(_ option: Int, item: KnowledgeItem, answered: Bool) -> Color {
        guard answered else { return Tone.shallows.opacity(0.5) }
        if option == item.correctIndex { return Tone.glass.opacity(0.22) }
        if option == picked[index] { return Tone.red.opacity(0.16) }
        return Tone.shallows.opacity(0.25)
    }

    @ViewBuilder private func summary(_ outcome: (record: Record, caught: [Distortion])) -> some View {
        let correct = Int(outcome.record.score ?? 0)
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text("\(correct)").font(.serif(48)).foregroundStyle(Tone.ink)
            Text(tr("of %@ right", "\(items.count)")).font(.text(15)).foregroundStyle(Tone.soft)
        }
        let missed = zip(items, picked).filter { $0.correctIndex != $1 }.compactMap { Distortions.byID($0.0.topic).map { tr($0.name) } }
        if !missed.isEmpty {
            Text(tr("Worth another look: %@. They will come up more often in the next rounds.", "\(Array(Set(missed)).sorted().joined(separator: ", "))"))
                .font(.text(14)).foregroundStyle(Tone.ink).lineSpacing(3)
        } else {
            Text(tr("A clean round. Next step: catch one of these in your own thinking today and write it down."))
                .font(.text(14)).foregroundStyle(Tone.ink).lineSpacing(3)
        }
        CaughtView(caught: outcome.caught)
        Spacer(minLength: 0)
        HStack {
            Spacer()
            Button(tr("Done")) { model.sheet = nil }.buttonStyle(ChartButton(prominent: true)).keyboardShortcut(.defaultAction)
        }
    }
}

// MARK: - Breathing

struct BreathingSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var started = Date()

    /// Four seconds in, six out.
    private let inhale = 4.0, exhale = 6.0, total = 120.0

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30)) { timeline in
            let elapsed = min(timeline.date.timeIntervalSince(started), total)
            let phase = elapsed.truncatingRemainder(dividingBy: inhale + exhale)
            let breathingIn = phase < inhale
            let fraction = breathingIn ? phase / inhale : 1 - (phase - inhale) / exhale
            let done = elapsed >= total
            VStack(spacing: 22) {
                Text(done ? tr("Done") : (breathingIn ? tr("Breathe in") : tr("Breathe out"))).font(.display(26)).foregroundStyle(Tone.ink)
                ZStack {
                    Circle().strokeBorder(Tone.rule, lineWidth: 1).frame(width: 220, height: 220)
                    Circle().fill(Tone.deeps)
                        .frame(width: reduceMotion ? 160 : 90 + 130 * fraction, height: reduceMotion ? 160 : 90 + 130 * fraction)
                    if reduceMotion, !done {
                        Text("\(Int((breathingIn ? inhale - phase : inhale + exhale - phase).rounded(.up)))").font(.serif(36)).foregroundStyle(Tone.ink)
                    }
                }
                .frame(height: 230)
                Text(done ? tr("Twelve slow breaths. Notice what changed, if anything.") : tr("%@ seconds left", "\(Int(total - elapsed))"))
                    .font(.text(13)).foregroundStyle(Tone.soft)
                Button(done ? tr("Log it") : tr("Stop")) {
                    let cycles = Int(elapsed / (inhale + exhale))
                    if cycles > 0 { model.logBreathing(cycles: cycles) }
                    model.sheet = nil
                }
                .buttonStyle(ChartButton(prominent: done))
            }
            .padding(32)
            .frame(width: 420, height: 460)
        }
    }
}

// MARK: - Urgent help

struct CrisisSheet: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(tr("Urgent help")).font(.display(26)).foregroundStyle(Tone.ink)
            Text(model.settings.crisisTextShown).font(.text(15)).foregroundStyle(Tone.ink).lineSpacing(5).textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
            Text(tr("Buoy and %@ are practice tools. They cannot call anyone or check on you.", "\(model.settings.companionName)"))
                .font(.text(13)).foregroundStyle(Tone.soft)
            HStack {
                Button(tr("Edit this text")) {
                    model.sheet = nil
                    model.screen = .settings
                }
                .buttonStyle(QuietButton())
                Spacer()
                Button(tr("Close")) { model.sheet = nil }.buttonStyle(ChartButton(prominent: true)).keyboardShortcut(.cancelAction)
            }
        }
        .padding(28)
        .frame(width: 520)
    }
}
