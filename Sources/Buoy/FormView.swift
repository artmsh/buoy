import BuoyCore
import SwiftUI

// One renderer for every quiz and worksheet in the catalog.

struct FormSheet: View {
    @Environment(AppModel.self) private var model
    var form: FormDefinition
    var editing: Record?
    @State private var answers: [String: Answer]

    init(form: FormDefinition, editing: Record?) {
        self.form = form
        self.editing = editing
        // Seeded here, not in onAppear: child fields read it on their first pass.
        _answers = State(initialValue: editing?.answers ?? [:])
    }

    var body: some View {
        let missing = form.missing(answers)
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(tr(form.title)).font(.display(26)).foregroundStyle(Tone.ink)
                        if !form.intro.isEmpty {
                            Text(tr(form.intro)).font(.text(14)).foregroundStyle(Tone.soft).lineSpacing(3)
                        }
                    }
                    ForEach(form.fields) { field in
                        FieldView(field: field, value: binding(field.id))
                    }
                }
                .padding(28)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            Rule()
            HStack {
                Button(tr("Cancel")) { model.sheet = nil }.buttonStyle(QuietButton()).keyboardShortcut(.cancelAction)
                Spacer()
                if !missing.isEmpty {
                    Text(missing.count == 1 ? tr("Still needed: %@", tr(missing[0].label)) : tr("%@ answers to go", "\(missing.count)"))
                        .font(.text(12)).foregroundStyle(Tone.soft).lineLimit(1)
                }
                Button(editing == nil ? tr("Save") : tr("Save changes")) { model.save(form, answers: answers, editing: editing) }
                    .buttonStyle(ChartButton(prominent: true))
                    .disabled(!missing.isEmpty)
            }
            .padding(.horizontal, 28)
            .padding(.vertical, 14)
        }
        .frame(width: 660, height: 680)
    }

    private func binding(_ id: String) -> Binding<Answer?> {
        Binding(get: { answers[id] }, set: { answers[id] = $0 })
    }
}

struct FieldView: View {
    var field: Field
    @Binding var value: Answer?
    var compact = false

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(tr(field.label)).font(compact ? .text(13) : .medium(14)).foregroundStyle(compact ? Tone.soft : Tone.ink)
                    .fixedSize(horizontal: false, vertical: true)
                if field.optional, !compact { Text(tr("optional")).font(.text(12)).foregroundStyle(Tone.soft) }
            }
            if !field.help.isEmpty {
                Text(tr(field.help)).font(.text(12)).foregroundStyle(Tone.soft)
            }
            control
        }
    }

    @ViewBuilder private var control: some View {
        switch field.kind {
        case .scale(let options):
            Flow(spacing: 6) {
                ForEach(options, id: \.self) { option in
                    Chip(label: tr(option.label), selected: value?.number == option.value) { value = .number(option.value) }
                }
            }
        case .slider(let min, let max, let step, let low, let high):
            SliderField(value: $value, min: min, max: max, step: step, low: low, high: high)
        case .text(let multiline, let placeholder):
            let text = Binding(get: { value?.text ?? "" }, set: { value = .text($0) })
            TextField(tr(placeholder), text: text, axis: multiline ? .vertical : .horizontal)
                .textFieldStyle(.plain)
                .font(.text(14))
                .foregroundStyle(Tone.ink)
                .lineLimit(multiline ? 2...8 : 1...1)
                .padding(.horizontal, 10).padding(.vertical, 7)
                .background(Tone.shallows.opacity(0.45), in: RoundedRectangle(cornerRadius: 6))
        case .tags(let options, let allowCustom):
            TagsField(value: $value, options: options, allowCustom: allowCustom)
        case .rows(let fields, let noun):
            RowsField(value: $value, fields: fields, noun: noun)
        }
    }
}

struct SliderField: View {
    @Binding var value: Answer?
    var min: Double, max: Double, step: Double
    var low: String, high: String

    var body: some View {
        let number = Binding(get: { value?.number ?? (min + max) / 2 }, set: { value = .number($0) })
        HStack(spacing: 10) {
            Text(tr(low)).font(.text(12)).foregroundStyle(Tone.soft)
            Slider(value: number, in: min...max, step: step)
                .tint(Tone.magenta)
                .opacity(value == nil ? 0.45 : 1)
                .frame(maxWidth: 300)
            Text(tr(high)).font(.text(12)).foregroundStyle(Tone.soft)
            // An untouched slider has no value; the dash says so.
            Text(value?.number.map(RecordTextNumber.short) ?? "–")
                .font(.strong(15)).foregroundStyle(Tone.ink).frame(width: 38, alignment: .trailing)
                .monospacedDigit()
        }
    }
}

