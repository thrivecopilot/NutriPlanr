import SwiftUI
import UIKit

/// Semantic system colors for the plan-first surfaces. Other flows keep their existing style.
enum PlannerStyle {
    private static func color(_ light: UInt32, _ dark: UInt32) -> Color {
        Color(uiColor: UIColor { traits in
            let rgb = traits.userInterfaceStyle == .dark ? dark : light
            return UIColor(red: CGFloat((rgb >> 16) & 255) / 255,
                           green: CGFloat((rgb >> 8) & 255) / 255,
                           blue: CGFloat(rgb & 255) / 255, alpha: 1)
        })
    }

    static let page = color(0xfbfcfd, 0x17191c)
    static let panel = color(0xffffff, 0x212429)
    static let hero = color(0xffffff, 0x25282e)
    static let line = color(0xdce2e5, 0x343841)
    static let ink = color(0x192328, 0xf0f2f5)
    static let muted = color(0x52616a, 0xb3bdc9)
    static let accent = color(0x17675e, 0x8ad1c9)
    static let onAccent = color(0xffffff, 0x102526)
}

extension View {
    func plannerCard(_ color: Color = PlannerStyle.panel) -> some View {
        let shape = RoundedRectangle(cornerRadius: 18, style: .continuous)
        return self.background(color, in: shape).overlay(shape.strokeBorder(PlannerStyle.line))
    }
}

struct PlannerActionStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.headline)
            .multilineTextAlignment(.center)
            .padding(.horizontal, 14).padding(.vertical, 10)
            .frame(maxWidth: .infinity, minHeight: 48)
            .foregroundStyle(PlannerStyle.onAccent)
            .background(PlannerStyle.accent, in: RoundedRectangle(cornerRadius: 12))
            .opacity(configuration.isPressed ? 0.85 : 1)
    }
}

struct PlannerLinkRow: View {
    let title: String
    let detail: String
    let symbol: String

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: symbol).foregroundStyle(PlannerStyle.accent)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.headline)
                Text(detail).font(.subheadline).foregroundStyle(PlannerStyle.muted)
            }
            Spacer(minLength: 4)
            Image(systemName: "chevron.right").font(.caption.weight(.semibold))
                .foregroundStyle(PlannerStyle.muted).accessibilityHidden(true)
        }
        .padding(16).frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
        .contentShape(Rectangle()).foregroundStyle(PlannerStyle.ink)
        .accessibilityElement(children: .combine)
    }
}

/// A synthetic UI test can assert the effective SwiftUI environment, rather
/// than trusting the runner's requested appearance. No production AX changes.
struct PlannerPreviewTraitProbe: ViewModifier {
    let identifier: String
    #if DEBUG
    @Environment(\.colorScheme) private var scheme
    @Environment(\.dynamicTypeSize) private var textSize
    #endif

    func body(content: Content) -> some View {
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-weeklyPlanUITest"),
           ProcessInfo.processInfo.arguments.contains("-verifyPlannerTraits") {
            content.accessibilityIdentifier(identifier)
                .accessibilityValue("\(scheme == .dark ? "dark" : "light"),\(textSize.isAccessibilitySize ? "accessibility" : "standard")")
        } else {
            content
        }
        #else
        content
        #endif
    }
}
