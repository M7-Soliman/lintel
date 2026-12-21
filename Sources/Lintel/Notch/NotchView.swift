import SwiftUI
import UniformTypeIdentifiers

enum Palette {
    static let agent = Color(red: 1.0, green: 0.58, blue: 0.32)
    static let codex = Color(red: 0.42, green: 0.86, blue: 0.86)
    static let done = Color(red: 0.36, green: 0.85, blue: 0.52)
    static let focus = Color(red: 1.0, green: 0.36, blue: 0.40)
    static let info = Color(red: 0.42, green: 0.66, blue: 1.0)
    static let media = Color(red: 0.98, green: 0.36, blue: 0.62)
    static let dim = Color.white.opacity(0.55)
    static let faint = Color.white.opacity(0.07)

    static func named(_ s: String) -> Color {
        switch s {
        case "done": done
        case "focus": focus
        case "agent": agent
        case "codex": codex
        case "media": media
        default: info
        }
    }
}

struct NotchView: View {
    let controller: NotchController
    @EnvironmentObject var model: NotchModel
    @EnvironmentObject var sessions: SessionStore
    @EnvironmentObject var focus: FocusTimer
    @EnvironmentObject var media: MediaController

    private var topRadius: CGFloat { model.expanded ? 15 : 6 }
    private var bottomRadius: CGFloat { model.expanded ? 28 : 11 }

    private enum Live: Equatable { case peek(Peek), ask(Int), working(Int, String, AgentKind), media, focus }

    private var live: Live? {
        if let p = model.peek { return .peek(p) }
        if !sessions.asks.isEmpty { return .ask(sessions.asks.count) }
        let working = sessions.sessions.filter { $0.state == .working }
        if let first = working.first { return .working(working.count, first.project, first.agent) }
        if media.hasTrack && media.playing { return .media }
        if focus.running { return .focus }
        return nil
    }

    private var sideWidth: CGFloat {
        switch live {
        case .none: 0
        case .peek: 130
        case .media: 44
        default: model.sideWidth
        }
    }

    private var shapeSize: CGSize {
        if model.expanded {
            return CGSize(width: model.expandedSize.width + 2 * topRadius, height: model.expandedSize.height)
        }
        // Hovering makes the notch "breathe" out a little before it opens.
        let grow: CGFloat = model.hovering ? 14 : 0
        return CGSize(width: model.notchSize.width + 2 * sideWidth + 2 * topRadius + grow,
                      height: model.notchSize.height + (model.hovering ? 4 : 0))
    }

    private var isAsking: Bool { if case .ask = live { return true } else { return false } }

    var body: some View {
        ZStack(alignment: .top) {
            NotchShape(topRadius: topRadius, bottomRadius: bottomRadius)
                .fill(Color.black)
                .frame(width: shapeSize.width, height: shapeSize.height)
                .shadow(color: .black.opacity(model.expanded ? 0.55 : 0), radius: 16, y: 8)
                .shadow(color: Palette.agent.opacity(isAsking && !model.expanded ? 0.55 : 0), radius: 10, y: 2)

            Group {
                if model.expanded {
                    ExpandedView(controller: controller)
                        .transition(.asymmetric(
                            insertion: .opacity.combined(with: .scale(scale: 0.9, anchor: .top)).combined(with: .blurIn),
                            removal: .opacity.combined(with: .scale(scale: 0.96, anchor: .top))))
                } else {
                    collapsed.transition(.opacity)
                }
            }
            .padding(.horizontal, topRadius)
            .frame(width: shapeSize.width, height: shapeSize.height, alignment: .top)
            .clipShape(NotchShape(topRadius: topRadius, bottomRadius: bottomRadius))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .foregroundStyle(.white)
        .environment(\.colorScheme, .dark)
        .animation(Motion.live, value: live)
        .animation(Motion.bouncy, value: model.hovering)
        .onChange(of: shapeSize.width, initial: true) { _, w in
            if !model.expanded { controller.collapsedWidth = w }
        }
        .onTapGesture { if !model.expanded { controller.setExpanded(true) } }
        .onDrop(of: [.fileURL], delegate: NotchDrop(model: model, controller: controller))
    }

    // MARK: Collapsed live strip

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
            if p.artwork, let img = media.artwork {
                Image(nsImage: img).resizable().frame(width: 20, height: 20).clipShape(RoundedRectangle(cornerRadius: 5))
                    .transition(.scale.combined(with: .opacity))
            } else {
                Image(systemName: p.icon).foregroundStyle(Palette.named(p.tint))
                    .symbolEffect(.bounce, value: p.text)
                    .transition(.scale.combined(with: .opacity))
            }
        case .ask:
            PulsingIcon(name: "hand.raised.fill", color: Palette.agent)
        case .working(_, _, let agent):
            SpinningSpark(color: agent.color)
        case .media:
            Group {
                if let img = media.artwork {
                    Image(nsImage: img).resizable().aspectRatio(contentMode: .fill)
                } else {
                    Image(systemName: "music.note").foregroundStyle(Palette.media)
                }
            }
            .frame(width: 20, height: 20).clipShape(RoundedRectangle(cornerRadius: 5))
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
                .transition(.push(from: .trailing).combined(with: .opacity))
        case .ask(let n):
            Text(n > 1 ? "\(n) asks" : "Allow?").foregroundStyle(Palette.agent)
                .contentTransition(.numericText())
        case .working(let n, let name, _):
            Text(n > 1 ? "\(n) agents" : name).lineLimit(1).foregroundStyle(Palette.dim)
                .contentTransition(.numericText())
        case .media:
            EqualizerBars(playing: media.playing)
        case .focus:
            Text(focus.clock).monospacedDigit().foregroundStyle(.white)
                .contentTransition(.numericText(countsDown: true))
                .animation(Motion.snappy, value: focus.clock)
        case .none:
            EmptyView()
        }
    }
}

