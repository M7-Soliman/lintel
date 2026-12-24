import SwiftUI

struct DashboardView: View {
    @EnvironmentObject var model: NotchModel
    @EnvironmentObject var board: DashboardStore

    var body: some View {
        VStack(spacing: 8) {
            GeometryReader { geo in
                let gap: CGFloat = 10
                let unit = (geo.size.width - gap * CGFloat(DashboardStore.columns - 1)) / CGFloat(DashboardStore.columns)
                HStack(spacing: gap) {
                    ForEach(Array(board.widgets.enumerated()), id: \.element) { i, w in
                        WidgetCard(widget: w, index: i)
                            .frame(width: unit * CGFloat(w.span) + gap * CGFloat(w.span - 1))
                            .transition(.scale(scale: 0.85).combined(with: .opacity))
                    }
                    if model.editingDashboard && board.used < DashboardStore.columns {
                        AddWidgetCard()
                            .frame(width: unit * CGFloat(DashboardStore.columns - board.used) + gap * CGFloat(DashboardStore.columns - board.used - 1))
                            .transition(.scale(scale: 0.85).combined(with: .opacity))
                    }
                    if board.widgets.isEmpty && !model.editingDashboard {
                        EmptyState(icon: "square.grid.2x2", tint: Palette.info, title: "Your dashboard is empty",
                                   detail: "Tap Edit to add widgets.")
                    }
                }
                .animation(Motion.bouncy, value: board.widgets)
                .animation(Motion.snappy, value: model.editingDashboard)
            }
        }
    }
}

struct WidgetCard: View {
    let widget: Widget
    let index: Int
    @EnvironmentObject var model: NotchModel
    @EnvironmentObject var board: DashboardStore
    @Local private var hover = false

    var body: some View {
        content
            .opacity(model.editingDashboard ? 0.45 : 1)
            .padding(12)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(RoundedRectangle(cornerRadius: 16).fill(hover && !model.editingDashboard ? Color.white.opacity(0.1) : Palette.faint))
            .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(Color.white.opacity(model.editingDashboard ? 0.18 : 0), style: StrokeStyle(lineWidth: 1, dash: [4, 3])))
            .overlay(alignment: .bottom) { if model.editingDashboard { editBar } }
            .modifier(Wiggle(active: model.editingDashboard, seed: index))
            .contentShape(RoundedRectangle(cornerRadius: 16))
            .onHover { h in withAnimation(.easeOut(duration: 0.15)) { hover = h } }
            .onTapGesture {
                guard !model.editingDashboard, let t = widget.tab else { return }
                withAnimation(Motion.snappy) { model.tab = t }
            }
            .appearIn(order: index)
    }

    @ViewBuilder private var content: some View {
        switch widget {
        case .agents: AgentsWidget()
        case .media: MediaWidget()
        case .focus: FocusWidget()
        case .tasks: TasksWidget()
        case .clock: ClockWidget()
        case .system: SystemWidget()
        case .reviews: ReviewsWidget()
        case .notes: NoteWidget()
        case .shelf: ShelfWidget()
        }
    }

    private var editBar: some View {
        HStack(spacing: 6) {
            if index > 0 { mini("chevron.left", .white) { board.move(widget, by: -1) } }
            mini("minus", Palette.focus) { board.remove(widget) }
            if index < board.widgets.count - 1 { mini("chevron.right", .white) { board.move(widget, by: 1) } }
        }
        .padding(.horizontal, 8).padding(.vertical, 5)
        .background(Capsule().fill(Color.black.opacity(0.75)))
        .padding(.bottom, 10)
        .transition(.scale.combined(with: .opacity))
    }

    private func mini(_ icon: String, _ color: Color, action: @escaping () -> Void) -> some View {
        PressButton(action: { withAnimation(Motion.bouncy) { action() } }) {
            Image(systemName: icon).font(.system(size: 10, weight: .heavy))
                .frame(width: 24, height: 24)
                .background(Circle().fill(color == .white ? Color.white.opacity(0.2) : color))
                .foregroundStyle(color == .white ? .white : .black)
        }
    }
}

struct AddWidgetCard: View {
    @EnvironmentObject var board: DashboardStore

