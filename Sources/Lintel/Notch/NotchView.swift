import SwiftUI

enum Palette {
    static let agent = Color(red: 1.0, green: 0.58, blue: 0.32)
    static let done = Color(red: 0.36, green: 0.85, blue: 0.52)
    static let focus = Color(red: 1.0, green: 0.36, blue: 0.40)
    static let info = Color(red: 0.42, green: 0.66, blue: 1.0)
    static let dim = Color.white.opacity(0.55)
    static let faint = Color.white.opacity(0.08)

    static func named(_ s: String) -> Color {
        switch s {
        case "done": done
        case "focus": focus
        case "agent": agent
        default: info
        }
    }
}

struct NotchView: View {
    let controller: NotchController
    @EnvironmentObject var model: NotchModel
    @EnvironmentObject var sessions: SessionStore
    @EnvironmentObject var focus: FocusTimer

    private var topRadius: CGFloat { model.expanded ? 14 : 6 }
    private var bottomRadius: CGFloat { model.expanded ? 26 : 11 }

    private enum Live { case peek(Peek), ask(Int), working(Int, String), focus }

    private var live: Live? {
        if let p = model.peek { return .peek(p) }
        if !sessions.asks.isEmpty { return .ask(sessions.asks.count) }
        let working = sessions.sessions.filter { $0.state == .working }
        if let first = working.first { return .working(working.count, first.project) }
        if focus.isActive { return .focus }
        return nil
    }

    private var sideWidth: CGFloat {
        switch live {
        case .none: 0
        case .peek: 120
        default: model.sideWidth
        }
    }

    private var shapeSize: CGSize {
        if model.expanded {
            return CGSize(width: model.expandedSize.width + 2 * topRadius, height: model.expandedSize.height)
        }
        return CGSize(width: model.notchSize.width + 2 * sideWidth + 2 * topRadius, height: model.notchSize.height)
    }

    var body: some View {
        ZStack(alignment: .top) {
            NotchShape(topRadius: topRadius, bottomRadius: bottomRadius)
                .fill(Color.black)
                .frame(width: shapeSize.width, height: shapeSize.height)
                .shadow(color: .black.opacity(model.expanded ? 0.5 : 0), radius: 14, y: 6)

            Group {
                if model.expanded {
                    ExpandedView(controller: controller)
                        .transition(.opacity.combined(with: .scale(scale: 0.96, anchor: .top)))
                } else {
                    collapsed
                        .transition(.opacity)
                }
            }
            .padding(.horizontal, topRadius)
            .frame(width: shapeSize.width, height: shapeSize.height, alignment: .top)
            .clipShape(NotchShape(topRadius: topRadius, bottomRadius: bottomRadius))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .foregroundStyle(.white)
        .animation(.spring(response: 0.38, dampingFraction: 0.8), value: sideWidth)
        .onChange(of: shapeSize.width, initial: true) { _, w in
            if !model.expanded { controller.collapsedWidth = w }
        }
        .onTapGesture { if !model.expanded { controller.setExpanded(true) } }
    }

    @ViewBuilder private var collapsed: some View {
        HStack(spacing: 0) {
            leading.frame(width: sideWidth, alignment: .leading).padding(.leading, 10)
            Spacer(minLength: model.notchSize.width - 20)
            trailing.frame(width: sideWidth, alignment: .trailing).padding(.trailing, 10)
        }
        .frame(height: model.notchSize.height)
        .font(.system(size: 12, weight: .semibold, design: .rounded))
    }

    @ViewBuilder private var leading: some View {
        switch live {
        case .peek(let p):
            Image(systemName: p.icon).foregroundStyle(Palette.named(p.tint))
        case .ask:
            PulsingIcon(name: "hand.raised.fill", color: Palette.agent)
        case .working:
            SpinningSpark()
        case .focus:
            RingProgress(progress: focus.progress, color: Palette.focus, width: 2.5).frame(width: 14, height: 14)
        case .none:
            EmptyView()
        }
    }

    @ViewBuilder private var trailing: some View {
        switch live {
        case .peek(let p):
            Text(p.text).lineLimit(1).foregroundStyle(.white.opacity(0.9))
        case .ask(let n):
            Text(n > 1 ? "\(n) asks" : "Allow?").foregroundStyle(Palette.agent)
        case .working(let n, let name):
            Text(n > 1 ? "\(n) agents" : name).lineLimit(1).foregroundStyle(Palette.dim)
        case .focus:
            Text(focus.clock).monospacedDigit().foregroundStyle(focus.running ? .white : Palette.dim)
        case .none:
            EmptyView()
        }
    }
}

struct ExpandedView: View {
    let controller: NotchController
    @EnvironmentObject var model: NotchModel
    @EnvironmentObject var sessions: SessionStore
    @EnvironmentObject var reviews: ReviewStore

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                HStack(spacing: 4) {
                    ForEach(NotchTab.allCases) { tab in
                        TabButton(tab: tab, selected: model.tab == tab, badge: badge(tab)) {
                            withAnimation(.easeOut(duration: 0.18)) { model.tab = tab }
                        }
                    }
                }
                Spacer(minLength: model.notchSize.width + 8)
                HStack(spacing: 10) {
                    Text(model.tab.title)
                        .font(.system(size: 12, weight: .semibold, design: .rounded))
                        .foregroundStyle(Palette.dim)
                    Button { AppDelegate.shared?.openSettings() } label: {
                        Image(systemName: "gearshape.fill").font(.system(size: 12))
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(Palette.dim)
                }
                .padding(.trailing, 8)
            }
            .frame(height: max(model.notchSize.height, 30))
            .padding(.leading, 6)

