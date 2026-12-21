import SwiftUI

struct CodingView: View {
    @EnvironmentObject var store: SessionStore

    var body: some View {
        if store.sessions.isEmpty && store.asks.isEmpty {
            ConnectAgents()
        } else {
            ScrollView(.vertical, showsIndicators: false) {
                VStack(spacing: 8) {
                    ForEach(store.asks) { ask in
                        AskCard(ask: ask, session: store.sessions.first { $0.id == ask.sessionID })
                            .transition(.asymmetric(insertion: .push(from: .top).combined(with: .opacity),
                                                    removal: .scale(scale: 0.9).combined(with: .opacity)))
                    }
                    ForEach(Array(store.sessions.enumerated()), id: \.element.id) { i, s in
                        SessionRow(session: s).appearIn(order: i)
                    }
                }
                .animation(Motion.snappy, value: store.asks.map(\.id))
                .animation(Motion.snappy, value: store.sessions.map(\.id))
            }
        }
    }
}

/// Shown until a session reports in: one-click hook setup for each agent.
struct ConnectAgents: View {
    @Local private var refresh = 0

    var body: some View {
        VStack(spacing: 12) {
            VStack(spacing: 4) {
                Text("Connect your coding agents").font(.system(size: 13, weight: .semibold))
                Text("Live status, last replies, and Allow / Deny right here in the notch.")
                    .font(.system(size: 11)).foregroundStyle(Palette.dim)
            }
            HStack(spacing: 10) {
                ForEach(AgentKind.allCases) { agent in
                    let installed = HookInstaller.isInstalled(agent)
                    VStack(spacing: 8) {
                        Image(systemName: agent.icon).font(.system(size: 18, weight: .semibold))
                            .foregroundStyle(agent.color)
                        Text(agent.name).font(.system(size: 12, weight: .semibold))
                        if installed {
                            Label("Connected", systemImage: "checkmark.circle.fill")
                                .font(.system(size: 11, weight: .semibold)).foregroundStyle(Palette.done)
                        } else {
                            Button("Install hooks") {
                                try? HookInstaller.install(agent)
                                withAnimation(Motion.bouncy) { refresh += 1 }
                            }
                            .buttonStyle(PillButton(color: agent.color, filled: true))
                        }
                        Text(agent == .codex ? "~/.codex/hooks.json" : "~/.claude/settings.json")
                            .font(.system(size: 9.5, design: .monospaced)).foregroundStyle(Palette.dim)
                    }
                    .padding(12)
                    .frame(width: 200)
                    .background(RoundedRectangle(cornerRadius: 14).fill(Palette.faint))
                    .id("\(agent.rawValue)\(refresh)")
                }
            }
            Text("A backup of each file is kept. New sessions report in once hooks are installed.")
                .font(.system(size: 10)).foregroundStyle(Palette.dim)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

struct AskCard: View {
    let ask: PermissionAsk
    let session: CodingSession?
    @EnvironmentObject var store: SessionStore

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                PulsingIcon(name: "hand.raised.fill", color: Palette.agent).font(.system(size: 11))
                if let s = session { AgentBadge(agent: s.agent) }
                Text(session?.project ?? "Agent").font(.system(size: 12, weight: .bold))
                Text("wants to").font(.system(size: 12)).foregroundStyle(Palette.dim)
                Text(ask.summary).font(.system(size: 12, weight: .semibold)).lineLimit(1)
                Spacer()
                Text(ask.created.ago).font(.system(size: 10)).foregroundStyle(Palette.dim)
            }
            if !ask.detail.isEmpty {
                Text(ask.detail)
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(.white.opacity(0.8))
                    .lineLimit(3)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(8)
                    .background(RoundedRectangle(cornerRadius: 8).fill(Color.white.opacity(0.06)))
            }
            HStack(spacing: 8) {
                Button("Terminal") {
                    if let s = session { store.focus(s) }
                    store.answer(ask, with: nil)
                }
                .buttonStyle(PillButton(color: .white))
                .help("Answer in the agent's own window instead")
                Spacer()
                Button("Deny") { store.answer(ask, with: .deny) }
                    .buttonStyle(PillButton(color: Palette.focus))
                    .keyboardShortcut(.escape, modifiers: [])
                Button("Allow") { store.answer(ask, with: .allow) }
                    .buttonStyle(PillButton(color: Palette.done, filled: true))
                    .keyboardShortcut(.return, modifiers: [])
            }
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 14).fill(Palette.agent.opacity(0.1)))
        .overlay(GlowBorder(color: Palette.agent, corner: 14))
    }
}