extension AnyTransition {
    static var blurIn: AnyTransition {
        .modifier(active: BlurModifier(radius: Motion.reduced ? 0 : 10), identity: BlurModifier(radius: 0))
    }
}

struct BlurModifier: ViewModifier {
    let radius: CGFloat
    func body(content: Content) -> some View { content.blur(radius: radius) }
}

// MARK: Expanded

struct ExpandedView: View {
    let controller: NotchController
    @EnvironmentObject var model: NotchModel
    @EnvironmentObject var sessions: SessionStore
    @EnvironmentObject var reviews: ReviewStore
    @EnvironmentObject var tasks: TaskStore
    @EnvironmentObject var shelf: ShelfStore
    @Namespace private var tabSpace

    var body: some View {
        VStack(spacing: 0) {
            header
            ZStack {
                if model.dropTargeted {
                    DropZones().transition(.opacity.combined(with: .scale(scale: 0.97)))
                } else {
                    page
                        .id(model.tab)
                        .transition(.asymmetric(
                            insertion: .move(edge: model.forward ? .trailing : .leading).combined(with: .opacity).combined(with: .blurIn),
                            removal: .move(edge: model.forward ? .leading : .trailing).combined(with: .opacity)))
                }
            }
            .padding(.horizontal, 14)
            .padding(.top, 8)
            .padding(.bottom, 14)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .clipped()
            .animation(Motion.snappy, value: model.tab)
            .animation(Motion.snappy, value: model.dropTargeted)
        }
    }

    private var header: some View {
        let tabs = model.tabs
        let half = (tabs.count + 1) / 2
        return HStack(spacing: 0) {
            HStack(spacing: 2) { ForEach(tabs.prefix(half)) { tabButton($0) } }
                .frame(maxWidth: .infinity, alignment: .leading)
            Spacer(minLength: model.notchSize.width + 12)
            HStack(spacing: 2) {
                if model.tab == .home && !model.dropTargeted {
                    DashboardEditButton().transition(.scale.combined(with: .opacity))
                }
                ForEach(tabs.dropFirst(half)) { tabButton($0) }
                PressButton(action: { AppDelegate.shared?.openSettings() }) {
                    Image(systemName: "gearshape.fill").font(.system(size: 11.5))
                        .frame(width: 26, height: 24).foregroundStyle(Palette.dim)
                }
                .help("Settings")
            }
            .frame(maxWidth: .infinity, alignment: .trailing)
        }
        .frame(height: max(model.notchSize.height, 30))
        .padding(.horizontal, 6)
        .animation(Motion.snappy, value: model.tab)
    }

    private func tabButton(_ tab: NotchTab) -> some View {
        let selected = model.tab == tab
        let n = badge(tab)
        return Button {
            withAnimation(Motion.snappy) { model.tab = tab }
        } label: {
            Image(systemName: tab.icon)
                .font(.system(size: 11.5, weight: .semibold))
                .opacity(selected ? 1 : 0.5)
                .frame(width: 29, height: 24)
                .background {
                    if selected {
                        RoundedRectangle(cornerRadius: 8).fill(Color.white.opacity(0.16))
                            .matchedGeometryEffect(id: "tab", in: tabSpace)
                    }
                }
                .overlay(alignment: .topTrailing) {
                    if n > 0 {
                        Text("\(n)")
                            .font(.system(size: 8.5, weight: .bold, design: .rounded))
                            .padding(.horizontal, 3.5).padding(.vertical, 1)
                            .background(Capsule().fill(tab == .agents ? Palette.agent : Palette.info))
                            .offset(x: 3, y: -2)
                            .transition(.scale.combined(with: .opacity))
                    }
                }
                .foregroundStyle(Color.white)
                .scaleEffect(selected ? 1.04 : 1)
                .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle())
        .help(tab.title)
    }