    var body: some View {
        let options = Widget.allCases.filter(board.canAdd)
        VStack(alignment: .leading, spacing: 6) {
            Label("Add widget", systemImage: "plus.circle.fill")
                .font(.system(size: 11, weight: .bold)).foregroundStyle(Palette.info)
            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(options) { w in
                        Button { withAnimation(Motion.bouncy) { board.add(w) } } label: {
                            HStack(spacing: 7) {
                                Image(systemName: w.icon).frame(width: 14)
                                Text(w.title)
                                Spacer()
                                if w.span > 1 { Text("wide").font(.system(size: 9)).foregroundStyle(Palette.dim) }
                            }
                            .font(.system(size: 11.5))
                            .padding(.horizontal, 6).padding(.vertical, 4)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(PressStyle())
                    }
                    if options.isEmpty {
                        Text("No more room. Remove a widget first.").font(.system(size: 10.5)).foregroundStyle(Palette.dim)
                    }
                }
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(RoundedRectangle(cornerRadius: 16).strokeBorder(Palette.info.opacity(0.5), style: StrokeStyle(lineWidth: 1.2, dash: [5, 4])))
    }
}

/// Gentle jiggle while the dashboard is being edited.
struct Wiggle: ViewModifier {
    let active: Bool
    let seed: Int

    func body(content: Content) -> some View {
        if active && !Motion.reduced {
            TimelineView(.animation(minimumInterval: 1 / 30)) { ctx in
                let t = ctx.date.timeIntervalSinceReferenceDate * 9 + Double(seed) * 1.7
                content.rotationEffect(.degrees(sin(t) * 0.6))
            }
        } else {
            content
        }
    }
}

// MARK: Widgets

private struct WidgetHeader: View {
    let widget: Widget
    var trailing: String?
    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: widget.icon)
            Text(widget.title.uppercased())
            Spacer()
            if let trailing { Text(trailing).contentTransition(.numericText()) }
        }
        .font(.system(size: 9.5, weight: .bold))
        .foregroundStyle(Palette.dim)
    }
}

struct AgentsWidget: View {
    @EnvironmentObject var store: SessionStore
    @EnvironmentObject var model: NotchModel

    private func openLauncher() {
        withAnimation(Motion.open) { model.tab = .agents }
        AgentsPanel.shared.openNew()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack {
                WidgetHeader(widget: .agents, trailing: store.sessions.isEmpty ? nil : "\(store.workingCount) working")
                if !store.sessions.isEmpty {
                    IconAction(icon: "plus", help: "New agent") { openLauncher() }
                }
            }
            if let ask = store.asks.first {
                let s = store.sessions.first { $0.id == ask.sessionID }
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 5) {
                        PulsingIcon(name: "hand.raised.fill", color: Palette.agent)
                        Text("\(s?.project ?? "Agent"): \(ask.summary)").lineLimit(1)
                    }
                    .font(.system(size: 11.5, weight: .semibold))
                    HStack(spacing: 6) {
                        Button("Deny") { store.answer(ask, with: .deny) }.buttonStyle(PillButton(color: Palette.focus))
                        Button("Allow") { store.answer(ask, with: .allow) }.buttonStyle(PillButton(color: Palette.done, filled: true))
                    }
                }
                .padding(8)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 10).fill(Palette.agent.opacity(0.1)))
                .overlay(GlowBorder(color: Palette.agent, corner: 10))
            }
            if store.sessions.isEmpty {
                Spacer()
                Text("No agents running").font(.system(size: 12, weight: .semibold))
                Text("Claude Code and Codex sessions show up here.").font(.system(size: 10.5)).foregroundStyle(Palette.dim)
                Button { openLauncher() } label: { Label("New agent", systemImage: "plus") }
                    .buttonStyle(PillButton(color: Palette.agent, filled: true))
                Spacer()
            } else {
                ForEach(Array(store.roots.prefix(store.asks.isEmpty ? 4 : 2).enumerated()), id: \.element.id) { i, s in
                    HStack(spacing: 7) {
                        StateDot(state: s.state, color: s.agent.color)
                        Text(s.project).font(.system(size: 11.5, weight: .semibold)).lineLimit(1)
                        Text(s.state == .working ? (s.activity ?? "") : s.state.label)
                            .font(.system(size: 10.5)).foregroundStyle(Palette.dim).lineLimit(1)
                            .shimmer(active: s.state == .working)
                        Spacer(minLength: 0)
                        let kids = s.subagents.count + store.children(of: s.id).count
                        if kids > 0 {
                            Label("\(kids)", systemImage: "arrow.triangle.branch")
                                .font(.system(size: 9.5, weight: .semibold)).foregroundStyle(Palette.info)
                        }
                        AgentBadge(agent: s.agent)
                    }
                    .appearIn(order: i)
                }
                Spacer(minLength: 0)
            }
        }
    }
}

