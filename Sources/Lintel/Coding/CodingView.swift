import SwiftUI

/// UI state for the Agents tab, shared so other places (menu bar, dashboard) can open the launcher.
@MainActor
final class AgentsPanel: ObservableObject {
    static let shared = AgentsPanel()

    @Published var showLauncher = false
    @Published var kind: Launcher.Kind = .new
    @Published var agent: AgentKind = AgentKind(rawValue: UserDefaults.standard.string(forKey: "launcher.agent") ?? "") ?? .claude
    @Published var prompt = ""
    @Published var folder = ""
    @Published var mode: Launcher.Mode = Launcher.Mode(rawValue: UserDefaults.standard.string(forKey: "launcher.mode") ?? "") ?? .terminal
    @Published var error: String?
    @Published var collapsed = Set<String>()
    /// Briefly highlights a row that just launched.
    @Published var flash: String?

    func openNew() {
        kind = .new
        prompt = ""
        error = nil
        if folder.isEmpty { folder = Launcher.shared.folders(including: SessionStore.shared.sessions).first ?? "" }
        withAnimation(Motion.open) { showLauncher = true }
    }

    func openBranch(of s: CodingSession) {
        kind = .branch(parentID: s.id)
        agent = s.agent
        folder = s.cwd
        prompt = ""
        error = nil
        withAnimation(Motion.open) { showLauncher = true }
    }

    func openMessage(to s: CodingSession) {
        kind = .message(sessionID: s.id)
        agent = .codex
        folder = s.cwd
        prompt = ""
        error = nil
        withAnimation(Motion.open) { showLauncher = true }
    }

    func close() { withAnimation(Motion.snappy) { showLauncher = false } }

    func launch() {
        let mode: Launcher.Mode = { if case .message = kind { return .background } else { return self.mode } }()
        do {
            try Launcher.shared.launch(.init(agent: agent, prompt: prompt, folder: folder, mode: mode, kind: kind))
            UserDefaults.standard.set(agent.rawValue, forKey: "launcher.agent")
            UserDefaults.standard.set(self.mode.rawValue, forKey: "launcher.mode")
            Sound.play(.ask)
            if case .branch(let parent) = kind { flash = parent; collapsed.remove(parent) }
            close()
        } catch {
            withAnimation(Motion.snappy) { self.error = error.localizedDescription }
        }
    }

    func toggle(_ id: String) {
        withAnimation(Motion.snappy) {
            if collapsed.contains(id) { collapsed.remove(id) } else { collapsed.insert(id) }
        }
    }
}

struct CodingView: View {
    @EnvironmentObject var store: SessionStore
    @ObservedObject var panel = AgentsPanel.shared

    var body: some View {
        ZStack(alignment: .top) {
            if panel.showLauncher {
                LauncherView()
                    .transition(.asymmetric(insertion: .move(edge: .top).combined(with: .opacity).combined(with: .blurIn),
                                            removal: .move(edge: .top).combined(with: .opacity)))
            } else if store.sessions.isEmpty && store.asks.isEmpty {
                ConnectAgents().transition(.opacity)
            } else {
                VStack(spacing: 8) {
                    toolbar
                    ScrollView(.vertical, showsIndicators: false) {
                        VStack(spacing: 8) {
                            ForEach(store.asks) { ask in
                                AskCard(ask: ask, session: store.sessions.first { $0.id == ask.sessionID })
                                    .transition(.asymmetric(insertion: .push(from: .top).combined(with: .opacity),
                                                            removal: .scale(scale: 0.9).combined(with: .opacity)))
                            }
                            ForEach(Array(store.roots.enumerated()), id: \.element.id) { i, s in
                                SessionTree(root: s).appearIn(order: i)
                            }
                        }
                        .animation(Motion.snappy, value: store.asks.map(\.id))
                        .animation(Motion.snappy, value: store.sessions.map(\.id))
                    }
                }
                .transition(.opacity)
            }
        }
        .animation(Motion.snappy, value: panel.showLauncher)
    }

