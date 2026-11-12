import BuoyCore
import Charts
import SwiftUI

/// Series colours for charts, separate from the UI tokens. Checked with the
/// dataviz palette validator against both chart surfaces (lightness band,
/// chroma, colour-blind separation, contrast); identity is never colour alone
/// because every multi-series chart also carries a legend and end labels.
enum Series {
    static let mood = Tone.dynamic(0x008F78, 0x1BA387)
    static let energy = Tone.dynamic(0xB87C00, 0xBA860C)
    static let tension = Tone.dynamic(0xA3306F, 0xD45F9F)
}

struct InsightsView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let records = model.records
        Page(title: tr("Insights"), lead: tr("Trends, not verdicts. Every reading behind these charts is listed under Check-ins."), width: 780) {
            if records.isEmpty {
                Text(tr("Nothing to chart yet. A week of check-ins is enough to see the first line.")).font(.text(14)).foregroundStyle(Tone.soft)
            } else {
                MoodChart(records: records, now: model.now)
                ScaleCharts(records: records)
                HStack(alignment: .top, spacing: 36) {
                    DistortionChart(records: records)
                    BeliefShiftView(records: records)
                }
                ActivityStrip(days: Insights.activeDays(records: records, dialogs: model.dialogs), now: model.now)
            }
        }
    }
}

// MARK: - Daily check-ins

struct MoodChart: View {
    var records: [Record]
    var now: Date
    @State private var selected: Date?

    struct Point: Identifiable {
        var series: String
        var date: Date
        var value: Double
        var id: String { "\(series)-\(date.timeIntervalSince1970)" }
    }

    // Series are keyed in English and translated where they are drawn.
    private static let order = ["Mood", "Energy", "Tension"]
    private static let fields = ["Mood": "mood", "Energy": "energy", "Tension": "anxiety"]

    private var points: [Point] {
        let since = now.addingTimeInterval(-30 * 86_400)
        return Self.order.flatMap { series in
            Insights.series(Self.fields[series]!, in: records)
                .filter { $0.date >= since }
                .map { Point(series: series, date: Calendar.current.startOfDay(for: $0.date), value: $0.value) }
        }
    }

    var body: some View {
        let points = points
        VStack(alignment: .leading, spacing: 10) {
            Heading(text: tr("Daily check-ins, last 30 days"), trailing: tr("0 to 10"))
            if points.count { $0.series == "Mood" } < 2 {
                Text(tr("Two check-ins make a line. Come back tomorrow.")).font(.text(13)).foregroundStyle(Tone.soft)
            } else {
                Chart {
                    ForEach(points) { point in
                        LineMark(x: .value("Day", point.date), y: .value("Rating", point.value))
                            .foregroundStyle(by: .value("Measure", tr(point.series)))
                            .lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
                            .interpolationMethod(.monotone)
                    }
                    // End labels, so identity does not rest on colour.
                    ForEach(Self.order, id: \.self) { series in
                        if let last = points.last(where: { $0.series == series }) {
                            PointMark(x: .value("Day", last.date), y: .value("Rating", last.value))
                                .foregroundStyle(by: .value("Measure", tr(series)))
                                .symbolSize(50)
                                .annotation(position: .trailing, spacing: 6) {
                                    Text(tr(series)).font(.text(11)).foregroundStyle(Tone.soft)
                                }
                        }
                    }
                    if let selected, let day = nearestDay(to: selected, in: points) {
                        RuleMark(x: .value("Day", day))
                            .foregroundStyle(Tone.ink.opacity(0.35))
                            .lineStyle(StrokeStyle(lineWidth: 1))
                            .annotation(position: .top, overflowResolution: .init(x: .fit(to: .chart), y: .disabled)) {
                                tooltip(day, points)
                            }
                    }
                }
                .chartForegroundStyleScale(domain: Self.order.map { tr($0) }, range: [Series.mood, Series.energy, Series.tension])
                .chartYScale(domain: 0...10)
                .chartYAxis {
                    AxisMarks(position: .leading, values: [0, 5, 10]) { _ in
                        AxisGridLine().foregroundStyle(Tone.rule)
                        AxisValueLabel().font(.text(11)).foregroundStyle(Tone.soft)
                    }
                }
                .chartXAxis {
                    AxisMarks(values: .stride(by: .day, count: 7)) { _ in
                        AxisValueLabel(format: .dateTime.day().month(.abbreviated).locale(L10n.locale)).font(.text(11)).foregroundStyle(Tone.soft)
                    }
                }
                .chartXScale(range: .plotDimension(endPadding: 56))
                .chartLegend(position: .top, alignment: .leading)
                .chartXSelection(value: $selected)
                .frame(height: 200)
            }
        }
    }