struct MediaWidget: View {
    @EnvironmentObject var media: MediaController

    var body: some View {
        if media.hasTrack {
            HStack(spacing: 12) {
                Artwork(size: 86, corner: 12)
                VStack(alignment: .leading, spacing: 6) {
                    TrackTitle()
                    MediaProgress()
                    MediaControls(size: 0.8)
                }
            }
            .frame(maxHeight: .infinity)
            .background(ArtworkGlow())
        } else {
            VStack(alignment: .leading) {
                WidgetHeader(widget: .media)
                Spacer()
                HStack(spacing: 10) {
                    EqualizerBars(playing: false, color: Palette.dim)
                    Text("Nothing playing").font(.system(size: 12, weight: .semibold)).foregroundStyle(Palette.dim)
                }
                Spacer()
            }
        }
    }
}

struct FocusWidget: View {
    @EnvironmentObject var timer: FocusTimer
    var body: some View {
        VStack(spacing: 8) {
            WidgetHeader(widget: .focus)
            ZStack {
                RingProgress(progress: timer.progress, color: timer.phase == .focus ? Palette.focus : Palette.done, width: 5)
                Text(timer.clock).font(.system(size: 17, weight: .semibold, design: .rounded)).monospacedDigit()
                    .contentTransition(.numericText(countsDown: true))
            }
            .frame(width: 84, height: 84)
            .frame(maxHeight: .infinity)
            PressButton(action: { timer.toggle() }) {
                Image(systemName: timer.running ? "pause.fill" : "play.fill")
                    .font(.system(size: 11, weight: .bold))
                    .contentTransition(.symbolEffect(.replace))
                    .frame(width: 30, height: 22)
                    .background(Capsule().fill(Palette.focus))
                    .foregroundStyle(.black)
            }
        }
        .animation(Motion.snappy, value: timer.clock)
    }
}

struct TasksWidget: View {
    @EnvironmentObject var store: TaskStore
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            WidgetHeader(widget: .tasks, trailing: "\(store.openCount)")
            if store.items.isEmpty {
                Spacer()
                Text("All clear").font(.system(size: 12, weight: .semibold)).foregroundStyle(Palette.dim)
                Spacer()
            } else {
                ForEach(store.items.prefix(5)) { item in
                    Button { withAnimation(Motion.bouncy) { store.toggle(item) } } label: {
                        HStack(spacing: 6) {
                            Image(systemName: item.done ? "checkmark.circle.fill" : "circle")
                                .foregroundStyle(item.done ? Palette.done : Palette.dim)
                                .contentTransition(.symbolEffect(.replace))
                            Text(item.title).lineLimit(1).strikethrough(item.done)
                                .foregroundStyle(item.done ? Palette.dim : .white)
                        }
                        .font(.system(size: 11))
                    }
                    .buttonStyle(.plain)
                }
                Spacer(minLength: 0)
            }
        }
    }
}

struct ClockWidget: View {
    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { ctx in
            let cal = Calendar.current
            let start = cal.startOfDay(for: ctx.date)
            let frac = ctx.date.timeIntervalSince(start) / 86400
            VStack(alignment: .leading, spacing: 4) {
                WidgetHeader(widget: .clock)
                Spacer(minLength: 0)
                Text(ctx.date, format: .dateTime.hour().minute())
                    .font(.system(size: 26, weight: .semibold, design: .rounded)).monospacedDigit()
                    .contentTransition(.numericText())
                Text(ctx.date, format: .dateTime.weekday(.wide).month().day())
                    .font(.system(size: 11)).foregroundStyle(Palette.dim)
                Spacer(minLength: 0)
                Bar(fraction: frac, color: Palette.info).frame(height: 10)
                Text("\(Int(frac * 100))% of today").font(.system(size: 9.5)).foregroundStyle(Palette.dim)
            }
            .animation(Motion.snappy, value: ctx.date.timeIntervalSince1970.rounded())
        }
    }
}

