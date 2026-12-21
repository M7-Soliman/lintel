import SwiftUI

/// One place for the app's motion language. Honors Reduce Motion.
enum Motion {
    static var reduced: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }

    static var open: Animation { reduced ? .easeOut(duration: 0.15) : .spring(response: 0.42, dampingFraction: 0.74) }
    static var close: Animation { reduced ? .easeOut(duration: 0.12) : .spring(response: 0.34, dampingFraction: 0.9) }
    static var snappy: Animation { reduced ? .easeOut(duration: 0.1) : .spring(response: 0.28, dampingFraction: 0.82) }
    static var bouncy: Animation { reduced ? .easeOut(duration: 0.1) : .spring(response: 0.36, dampingFraction: 0.58) }
    static var live: Animation { reduced ? .easeOut(duration: 0.15) : .spring(response: 0.45, dampingFraction: 0.72) }
}

// MARK: Staggered entrance

private struct AppearIn: ViewModifier {
    let order: Int
    @Local private var shown = false

    func body(content: Content) -> some View {
        content
            .opacity(shown ? 1 : 0)
            .offset(y: shown || Motion.reduced ? 0 : 8)
            .blur(radius: shown || Motion.reduced ? 0 : 3)
            .onAppear {
                withAnimation(Motion.snappy.delay(Double(min(order, 10)) * 0.035)) { shown = true }
            }
    }
}

extension View {
    /// Fades and lifts the view in, delayed by its position in a list.
    func appearIn(order: Int) -> some View { modifier(AppearIn(order: order)) }

    func shimmer(active: Bool = true) -> some View { modifier(Shimmer(active: active)) }
}

// MARK: Shimmer (for "working" text)

private struct Shimmer: ViewModifier {
    let active: Bool

    func body(content: Content) -> some View {
        if !active || Motion.reduced {
            content
        } else {
            content.overlay {
                TimelineView(.animation(minimumInterval: 1 / 30)) { ctx in
                    let phase = ctx.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 1.8) / 1.8
                    GeometryReader { geo in
                        LinearGradient(colors: [.clear, .white.opacity(0.55), .clear], startPoint: .leading, endPoint: .trailing)
                            .frame(width: geo.size.width * 0.4)
                            .offset(x: -geo.size.width * 0.4 + (geo.size.width * 1.4) * phase)
                    }
                    .mask(content)
                    .blendMode(.plusLighter)
                }
                .allowsHitTesting(false)
            }
        }
    }
}

// MARK: Rotating glow border (permission asks)

struct GlowBorder: View {
    var color: Color
    var corner: CGFloat

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 30, paused: Motion.reduced)) { ctx in
            let angle = ctx.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 3) / 3 * 360
            let gradient = AngularGradient(colors: [color.opacity(0.15), color, color.opacity(0.15), color.opacity(0.6), color.opacity(0.15)],
                                           center: .center, angle: .degrees(angle))
            ZStack {
                RoundedRectangle(cornerRadius: corner).strokeBorder(gradient, lineWidth: 1.4)
                RoundedRectangle(cornerRadius: corner).strokeBorder(gradient, lineWidth: 3).blur(radius: 6).opacity(0.7)
            }
        }
        .allowsHitTesting(false)
    }
}

// MARK: Buttons

/// Plain button that springs down when pressed.
struct PressButton<Label: View>: View {
    let action: () -> Void
    @ViewBuilder let label: () -> Label

    var body: some View {
        Button(action: action, label: label).buttonStyle(PressStyle())
    }
}

struct PressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .contentShape(Rectangle())
            .scaleEffect(configuration.isPressed ? 0.86 : 1)
            .opacity(configuration.isPressed ? 0.75 : 1)
            .animation(Motion.bouncy, value: configuration.isPressed)
    }
}

struct PillButton: ButtonStyle {
    var color: Color
    var filled = false
    @Environment(\.isEnabled) private var enabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 11.5, weight: .semibold, design: .rounded))
            .labelStyle(.titleAndIcon)
            .padding(.horizontal, 12).padding(.vertical, 5)
            .background(Capsule().fill(filled ? color : color.opacity(0.14)))
            .foregroundStyle(filled ? Color.black : color)
            .opacity(enabled ? (configuration.isPressed ? 0.75 : 1) : 0.35)
            .scaleEffect(configuration.isPressed ? 0.93 : 1)
            .animation(Motion.bouncy, value: configuration.isPressed)
            .contentShape(Capsule())
    }
}