    @ViewBuilder private var page: some View {
        switch model.tab {
        case .home: DashboardView()
        case .agents: CodingView()
        case .media: MediaView()
        case .tasks: TasksView()
        case .notes: NotesView()
        case .shelf: ShelfView()
        case .reviews: ReviewsView()
        case .system: SystemView()
        case .focus: FocusView()
        }
    }

    private func badge(_ tab: NotchTab) -> Int {
        switch tab {
        case .agents: sessions.asks.count
        case .reviews: reviews.toReview.count
        case .tasks: tasks.openCount
        case .shelf: shelf.files.count
        default: 0
        }
    }
}

// MARK: Drop

struct DropZones: View {
    @EnvironmentObject var model: NotchModel

    var body: some View {
        HStack(spacing: 12) {
            zone(.shelf, icon: "tray.and.arrow.down.fill", title: "Shelf", detail: "Keep for later", color: Palette.info)
            zone(.airdrop, icon: "dot.radiowaves.left.and.right", title: "AirDrop", detail: "Send to a nearby device", color: Palette.done)
        }
    }

    private func zone(_ z: DropZone, icon: String, title: String, detail: String, color: Color) -> some View {
        let on = model.dropZone == z
        return VStack(spacing: 8) {
            Image(systemName: icon).font(.system(size: 26, weight: .semibold))
                .symbolEffect(.bounce, value: on)
            Text(title).font(.system(size: 14, weight: .bold))
            Text(detail).font(.system(size: 11)).foregroundStyle(Palette.dim)
        }
        .foregroundStyle(on ? color : .white)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(RoundedRectangle(cornerRadius: 18).fill(color.opacity(on ? 0.16 : 0.05)))
        .overlay(MarchingBorder(color: on ? color : Color.white.opacity(0.25), corner: 18))
        .scaleEffect(on ? 1.02 : 1)
        .animation(Motion.bouncy, value: on)
    }
}

struct MarchingBorder: View {
    var color: Color
    var corner: CGFloat
    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 30, paused: Motion.reduced)) { ctx in
            let phase = ctx.date.timeIntervalSinceReferenceDate * 14
            RoundedRectangle(cornerRadius: corner)
                .strokeBorder(color, style: StrokeStyle(lineWidth: 1.5, dash: [7, 5], dashPhase: -phase))
        }
    }
}

/// Files dragged onto the notch open it into two drop zones: left Shelf, right AirDrop.
struct NotchDrop: DropDelegate {
    let model: NotchModel
    let controller: NotchController

    func validateDrop(info: DropInfo) -> Bool { info.hasItemsConforming(to: [.fileURL]) }

    func dropEntered(info: DropInfo) {
        withAnimation(Motion.snappy) { model.dropTargeted = true }
        controller.setExpanded(true)
        update(info)
    }

    func dropUpdated(info: DropInfo) -> DropProposal? {
        update(info)
        return DropProposal(operation: .copy)
    }

    func dropExited(info: DropInfo) {
        withAnimation(Motion.snappy) { model.dropTargeted = false; model.dropZone = nil }
    }

    func performDrop(info: DropInfo) -> Bool {
        let zone = model.dropZone ?? .shelf
        let providers = info.itemProviders(for: [.fileURL])
        var urls: [URL] = []
        let group = DispatchGroup()
        let lock = NSLock()
        for p in providers {
            group.enter()
            _ = p.loadObject(ofClass: URL.self) { url, _ in
                if let url { lock.lock(); urls.append(url); lock.unlock() }
                group.leave()
            }
        }
        group.notify(queue: .main) {
            MainActor.assumeIsolated {
                switch zone {
                case .shelf:
                    withAnimation(Motion.bouncy) { ShelfStore.shared.add(urls) }
                    model.tab = .shelf
                case .airdrop:
                    ShelfStore.airDrop(urls)
                }
                withAnimation(Motion.snappy) { model.dropTargeted = false; model.dropZone = nil }
            }
        }
        return true
    }

    private func update(_ info: DropInfo) {
        // The view spans the whole panel; split at its centre line.
        let z: DropZone = info.location.x < controller.panelWidth / 2 ? .shelf : .airdrop
        if model.dropZone != z { withAnimation(Motion.snappy) { model.dropZone = z } }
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
    var color: Color = Palette.agent
    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 30, paused: Motion.reduced)) { ctx in
            let t = ctx.date.timeIntervalSinceReferenceDate
            Image(systemName: "sparkle")
                .foregroundStyle(color)
                .rotationEffect(.degrees(t.truncatingRemainder(dividingBy: 2.4) / 2.4 * 360))
                .scaleEffect(0.9 + 0.12 * sin(t * 3))
        }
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
                .shadow(color: color.opacity(0.6), radius: progress > 0 ? 4 : 0)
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
