import BuoyCore
import SwiftUI

struct TodayView: View {
    @Environment(AppModel.self) private var model

    private var greeting: String {
        let hour = Calendar.current.component(.hour, from: model.now)
        let part = hour < 5 ? tr("Still up") : hour < 12 ? tr("Good morning") : hour < 18 ? tr("Good afternoon") : tr("Good evening")
        return model.userName.isEmpty ? part : "\(part), \(model.userName)"
    }

    var body: some View {
        let plan = model.plan
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                SeaHeader(greeting: greeting)
                VStack(alignment: .leading, spacing: 26) {
                    if let bottle = model.bottleAshore {
                        BottleBanner(bottle: bottle)
                    }
                    VStack(alignment: .leading, spacing: 0) {
                        Heading(text: tr("Passage plan for today"), trailing: tr("%@ of %@ done", "\(plan.count { $0.done })", "\(plan.count)"))
                            .padding(.bottom, 10)
                        Rule()
                        ForEach(Array(plan.enumerated()), id: \.element.id) { index, item in
                            PlanRow(number: index + 1, item: item)
                            Rule()
                        }
                    }
                    if let line = lastWords {
                        VStack(alignment: .leading, spacing: 6) {
                            Heading(text: tr("Where you left off with %@", "\(model.settings.companionName)"))
                            Text(rich(line)).font(.serif(15)).foregroundStyle(Tone.ink).lineSpacing(4).lineLimit(4)
                        }
                    }
                }
                .frame(maxWidth: 700, alignment: .leading)
                .padding(.horizontal, 44)
                .padding(.top, 28)
                .padding(.bottom, 48)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(Tone.paper)
    }

    /// The companion's last message from the most recent dialog.
    private var lastWords: String? {
        model.dialogs.last { $0.userTurns > 0 }?.messages.last { $0.role == .assistant }?.text
    }
}

/// The one loud element: a strip of chart with the buoy on it. Soundings on
/// the water are the person's recent mood readings.
struct SeaHeader: View {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var greeting: String

    var body: some View {
        let moods = Insights.series("mood", in: model.records).suffix(12).map(\.value)
        let lit = model.plan.first { $0.id == "checkin" }?.done ?? false
        ZStack(alignment: .topLeading) {
            Canvas { context, size in
                context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(Tone.shallows))
                // Depth contours: two deeper tints with wandering edges.
                for (depth, color) in [(0.42, Tone.deeps.opacity(0.55)), (0.68, Tone.deeps)] {
                    var path = Path()
                    path.move(to: CGPoint(x: size.width, y: 0))
                    let steps = 48
                    for step in 0...steps {
                        let y = size.height * CGFloat(step) / CGFloat(steps)
                        let wobble = sin(Double(step) * 0.42 + depth * 9) * 26 + sin(Double(step) * 0.13 + depth * 4) * 34
                        path.addLine(to: CGPoint(x: size.width * depth + wobble + y * 0.5, y: y))
                    }
                    path.addLine(to: CGPoint(x: size.width, y: size.height))
                    path.closeSubpath()
                    context.fill(path, with: .color(color))
                }
                // Soundings.
                for (index, mood) in moods.enumerated() {
                    let fx = 0.42 + 0.36 * Double((index * 37) % 100) / 100
                    let fy = 0.16 + 0.70 * Double((index * 61 + 23) % 100) / 100
                    let text = Text(RecordTextNumber.short(mood)).font(.display(13)).foregroundStyle(Tone.ink.opacity(0.42))
                    context.draw(text, at: CGPoint(x: size.width * fx, y: size.height * fy))
                }
            }
            .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 4) {
                Text(model.now.longDay).font(.text(13)).foregroundStyle(Tone.soft)
                Text(greeting).font(.display(34)).foregroundStyle(Tone.ink)
                Spacer()
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text("\(model.streak)").font(.serif(40)).foregroundStyle(Tone.ink)
                    Text(plural(model.streak, "day on the water", "days on the water in a row"))
                        .font(.text(13)).foregroundStyle(Tone.soft)
                }
            }
            .padding(.leading, 44)
            .padding(.top, 44)
            .padding(.bottom, 18)

            TimelineView(.animation(minimumInterval: 1.0 / 30, paused: reduceMotion)) { timeline in
                let t = reduceMotion ? 0 : timeline.date.timeIntervalSinceReferenceDate
                BuoyMark(lit: lit)
                    .rotationEffect(.degrees(sin(t * 0.9) * 5), anchor: .bottom)
                    .offset(y: sin(t * 1.3) * 3)
            }
            .frame(width: 64, height: 96)
            .contentShape(Rectangle())
            .onTapGesture { model.tapBuoy() }
            .help(lit ? tr("Lamp lit: you checked in today") : tr("The lamp lights when you check in"))
            .accessibilityLabel(lit ? tr("Buoy, lamp lit") : tr("Buoy, lamp dark"))
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .trailing)
            .padding(.trailing, 110)
        }
        .frame(height: 210)
        .clipped()
    }
}