    private func nearestDay(to date: Date, in points: [Point]) -> Date? {
        points.map(\.date).min { abs($0.timeIntervalSince(date)) < abs($1.timeIntervalSince(date)) }
    }

    private func tooltip(_ day: Date, _ points: [Point]) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(day.shortDay).font(.strong(11)).foregroundStyle(Tone.ink)
            ForEach(Self.order, id: \.self) { series in
                if let point = points.first(where: { $0.series == series && $0.date == day }) {
                    Text("\(tr(series)) \(RecordTextNumber.short(point.value))").font(.text(11)).foregroundStyle(Tone.ink)
                }
            }
        }
        .padding(.horizontal, 8).padding(.vertical, 5)
        .background(Tone.paper, in: RoundedRectangle(cornerRadius: 5))
        .overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(Tone.rule))
    }
}

// MARK: - Scales as small multiples

struct ScaleCharts: View {
    var records: [Record]

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Heading(text: tr("Scales"))
            HStack(alignment: .top, spacing: 24) {
                ForEach(Catalog.scales) { form in
                    ScaleChart(form: form, scores: Insights.scores(form.id, in: records))
                }
            }
        }
    }
}

struct ScaleChart: View {
    var form: FormDefinition
    var scores: [(date: Date, value: Double)]

    var body: some View {
        let scoring = form.scoring!
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(tr(form.title)).font(.medium(13)).foregroundStyle(Tone.ink)
                if let last = scores.last {
                    Text(tr("%@ of %@", RecordTextNumber.short(last.value), RecordTextNumber.short(scoring.maxScore))).font(.text(12)).foregroundStyle(Tone.soft)
                }
            }
            Text(scoring.higherIsBetter ? tr("higher is better") : tr("lower is better")).font(.text(11)).foregroundStyle(Tone.soft)
            if scores.isEmpty {
                Text(tr("Not taken yet")).font(.text(12)).foregroundStyle(Tone.soft).frame(height: 130, alignment: .top)
            } else {
                Chart {
                    // Band edges as quiet reference lines.
                    ForEach(scoring.bands.dropLast(), id: \.self) { band in
                        RuleMark(y: .value("Band", band.upTo + 0.5 * scoring.multiplier))
                            .foregroundStyle(Tone.rule)
                            .lineStyle(StrokeStyle(lineWidth: 1, dash: [2, 3]))
                    }
                    ForEach(Array(scores.enumerated()), id: \.offset) { _, score in
                        LineMark(x: .value("Day", score.date), y: .value("Score", score.value))
                            .foregroundStyle(Tone.ink)
                            .lineStyle(StrokeStyle(lineWidth: 2))
                        PointMark(x: .value("Day", score.date), y: .value("Score", score.value))
                            .foregroundStyle(Tone.ink)
                            .symbolSize(60)
                            .annotation(position: .top, spacing: 3) {
                                Text(RecordTextNumber.short(score.value)).font(.text(10)).foregroundStyle(Tone.soft)
                            }
                    }
                }
                .chartYScale(domain: 0...scoring.maxScore)
                .chartYAxis {
                    AxisMarks(position: .leading, values: [0, scoring.maxScore]) { _ in
                        AxisValueLabel().font(.text(10)).foregroundStyle(Tone.soft)
                    }
                }
                .chartXAxis {
                    AxisMarks(values: .automatic(desiredCount: 3)) { _ in
                        AxisValueLabel(format: .dateTime.day().month(.abbreviated).locale(L10n.locale)).font(.text(10)).foregroundStyle(Tone.soft)
                    }
                }
                .chartXScale(range: .plotDimension(padding: 10))
                .frame(height: 130)
                if let band = scores.last.flatMap({ last in scoring.bands.first { last.value <= $0.upTo } }) {
                    Text(tr("Latest: %@", tr(band.label))).font(.text(12)).foregroundStyle(Tone.soft)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

// MARK: - Distortions

struct DistortionChart: View {
    var records: [Record]

    var body: some View {
        let counts = Insights.thoughtDistortionCounts(in: records).prefix(6)
        VStack(alignment: .leading, spacing: 10) {
            Heading(text: tr("Distortions you name most"))
            if counts.isEmpty {
                Text(tr("Tag distortions in a thought record and your usual suspects will line up here."))
                    .font(.text(13)).foregroundStyle(Tone.soft)
            } else {
                // Hand-laid rows: long category names need their own column.
                let most = Double(counts.map(\.count).max() ?? 1)
                Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 9) {
                    ForEach(Array(counts), id: \.distortion.id) { item in
                        GridRow {
                            Text(tr(item.distortion.name)).font(.text(13)).foregroundStyle(Tone.ink).lineLimit(1)
                            GeometryReader { geometry in
                                RoundedRectangle(cornerRadius: 4)
                                    .fill(Series.mood)
                                    .frame(width: max(8, geometry.size.width * Double(item.count) / most), height: 10)
                                    .frame(maxHeight: .infinity, alignment: .center)
                            }
                            .frame(height: 16)
                            Text("\(item.count)").font(.text(12)).foregroundStyle(Tone.soft).monospacedDigit()
                        }
                        .help(tr("%@: named %@ %@", tr(item.distortion.name), "\(item.count)", plural(item.count, "time", "times")))
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Two numbers do not need a chart.
struct BeliefShiftView: View {
    var records: [Record]

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Heading(text: tr("Belief in automatic thoughts"))
            if let shift = Insights.beliefShift(in: records) {
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Text("\(Int(shift.before))%").font(.serif(34)).foregroundStyle(Tone.soft)
                    Image(systemName: "arrow.right").foregroundStyle(Tone.soft)
                    Text("\(Int(shift.after))%").font(.serif(34)).foregroundStyle(Tone.ink)
                }
                Text(tr("Average before and after writing a rational response, across %@ %@.", "\(shift.count)", plural(shift.count, "thought", "thoughts")))
                    .font(.text(13)).foregroundStyle(Tone.soft).lineSpacing(3).fixedSize(horizontal: false, vertical: true)
            } else {
                Text(tr("Rate your belief before and after answering a thought, and the average shift shows up here."))
                    .font(.text(13)).foregroundStyle(Tone.soft).fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(width: 250, alignment: .leading)
    }
}

// MARK: - Practice days

struct ActivityStrip: View {
    var days: Set<Date>
    var now: Date
    private let weeks = 16

    var body: some View {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: now)
        // Columns are weeks, oldest first; rows are weekdays in the user's order.
        let weekStart = calendar.dateInterval(of: .weekOfYear, for: today)?.start ?? today
        let first = calendar.date(byAdding: .weekOfYear, value: -(weeks - 1), to: weekStart)!
        VStack(alignment: .leading, spacing: 10) {
            Heading(text: tr("Practice days, last %@ weeks", "\(weeks)"), trailing: "\(days.count { $0 >= first }) " + plural(days.count { $0 >= first }, "day", "days"))
            HStack(spacing: 2) {
                ForEach(0..<weeks, id: \.self) { week in
                    VStack(spacing: 2) {
                        ForEach(0..<7, id: \.self) { weekday in
                            let day = calendar.date(byAdding: .day, value: week * 7 + weekday, to: first)!
                            RoundedRectangle(cornerRadius: 2)
                                .fill(day > today ? Color.clear : (days.contains(day) ? Series.mood : Tone.ink.opacity(0.08)))
                                .frame(width: 14, height: 14)
                                .help(day > today ? "" : "\(day.shortDay): " + (days.contains(day) ? tr("practised") : tr("no practice")))
                        }
                    }
                }
            }
            .accessibilityElement()
            .accessibilityLabel(tr("%@ practice days in the last %@ weeks", "\(days.count { $0 >= first })", "\(weeks)"))
        }
    }
}