    private var toolbar: some View {
        let running = store.sessions.filter { $0.state == .working || $0.state == .permission }.count
        let subs = store.sessions.reduce(0) { $0 + $1.activeSubagents }
        return HStack(spacing: 8) {
            Text("\(running) running")
                .contentTransition(.numericText())
            if subs > 0 {
                Text("·")
                Label("\(subs) subagent\(subs == 1 ? "" : "s")", systemImage: "arrow.triangle.branch")
                    .contentTransition(.numericText())
            }
            Spacer()
            Button { panel.openNew() } label: { Label("New agent", systemImage: "plus") }
                .buttonStyle(PillButton(color: Palette.agent, filled: true))
                .keyboardShortcut("n", modifiers: .command)
        }
        .font(.system(size: 11, weight: .semibold))
        .foregroundStyle(Palette.dim)
        .animation(Motion.snappy, value: running)
        .animation(Motion.snappy, value: subs)
    }
}

// MARK: Tree

/// One flattened row of a session's tree.
private struct TreeRow: Identifiable {
    enum Node { case sub(Subagent, parent: CodingSession), session(CodingSession) }
    let node: Node
    let depth: Int
    /// For each ancestor level: does a sibling continue below (draw the vertical line)?
    let guides: [Bool]
    let isLast: Bool

    var id: String {
        switch node {
        case .sub(let a, let p): "\(p.id)/\(a.id)"
        case .session(let s): s.id
        }
    }
}

struct SessionTree: View {
    let root: CodingSession
    @EnvironmentObject var store: SessionStore
    @ObservedObject var panel = AgentsPanel.shared
    @Local private var glow = false

    var body: some View {
        let rows = flatten(root, depth: 1, guides: [])
        let expanded = !panel.collapsed.contains(root.id)
        VStack(alignment: .leading, spacing: 0) {
            SessionHeader(session: root, childCount: rows.count, expanded: expanded)
            if expanded && !rows.isEmpty {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(Array(rows.enumerated()), id: \.element.id) { i, row in
                        TreeRowView(row: row).appearIn(order: i)
                    }
                }
                .padding(.top, 6)
                .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 12).fill(Palette.faint))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(root.agent.color.opacity(glow ? 0.8 : 0), lineWidth: 1.2))
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .animation(Motion.snappy, value: rows.map(\.id))
        .onChange(of: panel.flash) { _, id in
            guard id == root.id else { return }
            withAnimation(.easeOut(duration: 0.25)) { glow = true }
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.4) {
                withAnimation(.easeOut(duration: 0.6)) { glow = false }
                panel.flash = nil
            }
        }
    }

    private func flatten(_ s: CodingSession, depth: Int, guides: [Bool]) -> [TreeRow] {
        var items: [(Date, TreeRow.Node)] = s.subagents.map { ($0.started, .sub($0, parent: s)) }
        items += store.children(of: s.id).map { ($0.started, .session($0)) }
        items.sort { $0.0 < $1.0 }
        var out: [TreeRow] = []
        for (i, item) in items.enumerated() {
            let last = i == items.count - 1
            out.append(TreeRow(node: item.1, depth: depth, guides: guides, isLast: last))
            if case .session(let child) = item.1, !panel.collapsed.contains(child.id) {
                out += flatten(child, depth: depth + 1, guides: guides + [!last])
            }
        }
        return out
    }
}