enum RecordTextNumber {
    static func short(_ n: Double) -> String { n == n.rounded() ? String(Int(n)) : String(format: "%.1f", n) }
}

/// A lit buoy as a chart would draw it: body, topmark, and a magenta flare
/// when the lamp is on.
struct BuoyMark: View {
    var lit: Bool

    var body: some View {
        Canvas { context, size in
            let cx = size.width / 2, base = size.height - 14
            // Waterline ripple.
            var ripple = Path()
            ripple.addEllipse(in: CGRect(x: cx - 26, y: base - 4, width: 52, height: 10))
            context.stroke(ripple, with: .color(Tone.ink.opacity(0.35)), lineWidth: 1)
            // Body: a truncated cone in buoy red with a yellow band.
            var hull = Path()
            hull.move(to: CGPoint(x: cx - 16, y: base))
            hull.addLine(to: CGPoint(x: cx - 8, y: base - 40))
            hull.addLine(to: CGPoint(x: cx + 8, y: base - 40))
            hull.addLine(to: CGPoint(x: cx + 16, y: base))
            hull.closeSubpath()
            context.fill(hull, with: .color(Tone.red))
            var band = Path()
            band.move(to: CGPoint(x: cx - 12.4, y: base - 18))
            band.addLine(to: CGPoint(x: cx - 10.4, y: base - 28))
            band.addLine(to: CGPoint(x: cx + 10.4, y: base - 28))
            band.addLine(to: CGPoint(x: cx + 12.4, y: base - 18))
            band.closeSubpath()
            context.fill(band, with: .color(Tone.lamp))
            // Mast and lamp.
            context.stroke(Path { $0.move(to: CGPoint(x: cx, y: base - 40)); $0.addLine(to: CGPoint(x: cx, y: base - 54)) }, with: .color(Tone.ink), lineWidth: 2)
            let lamp = CGRect(x: cx - 5, y: base - 64, width: 10, height: 10)
            context.fill(Path(ellipseIn: lamp), with: .color(lit ? Tone.lamp : Tone.ink.opacity(0.35)))
            if lit {
                // The chart symbol for a light: a magenta teardrop flare.
                var flare = Path()
                flare.move(to: CGPoint(x: cx + 6, y: base - 62))
                flare.addQuadCurve(to: CGPoint(x: cx + 30, y: base - 80), control: CGPoint(x: cx + 26, y: base - 62))
                flare.addQuadCurve(to: CGPoint(x: cx + 6, y: base - 62), control: CGPoint(x: cx + 12, y: base - 78))
                context.fill(flare, with: .color(Tone.magenta.opacity(0.85)))
            }
        }
    }
}

struct PlanRow: View {
    @Environment(AppModel.self) private var model
    var number: Int
    var item: PlanItem

    var body: some View {
        HStack(spacing: 14) {
            ZStack {
                Circle().strokeBorder(item.done ? Tone.glass : Tone.ink.opacity(0.35), lineWidth: 1.2)
                if item.done {
                    Image(systemName: "checkmark").font(.system(size: 10, weight: .bold)).foregroundStyle(Tone.glass)
                } else {
                    Text("\(number)").font(.medium(12)).foregroundStyle(Tone.ink)
                }
            }
            .frame(width: 24, height: 24)
            VStack(alignment: .leading, spacing: 2) {
                Text(item.title).font(.medium(15)).foregroundStyle(item.done ? Tone.soft : Tone.ink)
                Text(item.detail).font(.text(13)).foregroundStyle(Tone.soft).lineLimit(1)
            }
            Spacer()
            if !item.done {
                Text(tr("%@ min", "\(item.minutes)")).font(.text(12)).foregroundStyle(Tone.soft)
            }
            Button(item.done ? tr("Again") : tr("Start")) { model.perform(item.action) }
                .buttonStyle(ChartButton(prominent: !item.done && isNext))
        }
        .padding(.vertical, 11)
    }

    /// Only the first open item gets the filled button, so the eye has one place to go.
    private var isNext: Bool { model.plan.first { !$0.done }?.id == item.id }
}

struct BottleBanner: View {
    @Environment(AppModel.self) private var model
    var bottle: Bottle

    var body: some View {
        Button { model.sheet = .bottle(bottle) } label: {
            HStack(spacing: 12) {
                Text("🍾").font(.system(size: 26)).rotationEffect(.degrees(-28))
                VStack(alignment: .leading, spacing: 2) {
                    Text(bottle.kind == .empty ? tr("An empty bottle drifted in") : tr("A bottle washed ashore"))
                        .font(.display(18)).foregroundStyle(Tone.ink)
                    Text(bottle.kind == .empty ? tr("Room inside for a note to the you of next month") : tr("There is a note inside, in your handwriting"))
                        .font(.text(13)).foregroundStyle(Tone.soft)
                }
                Spacer()
                Text(tr("Open")).font(.medium(13)).foregroundStyle(Tone.magenta)
            }
            .padding(14)
            .background(Tone.shallows.opacity(0.55), in: RoundedRectangle(cornerRadius: 8))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
