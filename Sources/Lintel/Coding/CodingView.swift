import SwiftUI

struct CodingView: View {
    @EnvironmentObject var store: SessionStore
    @Local private var hooksInstalled = HookInstaller.isInstalled

    var body: some View {
        if store.sessions.isEmpty && store.asks.isEmpty {
            empty
        } else {
            ScrollView(.vertical, showsIndicators: false) {
                VStack(spacing: 8) {
                    ForEach(store.asks) { ask in
                        AskCard(ask: ask, session: store.sessions.first { $0.id == ask.sessionID })
                    }
                    ForEach(store.sessions) { s in SessionRow(session: s) }
                }
            }
        }
    }

    private var empty: some View {
        VStack(spacing: 10) {
            Image(systemName: "sparkles").font(.system(size: 24)).foregroundStyle(Palette.agent)
            if hooksInstalled {
                Text("No agents running").font(.system(size: 13, weight: .semibold))
                Text("Start `claude` in any terminal. Sessions, status and approvals show up here.")
                    .font(.system(size: 11)).foregroundStyle(Palette.dim).multilineTextAlignment(.center)
            } else {
                Text("Connect Claude Code").font(.system(size: 13, weight: .semibold))
                Text("Adds hooks to ~/.claude/settings.json so sessions report here. A backup is kept.")
                    .font(.system(size: 11)).foregroundStyle(Palette.dim).multilineTextAlignment(.center)
                Button("Install hooks") {
                    try? HookInstaller.install()
                    hooksInstalled = HookInstaller.isInstalled
                }
                .buttonStyle(PillButton(color: Palette.agent, filled: true))
            }
        }
        .frame(maxWidth: 360)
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
                Text(session?.project ?? "Claude").font(.system(size: 12, weight: .bold))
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
                .help("Answer in the terminal instead")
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
        .background(RoundedRectangle(cornerRadius: 14).fill(Palette.agent.opacity(0.12)))
        .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(Palette.agent.opacity(0.35), lineWidth: 1))
    }
}

struct SessionRow: View {
    let session: CodingSession
    @EnvironmentObject var store: SessionStore
    @Local private var hover = false

    private var color: Color {
        switch session.state {
        case .working: Palette.agent
        case .permission: Palette.agent
        case .waiting: Palette.info
        case .done: Palette.done
        case .idle: Palette.dim
        }
    }

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            ZStack {
                if session.state == .working { SpinningSpark().font(.system(size: 12)) }
                else { Circle().fill(color).frame(width: 7, height: 7).padding(.top, 2) }
            }
            .frame(width: 14, height: 14)

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(session.project).font(.system(size: 12, weight: .semibold))
                    Text(session.state.label)
                        .font(.system(size: 10, weight: .medium))
                        .padding(.horizontal, 6).padding(.vertical, 1.5)
                        .background(Capsule().fill(color.opacity(0.18)))
                        .foregroundStyle(color)
                    Spacer()
                    Text(session.updated.ago).font(.system(size: 10)).foregroundStyle(Palette.dim)
                    if hover {
                        Button { store.dismiss(session) } label: { Image(systemName: "xmark").font(.system(size: 9, weight: .bold)) }
                            .buttonStyle(.plain).foregroundStyle(Palette.dim)
                    }
                }
                if let line = subtitle {
                    Text(line).font(.system(size: 11)).foregroundStyle(.white.opacity(0.72)).lineLimit(2)
                }
                if let prompt = session.lastPrompt, session.state == .working {
                    Text("› \(prompt)").font(.system(size: 10.5)).foregroundStyle(Palette.dim).lineLimit(1)
                }
            }
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 12).fill(hover ? Color.white.opacity(0.09) : Palette.faint))
        .contentShape(Rectangle())
        .onHover { hover = $0 }
        .onTapGesture { store.focus(session) }
        .help("Show the terminal")
    }

    private var subtitle: String? {
        switch session.state {
        case .done: session.lastMessage ?? session.lastPrompt
        case .idle: session.lastMessage ?? "Ready"
        default: session.activity
        }
    }
}

struct PillButton: ButtonStyle {
    var color: Color
    var filled = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 11.5, weight: .semibold, design: .rounded))
            .padding(.horizontal, 12).padding(.vertical, 5)
            .background(Capsule().fill(filled ? color : color.opacity(0.14)))
            .foregroundStyle(filled ? Color.black : color)
            .opacity(configuration.isPressed ? 0.7 : 1)
            .contentShape(Capsule())
    }
}