struct SystemWidget: View {
    @EnvironmentObject var stats: SystemStats
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            WidgetHeader(widget: .system)
            HStack(spacing: 10) {
                chip("GPU", stats.gpu, stats.gpuTemp, Palette.codex)
                chip("CPU", stats.cpu, stats.cpuTemp, Palette.info)
            }
            .frame(maxHeight: .infinity)
            VStack(alignment: .leading, spacing: 3) {
                Text("Memory").font(.system(size: 9.5, weight: .bold)).foregroundStyle(Palette.dim)
                Bar(fraction: stats.memoryUsed / max(1, stats.memoryTotal), color: Palette.media).frame(height: 8)
            }
        }
        .animation(Motion.snappy, value: stats.cpu)
        .animation(Motion.snappy, value: stats.gpu)
    }

    private func chip(_ name: String, _ load: Double?, _ celsius: Double?, _ color: Color) -> some View {
        VStack(spacing: 6) {
            ZStack {
                RingProgress(progress: load ?? 0, color: color, width: 4.5)
                VStack(spacing: 0) {
                    Text(load.map { "\(Int(($0 * 100).rounded()))%" } ?? "–")
                        .font(.system(size: 12, weight: .bold, design: .rounded)).monospacedDigit()
                        .contentTransition(.numericText())
                    Text(name).font(.system(size: 8, weight: .bold)).foregroundStyle(Palette.dim)
                }
            }
            .frame(width: 52, height: 52)
            if let celsius {
                Text("\(Int(celsius.rounded()))°C")
                    .font(.system(size: 11, weight: .bold, design: .rounded)).monospacedDigit()
                    .foregroundStyle(Heat(celsius).color)
                HeatScale(celsius: celsius, labels: false)
            }
        }
        .frame(maxWidth: .infinity)
    }
}

struct ReviewsWidget: View {
    @EnvironmentObject var store: ReviewStore
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            WidgetHeader(widget: .reviews)
            Spacer(minLength: 0)
            Text("\(store.toReview.count)").font(.system(size: 34, weight: .bold, design: .rounded))
                .contentTransition(.numericText())
            Text(store.toReview.count == 1 ? "waiting on you" : "waiting on you").font(.system(size: 11)).foregroundStyle(Palette.dim)
            Spacer(minLength: 0)
            if let pr = store.toReview.first {
                Text(pr.title).font(.system(size: 10.5)).lineLimit(2).foregroundStyle(.white.opacity(0.8))
            }
        }
    }
}

struct NoteWidget: View {
    @AppStorage("note") private var note = ""
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            WidgetHeader(widget: .notes)
            Text(note.isEmpty ? "Empty. Tap to write." : note)
                .font(.system(size: 11)).foregroundStyle(note.isEmpty ? Palette.dim : .white.opacity(0.85))
                .lineLimit(8)
            Spacer(minLength: 0)
        }
    }
}

struct ShelfWidget: View {
    @EnvironmentObject var shelf: ShelfStore
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            WidgetHeader(widget: .shelf, trailing: "\(shelf.files.count)")
            Spacer(minLength: 0)
            if shelf.files.isEmpty {
                Image(systemName: "tray.and.arrow.down").font(.system(size: 22)).foregroundStyle(Palette.dim)
                Text("Drop files on the notch").font(.system(size: 10.5)).foregroundStyle(Palette.dim)
            } else {
                HStack(spacing: -14) {
                    ForEach(Array(shelf.files.prefix(4).enumerated()), id: \.element) { i, url in
                        Image(nsImage: NSWorkspace.shared.icon(forFile: url.path)).resizable().frame(width: 40, height: 40)
                            .rotationEffect(.degrees(Double(i - 1) * 6))
                            .onDrag { NSItemProvider(object: url as NSURL) }
                    }
                }
            }
            Spacer(minLength: 0)
        }
    }
}

/// Edit / Done toggle for the dashboard, shown in the header while it is open.
struct DashboardEditButton: View {
    @EnvironmentObject var model: NotchModel
    var body: some View {
        Button {
            withAnimation(Motion.snappy) { model.editingDashboard.toggle() }
        } label: {
            Text(model.editingDashboard ? "Done" : "Edit")
                .font(.system(size: 10.5, weight: .bold, design: .rounded))
                .padding(.horizontal, 9).padding(.vertical, 3.5)
                .background(Capsule().fill(model.editingDashboard ? Palette.info : Color.white.opacity(0.1)))
                .foregroundStyle(model.editingDashboard ? Color.black : Color.white.opacity(0.7))
                .contentTransition(.interpolate)
        }
        .buttonStyle(PressStyle())
        .padding(.trailing, 4)
    }
}