/// The root line of a tree: project, agent, state, live activity and actions.
struct SessionHeader: View {
    let session: CodingSession
    let childCount: Int
    let expanded: Bool
    @EnvironmentObject var store: SessionStore
    @ObservedObject var panel = AgentsPanel.shared
    @ObservedObject var launcher = Launcher.shared
    @Local private var hover = false

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            StateDot(state: session.state, color: session.agent.color).padding(.top, 2)
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(session.project).font(.system(size: 12, weight: .semibold))
                    AgentBadge(agent: session.agent)
                    if session.background { Tag(text: "Background", icon: "moon.stars", color: Palette.info) }
                    StateTag(state: session.state)
                    if childCount > 0 {
                        Button { panel.toggle(session.id) } label: {
                            HStack(spacing: 3) {
                                Image(systemName: "chevron.right").font(.system(size: 8, weight: .bold))
                                    .rotationEffect(.degrees(expanded ? 90 : 0))
                                Text("\(childCount)")
                            }
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(Palette.dim)
                            .padding(.horizontal, 6).padding(.vertical, 1.5)
                            .background(Capsule().fill(Color.white.opacity(0.08)))
                        }
                        .buttonStyle(PressStyle())
                        .help(expanded ? "Collapse" : "Show subagents")
                    }
                    Spacer()
                    if hover { actions.transition(.opacity.combined(with: .scale(scale: 0.9, anchor: .trailing))) }
                    else { Elapsed(session: session) }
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
        .contentShape(Rectangle())
        .onHover { h in withAnimation(.easeOut(duration: 0.14)) { hover = h } }
        .onTapGesture { store.focus(session) }
        .help(session.background ? "Open the run's log" : "Show the agent's window")
    }

    @ViewBuilder private var actions: some View {
        HStack(spacing: 4) {
            IconAction(icon: "arrow.triangle.branch", help: "New subagent from this session") { panel.openBranch(of: session) }
            if session.agent == .codex && session.state != .stopped {
                IconAction(icon: "text.bubble", help: "Send a message to this session") { panel.openMessage(to: session) }
            }
            if launcher.isRunning(session.launchID) {
                IconAction(icon: "stop.fill", help: "Stop this run", tint: Palette.focus) { Launcher.shared.stop(launchID: session.launchID) }
            }
            IconAction(icon: "xmark", help: "Remove from list") { withAnimation(Motion.snappy) { store.dismiss(session) } }
        }
    }

    private var subtitle: String? {
        switch session.state {
        case .done, .stopped: session.lastMessage ?? session.lastPrompt
        case .idle: session.lastMessage ?? "Ready"
        default: session.activity
        }
    }
}

private struct TreeRowView: View {
    let row: TreeRow
    @EnvironmentObject var store: SessionStore
    @ObservedObject var panel = AgentsPanel.shared
    @ObservedObject var launcher = Launcher.shared
    @Local private var hover = false

    var body: some View {
        HStack(alignment: .top, spacing: 0) {
            TreeGuides(guides: row.guides, isLast: row.isLast)
            content
                .padding(.vertical, 5)
                .padding(.horizontal, 6)
                .background(RoundedRectangle(cornerRadius: 8).fill(hover ? Color.white.opacity(0.06) : .clear))
        }
        .fixedSize(horizontal: false, vertical: true)
        .onHover { h in withAnimation(.easeOut(duration: 0.12)) { hover = h } }
    }

    @ViewBuilder private var content: some View {
        switch row.node {
        case .sub(let a, _):
            HStack(alignment: .top, spacing: 8) {
                StateDot(state: a.state, color: Palette.info).padding(.top, 1)
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(a.title).font(.system(size: 11.5, weight: .semibold)).lineLimit(1)
                        Tag(text: a.type, icon: "cpu", color: Palette.info)
                        Spacer()
                        Text(SessionHeader.duration(from: a.started, to: a.finished))
                            .font(.system(size: 10).monospacedDigit()).foregroundStyle(Palette.dim)
                    }
                    if let line = a.state == .done ? a.lastMessage : a.activity {
                        Text(line).font(.system(size: 10.5)).foregroundStyle(Palette.dim).lineLimit(1)
                            .shimmer(active: a.state == .working)
                    }
                }
            }
        case .session(let s):
            HStack(alignment: .top, spacing: 8) {
                StateDot(state: s.state, color: s.agent.color).padding(.top, 1)
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(s.lastPrompt ?? "Branch").font(.system(size: 11.5, weight: .semibold)).lineLimit(1)
                        Tag(text: "Branch", icon: "arrow.triangle.branch", color: s.agent.color)
                        if s.background { Tag(text: "Background", icon: "moon.stars", color: Palette.info) }
                        Spacer()
                        if hover {
                            HStack(spacing: 4) {
                                IconAction(icon: "arrow.triangle.branch", help: "Branch again") { panel.openBranch(of: s) }
                                if launcher.isRunning(s.launchID) {
                                    IconAction(icon: "stop.fill", help: "Stop", tint: Palette.focus) { Launcher.shared.stop(launchID: s.launchID) }
                                }
                            }
                            .transition(.opacity)
                        } else {
                            Text(SessionHeader.duration(from: s.started, to: s.finished))
                                .font(.system(size: 10).monospacedDigit()).foregroundStyle(Palette.dim)
                        }
                    }
                    let line = (s.state == .done || s.state == .stopped) ? s.lastMessage : s.activity
                    if let line {
                        Text(line).font(.system(size: 10.5)).foregroundStyle(Palette.dim).lineLimit(1)
                            .shimmer(active: s.state == .working)
                    }
                }
            }
            .contentShape(Rectangle())
            .onTapGesture { store.focus(s) }
        }
    }
}