struct TagsField: View {
    @Binding var value: Answer?
    var options: [String]
    var allowCustom: Bool
    @State private var custom = ""

    var body: some View {
        let selected = value?.choices ?? []
        VStack(alignment: .leading, spacing: 8) {
            Flow(spacing: 6) {
                ForEach(options + selected.filter { !options.contains($0) }, id: \.self) { option in
                    Chip(label: tr(option), selected: selected.contains(option)) { toggle(option) }
                }
            }
            if allowCustom {
                TextField(tr("Add your own, then press Return"), text: $custom)
                    .textFieldStyle(.plain).font(.text(13)).frame(maxWidth: 260)
                    .padding(.horizontal, 10).padding(.vertical, 5)
                    .background(Tone.shallows.opacity(0.3), in: RoundedRectangle(cornerRadius: 6))
                    .onSubmit {
                        let tag = custom.trimmingCharacters(in: .whitespaces).lowercased()
                        if !tag.isEmpty, !selected.contains(tag) { toggle(tag) }
                        custom = ""
                    }
            }
        }
    }

    private func toggle(_ option: String) {
        var selected = value?.choices ?? []
        if let index = selected.firstIndex(of: option) { selected.remove(at: index) } else { selected.append(option) }
        value = .choices(selected)
    }
}

struct RowsField: View {
    @Binding var value: Answer?
    var fields: [Field]
    var noun: String

    var body: some View {
        let rows = value?.rows ?? []
        VStack(alignment: .leading, spacing: 10) {
            ForEach(rows.indices, id: \.self) { index in
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text("\(tr(noun).prefix(1).uppercased() + tr(noun).dropFirst()) \(index + 1)").font(.strong(12)).foregroundStyle(Tone.soft)
                        Spacer()
                        if rows.count > 1 {
                            Button(tr("Remove")) { remove(index) }.buttonStyle(QuietButton())
                        }
                    }
                    ForEach(fields) { field in
                        FieldView(field: field, value: cell(index, field.id), compact: true)
                    }
                }
                .padding(12)
                .overlay(alignment: .leading) { Rectangle().fill(Tone.deeps).frame(width: 2) }
                .background(Tone.shallows.opacity(0.18))
            }
            Button(tr(["Add another", noun].joined(separator: " "))) { value = .rows(rows + [[:]]) }.buttonStyle(ChartButton())
        }
        .onAppear {
            // Read the live value: `rows` above may predate the form's state.
            if (value?.rows ?? []).isEmpty { value = .rows([[:]]) }
        }
    }

    private func cell(_ index: Int, _ id: String) -> Binding<Answer?> {
        Binding(
            get: {
                let rows = value?.rows ?? []
                return rows.indices.contains(index) ? rows[index][id] : nil
            },
            set: { new in
                var rows = value?.rows ?? []
                guard rows.indices.contains(index) else { return }
                rows[index][id] = new
                value = .rows(rows)
            })
    }

    private func remove(_ index: Int) {
        var rows = value?.rows ?? []
        rows.remove(at: index)
        value = .rows(rows)
    }
}

// MARK: - After saving

struct ResultSheet: View {
    @Environment(AppModel.self) private var model
    var record: Record
    var caught: [Distortion]

    private var form: FormDefinition? { Catalog.form(record.form) }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text(form?.category == .worksheet ? tr("Saved") : tr("Recorded")).font(.display(26)).foregroundStyle(Tone.ink)

