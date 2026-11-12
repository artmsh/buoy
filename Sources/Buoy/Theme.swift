import AppKit
import BuoyCore
import SwiftUI

/// Visual language borrowed from nautical charts: pale chart paper, tinted
/// shallows, dark ink, and chart magenta for anything you can act on (on real
/// charts magenta marks lights and navigation aids).
enum Tone {
    static func dynamic(_ light: UInt32, _ dark: UInt32) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            let hex = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? dark : light
            return NSColor(
                srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
                blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
        })
    }

    static let paper = dynamic(0xF1F5F2, 0x0F1E27)
    static let panel = dynamic(0xE4EDEB, 0x0B171E)
    static let shallows = dynamic(0xCFE4E6, 0x17333F)
    static let deeps = dynamic(0xB4D5DA, 0x1D4353)
    static let ink = dynamic(0x16323F, 0xDDE8EA)
    static let soft = dynamic(0x51697A, 0x93AAB3)
    static let magenta = dynamic(0xA3306F, 0xE585BD)
    static let lamp = dynamic(0xD9A021, 0xF2C24E)
    static let red = dynamic(0xC2452E, 0xE2644D)
    static let glass = dynamic(0x2F8573, 0x6CC4AF)
    static let rule = ink.opacity(0.14)
}

extension Font {
    /// Italic serif, the way charts letter water features.
    static func display(_ size: CGFloat) -> Font { .custom("IowanOldStyle-Italic", size: size) }
    static func serif(_ size: CGFloat) -> Font { .custom("IowanOldStyle-Roman", size: size) }
    static func text(_ size: CGFloat = 14) -> Font { .custom("AvenirNext-Regular", size: size) }
    static func medium(_ size: CGFloat = 14) -> Font { .custom("AvenirNext-Medium", size: size) }
    static func strong(_ size: CGFloat = 14) -> Font { .custom("AvenirNext-DemiBold", size: size) }
}

struct ChartButton: ButtonStyle {
    var prominent = false
    @Environment(\.isEnabled) private var enabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.medium(13))
            .padding(.horizontal, 14)
            .padding(.vertical, 7)
            .foregroundStyle(prominent ? Tone.paper : Tone.magenta)
            .background(prominent ? Tone.magenta : Color.clear, in: RoundedRectangle(cornerRadius: 6))
            .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Tone.magenta.opacity(prominent ? 0 : 0.55)))
            .opacity(enabled ? (configuration.isPressed ? 0.7 : 1) : 0.4)
            .contentShape(Rectangle())
    }
}

struct QuietButton: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.medium(13))
            .foregroundStyle(Tone.soft)
            .opacity(configuration.isPressed ? 0.6 : 1)
            .contentShape(Rectangle())
    }
}

struct Rule: View {
    var body: some View { Rectangle().fill(Tone.rule).frame(height: 1) }
}

/// Standard page: italic title, optional lead, scrolling left-aligned column.
struct Page<Content: View>: View {
    var title: String
    var lead: String = ""
    var width: CGFloat = 700
    @ViewBuilder var content: Content

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(title).font(.display(32)).foregroundStyle(Tone.ink)
                    if !lead.isEmpty {
                        Text(lead).font(.text(14)).foregroundStyle(Tone.soft).lineSpacing(3)
                    }
                }
                content
            }
            .frame(maxWidth: width, alignment: .leading)
            .padding(.horizontal, 44)
            .padding(.top, 40)
            .padding(.bottom, 48)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(Tone.paper)
    }
}

struct Heading: View {
    var text: String
    var trailing: String = ""
    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(text).font(.strong(13)).foregroundStyle(Tone.ink)
            Spacer()
            if !trailing.isEmpty { Text(trailing).font(.text(12)).foregroundStyle(Tone.soft) }
        }
    }
}

/// Wrapping row of chips.
struct Flow: Layout {
    var spacing: CGFloat = 6

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        arrange(width: proposal.width ?? .infinity, subviews: subviews).size
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let placed = arrange(width: bounds.width, subviews: subviews)
        for (subview, point) in zip(subviews, placed.points) {
            subview.place(at: CGPoint(x: bounds.minX + point.x, y: bounds.minY + point.y), proposal: .unspecified)
        }
    }

    private func arrange(width: CGFloat, subviews: Subviews) -> (size: CGSize, points: [CGPoint]) {
        var points: [CGPoint] = []
        var x: CGFloat = 0, y: CGFloat = 0, rowHeight: CGFloat = 0, widest: CGFloat = 0
        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x > 0, x + size.width > width {
                x = 0
                y += rowHeight + spacing
                rowHeight = 0
            }
            points.append(CGPoint(x: x, y: y))
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
            widest = max(widest, x - spacing)
        }
        return (CGSize(width: widest, height: y + rowHeight), points)
    }
}

struct Chip: View {
    var label: String
    var selected: Bool
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(label)
                .font(.text(13))
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .foregroundStyle(selected ? Tone.paper : Tone.ink)
                .background(selected ? Tone.ink : Tone.shallows.opacity(0.6), in: Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

extension Date {
    // Dates follow the interface language, not the Mac's.
    var shortDay: String { formatted(.dateTime.day().month(.abbreviated).locale(L10n.locale)) }
    var longDay: String { formatted(.dateTime.weekday(.wide).day().month(.wide).locale(L10n.locale)) }
    var dayAndTime: String { formatted(.dateTime.day().month(.abbreviated).hour().minute().locale(L10n.locale)) }

    func relativeDay(to now: Date = Date()) -> String {
        let days = Calendar.current.dateComponents([.day], from: Calendar.current.startOfDay(for: self), to: Calendar.current.startOfDay(for: now)).day ?? 0
        switch days {
        case 0: return tr("today")
        case 1: return tr("yesterday")
        default: return tr("%@ %@ ago", "\(days)", plural(days, "day", "days"))
        }
    }
}

/// Inline markdown (bold, italic) with line breaks preserved.
func rich(_ text: String) -> AttributedString {
    (try? AttributedString(markdown: text, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace))) ?? AttributedString(text)
}