/// Draws the ├ └ │ connectors to the left of a tree row.
private struct TreeGuides: View {
    let guides: [Bool]
    let isLast: Bool
    private let step: CGFloat = 16
    private let color = Color.white.opacity(0.18)

    var body: some View {
        HStack(spacing: 0) {
            ForEach(Array(guides.enumerated()), id: \.offset) { _, continues in
                Rectangle().fill(continues ? color : .clear).frame(width: 1.2).frame(width: step)
            }
            GeometryReader { geo in
                Path { p in
                    let x = step / 2
                    p.move(to: CGPoint(x: x, y: 0))
                    p.addLine(to: CGPoint(x: x, y: isLast ? 14 : geo.size.height))
                    p.move(to: CGPoint(x: x, y: 14))
                    p.addQuadCurve(to: CGPoint(x: step, y: 14 + 0), control: CGPoint(x: x, y: 14))
                    p.addLine(to: CGPoint(x: step + 2, y: 14))
                }
                .stroke(color, style: StrokeStyle(lineWidth: 1.2, lineCap: .round))
            }
            .frame(width: step + 2)
        }
        .frame(maxHeight: .infinity, alignment: .top)
        .padding(.leading, 4)
    }
}

// MARK: Launcher

struct LauncherView: View {
    @ObservedObject var panel = AgentsPanel.shared
    @EnvironmentObject var store: SessionStore
    @EnvironmentObject var model: NotchModel
    @FocusState private var promptFocused: Bool

    private var parent: CodingSession? {
        switch panel.kind {
        case .branch(let id), .message(let id): store.sessions.first { $0.id == id }
        case .new: nil
        }
    }