            if let form, let scoring = form.scoring, let score = record.score {
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Text(RecordTextNumber.short(score)).font(.serif(48)).foregroundStyle(Tone.ink)
                    Text(tr("of %@, %@", RecordTextNumber.short(scoring.maxScore), tr(record.band ?? ""))).font(.text(15)).foregroundStyle(Tone.soft)
                }
                if let note = scoring.bands.first(where: { $0.label == record.band })?.note {
                    Text(tr(note)).font(.text(14)).foregroundStyle(Tone.ink).lineSpacing(3)
                }
                if let change = change(scoring) {
                    Text(change).font(.text(13)).foregroundStyle(Tone.soft)
                }
                Text(tr("A screening score is a snapshot for tracking, not a diagnosis.")).font(.text(12)).foregroundStyle(Tone.soft)
            } else if record.form == "checkin" {
                Text(RecordText.brief(record)).font(.text(15)).foregroundStyle(Tone.ink)
            } else if let shift = beliefShift {
                Text(tr("Belief in the thoughts you answered went from %@% to %@%.", "\(shift.0)", "\(shift.1)")).font(.text(15)).foregroundStyle(Tone.ink)
            } else {
                Text(tr("It is on the record. The value is in having written it.")).font(.text(15)).foregroundStyle(Tone.ink)
            }

            if record.form == "phq9", (record.answers["q9"]?.number ?? 0) > 0 {
                VStack(alignment: .leading, spacing: 8) {
                    Text(tr("You marked thoughts of being better off dead or of hurting yourself. That deserves more than an app."))
                        .font(.medium(14)).foregroundStyle(Tone.ink)
                    Button(tr("Open urgent help")) { model.sheet = .crisis }.buttonStyle(ChartButton(prominent: true))
                }
                .padding(14)
                .frame(maxWidth: .infinity, alignment: .leading)
                .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Tone.red))
            }

            CaughtView(caught: caught)
            Spacer(minLength: 0)
            HStack {
                Button(tr("Done")) { model.sheet = nil }.buttonStyle(QuietButton()).keyboardShortcut(.cancelAction)
                Spacer()
                if record.form != "intake" {
                    Button(tr("Talk it through with %@", "\(model.settings.companionName)")) { model.startDialog(.debrief, seed: record.id) }
                        .buttonStyle(ChartButton(prominent: true))
                } else {
                    Button(tr("Say hello to %@", "\(model.settings.companionName)")) { model.startDialog(.free) }.buttonStyle(ChartButton(prominent: true))
                }
            }
        }
        .padding(28)
        .frame(width: 520)
        .frame(minHeight: 320)
    }

    private func change(_ scoring: Scoring) -> String? {
        let earlier = model.records.filter { $0.form == record.form && $0.at < record.at }
        guard let previous = earlier.last, let before = previous.score, let now = record.score else { return tr("First reading. The next one starts a trend.") }
        let delta = now - before
        if delta == 0 { return tr("Same as %@.", "\(previous.at.relativeDay(to: record.at))") }
        let better = (delta > 0) == scoring.higherIsBetter
        let (by, since) = (RecordTextNumber.short(abs(delta)), previous.at.relativeDay(to: record.at))
        // Four whole sentences, because the parts do not recombine in Ukrainian.
        switch (delta > 0, better) {
        case (true, true): return tr("Up %@ from %@, which is the direction you want.", by, since)
        case (true, false): return tr("Up %@ from %@, which is the harder direction.", by, since)
        case (false, true): return tr("Down %@ from %@, which is the direction you want.", by, since)
        case (false, false): return tr("Down %@ from %@, which is the harder direction.", by, since)
        }
    }

    private var beliefShift: (Int, Int)? {
        guard record.form == "thought-record", let shift = Insights.beliefShift(in: [record]) else { return nil }
        return (Int(shift.before), Int(shift.after))
    }
}

/// Announces creatures sighted for the first time.
struct CaughtView: View {
    var caught: [Distortion]

    var body: some View {
        if !caught.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                Text(caught.count == 1 ? tr("New in your bestiary") : tr("New in your bestiary: %@ creatures", "\(caught.count)"))
                    .font(.strong(13)).foregroundStyle(Tone.ink)
                ForEach(caught) { distortion in
                    HStack(spacing: 10) {
                        Text(distortion.emoji).font(.system(size: 26))
                        VStack(alignment: .leading, spacing: 1) {
                            Text(tr(distortion.creature)).font(.display(17)).foregroundStyle(Tone.ink)
                            Text(tr(distortion.name)).font(.text(12)).foregroundStyle(Tone.soft)
                        }
                    }
                }
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Tone.lamp.opacity(0.16), in: RoundedRectangle(cornerRadius: 8))
        }
    }
}

struct RecordSheet: View {
    @Environment(AppModel.self) private var model
    var record: Record
    @State private var confirmingDelete = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ScrollView {
                Text(RecordText.full(record))
                    .font(.text(14)).foregroundStyle(Tone.ink).lineSpacing(4)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(28)
            }
            Rule()
            HStack {
                Button(tr("Delete")) { confirmingDelete = true }.buttonStyle(QuietButton())
                    .confirmationDialog(tr("Delete this result?"), isPresented: $confirmingDelete) {
                        Button(tr("Delete"), role: .destructive) {
                            model.deleteRecord(record)
                            model.sheet = nil
                        }
                    }
                Spacer()
                if let form = Catalog.form(record.form), form.category == .worksheet {
                    Button(tr("Edit")) { model.sheet = .form(form, editing: record) }.buttonStyle(ChartButton())
                }
                if record.form != "intake" {
                    Button(tr("Talk it through")) { model.startDialog(.debrief, seed: record.id) }.buttonStyle(ChartButton())
                }
                Button(tr("Close")) { model.sheet = nil }.buttonStyle(ChartButton(prominent: true)).keyboardShortcut(.cancelAction)
            }
            .padding(.horizontal, 28)
            .padding(.vertical, 14)
        }
        .frame(width: 600, height: 520)
    }
}