            Group {
                switch model.tab {
                case .coding: CodingView()
                case .reviews: ReviewsView()
                case .system: SystemView()
                case .focus: FocusView()
                }
            }
            .padding(.horizontal, 14)
            .padding(.top, 6)
            .padding(.bottom, 14)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        }
    }

    private func badge(_ tab: NotchTab) -> Int {
        switch tab {
        case .coding: sessions.asks.count
        case .reviews: reviews.toReview.count
        default: 0
        }
    }
}

struct TabButton: View {
    let tab: NotchTab
    let selected: Bool
    let badge: Int
    let action: () -> Void
    @Local private var hover = false

    var body: some View {
        Button(action: action) {
            Image(systemName: tab.icon)
                .font(.system(size: 12, weight: .semibold))
                .frame(width: 30, height: 24)
                .background(RoundedRectangle(cornerRadius: 7)
                    .fill(selected ? Color.white.opacity(0.16) : hover ? Palette.faint : .clear))
                .overlay(alignment: .topTrailing) {
                    if badge > 0 {
                        Text("\(badge)")
                            .font(.system(size: 8.5, weight: .bold, design: .rounded))
                            .padding(.horizontal, 3.5).padding(.vertical, 1)
                            .background(Capsule().fill(tab == .coding ? Palette.agent : Palette.info))
                            .offset(x: 3, y: -2)
                    }
                }
                .foregroundStyle(selected ? .white : Palette.dim)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
        .help(tab.title)
    }
}

// MARK: Small pieces

struct PulsingIcon: View {
    let name: String
    let color: Color
    @Local private var on = false
    var body: some View {
        Image(systemName: name)
            .foregroundStyle(color)
            .opacity(on ? 1 : 0.45)
            .scaleEffect(on ? 1.08 : 0.92)
            .onAppear { withAnimation(.easeInOut(duration: 0.8).repeatForever()) { on = true } }
    }
}

struct SpinningSpark: View {
    @Local private var angle = 0.0
    var body: some View {
        Image(systemName: "sparkle")
            .foregroundStyle(Palette.agent)
            .rotationEffect(.degrees(angle))
            .onAppear { withAnimation(.linear(duration: 2.4).repeatForever(autoreverses: false)) { angle = 360 } }
    }
}

struct RingProgress: View {
    var progress: Double
    var color: Color
    var width: CGFloat = 6
    var body: some View {
        ZStack {
            Circle().stroke(color.opacity(0.18), lineWidth: width)
            Circle().trim(from: 0, to: max(0, min(1, progress)))
                .stroke(color, style: StrokeStyle(lineWidth: width, lineCap: .round))
                .rotationEffect(.degrees(-90))
        }
        .animation(.easeOut(duration: 0.4), value: progress)
    }
}

extension Date {
    var ago: String {
        let s = Int(-timeIntervalSinceNow)
        if s < 45 { return "now" }
        if s < 3600 { return "\(s / 60)m" }
        if s < 86400 { return "\(s / 3600)h" }
        return "\(s / 86400)d"
    }
}