    private var isMessage: Bool { if case .message = panel.kind { return true } else { return false } }
    private var isBranch: Bool { if case .branch = panel.kind { return true } else { return false } }

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 8) {
                Image(systemName: isMessage ? "text.bubble.fill" : isBranch ? "arrow.triangle.branch" : "sparkles")
                    .foregroundStyle(panel.agent.color)
                    .symbolEffect(.bounce, value: panel.showLauncher)
                Text(title).font(.system(size: 13, weight: .bold)).lineLimit(1)
                Spacer()
                if !isBranch && !isMessage {
                    ForEach(AgentKind.allCases) { a in
                        let on = panel.agent == a
                        Button { withAnimation(Motion.snappy) { panel.agent = a } } label: {
                            Label(a.short, systemImage: a.icon)
                                .font(.system(size: 11, weight: .semibold, design: .rounded))
                                .padding(.horizontal, 10).padding(.vertical, 4)
                                .background(Capsule().fill(on ? a.color : Color.white.opacity(0.08)))
                                .foregroundStyle(on ? Color.black : Palette.dim)
                        }
                        .buttonStyle(PressStyle())
                    }
                }
            }

            ZStack(alignment: .topLeading) {
                TextEditor(text: $panel.prompt)
                    .font(.system(size: 12.5))
                    .scrollContentBackground(.hidden)
                    .focused($promptFocused)
                    .padding(6)
                if panel.prompt.isEmpty {
                    Text(placeholder).font(.system(size: 12.5)).foregroundStyle(Palette.dim)
                        .padding(.horizontal, 11).padding(.vertical, 6).allowsHitTesting(false)
                }
            }
            .frame(height: 84)
            .background(RoundedRectangle(cornerRadius: 10).fill(Palette.faint))
            .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(panel.agent.color.opacity(promptFocused ? 0.6 : 0.15), lineWidth: 1))
            .animation(Motion.snappy, value: promptFocused)

            HStack(spacing: 8) {
                folderControl
                Spacer()
                if !isMessage {
                    ForEach(Launcher.Mode.allCases) { m in
                        let on = panel.mode == m
                        Button { withAnimation(Motion.snappy) { panel.mode = m } } label: {
                            Label(m.title, systemImage: m.icon)
                                .font(.system(size: 10.5, weight: .semibold))
                                .padding(.horizontal, 8).padding(.vertical, 3.5)
                                .background(Capsule().fill(on ? Color.white.opacity(0.18) : .clear))
                                .foregroundStyle(on ? .white : Palette.dim)
                        }
                        .buttonStyle(PressStyle())
                        .help(m == .terminal ? "Opens a Terminal window you can talk to" : "Runs headless; follow it here, read the log when done")
                    }
                }
            }

            HStack(spacing: 8) {
                if let err = panel.error {
                    Label(err, systemImage: "exclamationmark.triangle.fill")
                        .font(.system(size: 10.5)).foregroundStyle(Palette.focus).lineLimit(2)
                        .transition(.push(from: .bottom).combined(with: .opacity))
                } else {
                    Text(hint).font(.system(size: 10)).foregroundStyle(Palette.dim).lineLimit(2)
                }
                Spacer()
                Button("Cancel") { panel.close() }
                    .buttonStyle(PillButton(color: .white))
                    .keyboardShortcut(.escape, modifiers: [])
                Button { panel.launch() } label: {
                    Label(isMessage ? "Send" : "Launch", systemImage: isMessage ? "paperplane.fill" : "arrow.up.forward")
                }
                .buttonStyle(PillButton(color: panel.agent.color, filled: true))
                .keyboardShortcut(.return, modifiers: .command)
                .disabled(panel.prompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .onAppear {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { promptFocused = true }
        }
        .onChange(of: promptFocused) { _, f in model.editing = f }
        .onDisappear { model.editing = false }
    }

    private var title: String {
        switch panel.kind {
        case .new: "New agent"
        case .branch: "New subagent of \(parent?.project ?? "session")"
        case .message: "Message \(parent?.project ?? "session")"
        }
    }

    private var placeholder: String {
        switch panel.kind {
        case .new: "What should the agent do?"
        case .branch: "What should the subagent take on? It starts with the parent's full conversation."
        case .message: "Message to queue for this Codex session…"
        }
    }

    private var hint: String {
        switch panel.kind {
        case .new: "⌘↩ to launch. Approvals come to the notch."
        case .branch: "Branches the conversation; the parent keeps going untouched."
        case .message: "Codex picks it up at its next turn."
        }
    }

    @ViewBuilder private var folderControl: some View {
        if isBranch || isMessage {
            Label((panel.folder as NSString).abbreviatingWithTildeInPath, systemImage: "folder")
                .font(.system(size: 10.5)).foregroundStyle(Palette.dim).lineLimit(1)
        } else {
            Menu {
                ForEach(Launcher.shared.folders(including: store.sessions), id: \.self) { f in
                    Button((f as NSString).abbreviatingWithTildeInPath) { panel.folder = f }
                }
                Divider()
                Button("Choose…") { chooseFolder() }
            } label: {
                Label(panel.folder.isEmpty ? "Choose a folder" : (panel.folder as NSString).lastPathComponent, systemImage: "folder.fill")
                    .font(.system(size: 11, weight: .semibold))
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
            .help(panel.folder)
        }
    }

    private func chooseFolder() {
        model.editing = true
        let p = NSOpenPanel()
        p.canChooseDirectories = true
        p.canChooseFiles = false
        p.prompt = "Use Folder"
        p.directoryURL = panel.folder.isEmpty ? nil : URL(fileURLWithPath: panel.folder)
        NSApp.activate(ignoringOtherApps: true)
        if p.runModal() == .OK, let url = p.url { panel.folder = url.path }
    }
}

// MARK: Connect

/// Shown until a session reports in: hook setup per agent, or a quick way to start one.
struct ConnectAgents: View {
    @Local private var refresh = 0

    var body: some View {
        let allConnected = AgentKind.allCases.allSatisfy(HookInstaller.isInstalled)
        VStack(spacing: 12) {
            VStack(spacing: 4) {
                Text(allConnected ? "No agents running" : "Connect your coding agents").font(.system(size: 13, weight: .semibold))
                Text("Live status, subagent trees, and Allow / Deny right here in the notch.")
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
                    }
                    .padding(12)
                    .frame(width: 180)
                    .background(RoundedRectangle(cornerRadius: 14).fill(Palette.faint))
                    .id("\(agent.rawValue)\(refresh)")
                }
            }
            Button { AgentsPanel.shared.openNew() } label: { Label("Start an agent", systemImage: "plus") }
                .buttonStyle(PillButton(color: Palette.agent, filled: true))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

// MARK: Permission card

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
                if let sub = ask.subagentTitle {
                    Image(systemName: "arrow.triangle.branch").font(.system(size: 9)).foregroundStyle(Palette.dim)
                    Text(sub).font(.system(size: 11.5, weight: .semibold)).foregroundStyle(Palette.info).lineLimit(1)
                }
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
                Button(session?.background == true ? "Skip" : "Terminal") {
                    if let s = session, !s.background { store.focus(s) }
                    store.answer(ask, with: nil)
                }
                .buttonStyle(PillButton(color: .white))
                .help("Answer in the agent's own window instead")
                Spacer()
                Button("Deny") { store.answer(ask, with: .deny) }
                    .buttonStyle(PillButton(color: Palette.focus))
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

// MARK: Small pieces

struct Elapsed: View {
    let session: CodingSession
    var body: some View {
        if session.state == .working || session.state == .permission {
            TimelineView(.periodic(from: .now, by: 1)) { _ in
                Text(SessionHeader.duration(from: session.started, to: nil))
                    .font(.system(size: 10).monospacedDigit()).foregroundStyle(Palette.dim)
            }
        } else {
            Text(session.updated.ago).font(.system(size: 10)).foregroundStyle(Palette.dim)
        }
    }
}

extension SessionHeader {
    static func duration(from start: Date, to end: Date?) -> String {
        let s = max(0, Int((end ?? Date()).timeIntervalSince(start)))
        if s == 0 { return "<1s" }
        return s < 60 ? "\(s)s" : "\(s / 60)m \(s % 60)s"
    }
}

struct IconAction: View {
    let icon: String
    let help: String
    var tint: Color = .white
    let action: () -> Void

    var body: some View {
        PressButton(action: action) {
            Image(systemName: icon).font(.system(size: 9.5, weight: .bold))
                .frame(width: 22, height: 20)
                .background(RoundedRectangle(cornerRadius: 6).fill(tint.opacity(0.14)))
                .foregroundStyle(tint == .white ? Color.white.opacity(0.85) : tint)
        }
        .help(help)
    }
}

struct Tag: View {
    let text: String
    let icon: String
    let color: Color
    var body: some View {
        Label(text, systemImage: icon)
            .labelStyle(.titleAndIcon)
            .font(.system(size: 9, weight: .bold, design: .rounded))
            .padding(.horizontal, 5).padding(.vertical, 1.5)
            .background(Capsule().fill(color.opacity(0.14)))
            .foregroundStyle(color)
            .lineLimit(1)
    }
}

struct StateTag: View {
    let state: RunState
    var body: some View {
        Text(state.label)
            .font(.system(size: 10, weight: .medium))
            .padding(.horizontal, 6).padding(.vertical, 1.5)
            .background(Capsule().fill(state.color.opacity(0.18)))
            .foregroundStyle(state.color)
            .contentTransition(.interpolate)
    }
}

struct StateDot: View {
    let state: RunState
    let color: Color
    var body: some View {
        ZStack {
            if state == .working {
                SpinningSpark(color: color).font(.system(size: 11))
            } else if state == .permission {
                PulsingIcon(name: "circle.fill", color: Palette.agent).font(.system(size: 7))
            } else {
                Circle().fill(state.color).frame(width: 7, height: 7)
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

extension RunState {
    var color: Color {
        switch self {
        case .working, .permission: Palette.agent
        case .waiting: Palette.info
        case .done: Palette.done
        case .idle, .stopped: Palette.dim
        }
    }
}

extension CodingSession {
    var stateColor: Color { state.color }
}