struct SessionRow: View {
    let session: CodingSession
    @EnvironmentObject var store: SessionStore
    @Local private var hover = false

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            StateDot(session: session).padding(.top, 2)

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(session.project).font(.system(size: 12, weight: .semibold))
                    AgentBadge(agent: session.agent)
                    Text(session.state.label)
                        .font(.system(size: 10, weight: .medium))
                        .padding(.horizontal, 6).padding(.vertical, 1.5)
                        .background(Capsule().fill(session.stateColor.opacity(0.18)))
                        .foregroundStyle(session.stateColor)
                        .contentTransition(.interpolate)
                    Spacer()
                    if session.state == .working {
                        TimelineView(.periodic(from: .now, by: 1)) { ctx in
                            Text(Self.duration(ctx.date.timeIntervalSince(session.started)))
                                .font(.system(size: 10).monospacedDigit()).foregroundStyle(Palette.dim)
                        }
                    } else {
                        Text(session.updated.ago).font(.system(size: 10)).foregroundStyle(Palette.dim)
                    }
                    if hover {
                        Button { withAnimation(Motion.snappy) { store.dismiss(session) } } label: {
                            Image(systemName: "xmark").font(.system(size: 9, weight: .bold))
                        }
                        .buttonStyle(.plain).foregroundStyle(Palette.dim)
                        .transition(.scale.combined(with: .opacity))
                    }
                }
                if let line = subtitle {
                    Text(line).font(.system(size: 11)).foregroundStyle(.white.opacity(0.72)).lineLimit(2)
                        .shimmer(active: session.state == .working)
                        .id(line)
                        .transition(.push(from: .bottom).combined(with: .opacity))
                }
                if let prompt = session.lastPrompt, session.state == .working {
                    Text("› \(prompt)").font(.system(size: 10.5)).foregroundStyle(Palette.dim).lineLimit(1)
                }
            }
            .animation(Motion.snappy, value: subtitle)
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 12).fill(hover ? Color.white.opacity(0.09) : Palette.faint))
        .contentShape(Rectangle())
        .onHover { h in withAnimation(.easeOut(duration: 0.12)) { hover = h } }
        .onTapGesture { store.focus(session) }
        .help("Show the agent's window")
    }

    private var subtitle: String? {
        switch session.state {
        case .done: session.lastMessage ?? session.lastPrompt
        case .idle: session.lastMessage ?? "Ready"
        default: session.activity
        }
    }

    static func duration(_ t: TimeInterval) -> String {
        let s = max(0, Int(t))
        return s < 60 ? "\(s)s" : "\(s / 60)m \(s % 60)s"
    }
}

struct StateDot: View {
    let session: CodingSession
    var body: some View {
        ZStack {
            if session.state == .working {
                SpinningSpark(color: session.agent.color).font(.system(size: 11))
            } else if session.state == .permission {
                PulsingIcon(name: "circle.fill", color: Palette.agent).font(.system(size: 7))
            } else {
                Circle().fill(session.stateColor).frame(width: 7, height: 7)
            }
        }
        .frame(width: 14, height: 14)
    }
}

struct AgentBadge: View {
    let agent: AgentKind
    var body: some View {
        Text(agent.short)
            .font(.system(size: 9, weight: .bold, design: .rounded))
            .padding(.horizontal, 5).padding(.vertical, 1.5)
            .background(Capsule().fill(agent.color.opacity(0.16)))
            .foregroundStyle(agent.color)
    }
}

extension AgentKind {
    var color: Color { self == .claude ? Palette.agent : Palette.codex }
}

extension CodingSession {
    var stateColor: Color {
        switch state {
        case .working, .permission: Palette.agent
        case .waiting: Palette.info
        case .done: Palette.done
        case .idle: Palette.dim
        }
    }
}
