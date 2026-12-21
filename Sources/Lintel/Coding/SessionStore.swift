import AppKit
import Combine

struct PermissionAsk: Identifiable {
    let id = UUID()
    let sessionID: String
    /// Set when the request came from inside a subagent.
    var subagentTitle: String?
    let tool: String
    let summary: String
    let detail: String
    let created = Date()
    fileprivate let fd: Int32
    fileprivate var watcher: DispatchSourceRead?
}

enum RunState: String {
    case working, permission, waiting, done, idle, stopped

    var label: String {
        switch self {
        case .working: "Working"
        case .permission: "Needs approval"
        case .waiting: "Waiting for you"
        case .done: "Done"
        case .idle: "Idle"
        case .stopped: "Stopped"
        }
    }
}

/// A subagent an agent spawned on its own (Claude's Task/Agent tool, Codex sub-agents).
struct Subagent: Identifiable, Equatable {
    let id: String
    var type: String
    var title: String
    var state: RunState = .working
    var activity: String?
    var lastMessage: String?
    var toolCount = 0
    var started = Date()
    var finished: Date?
}

struct CodingSession: Identifiable {
    typealias State = RunState

    let id: String
    var agent: AgentKind = .claude
    var cwd: String
    var state: State = .idle
    var lastPrompt: String?
    var lastMessage: String?
    var activity: String?
    var transcriptPath: String?
    var terminalBundleID: String?
    var started = Date()
    var finished: Date?
    var toolCount = 0
    var updated = Date()
    /// Session this one was branched from (launched from the notch as a subagent).
    var parentID: String?
    /// Set when Lintel started this session; lets the notch stop background runs.
    var launchID: String?
    var background = false
    var subagents: [Subagent] = []
    /// Descriptions of subagents the session asked for but that haven't started yet.
    var pendingDelegations: [(type: String, title: String)] = []

    var project: String {
        let name = (cwd as NSString).lastPathComponent
        return name.isEmpty ? "Session" : name
    }

    var activeSubagents: Int { subagents.filter { $0.state == .working || $0.state == .permission }.count }
}

@MainActor
final class SessionStore: ObservableObject {
    static let shared = SessionStore()

    @Published private(set) var sessions: [CodingSession] = []
    @Published private(set) var asks: [PermissionAsk] = []
    /// Bumped whenever something wants the user's attention (the notch pops open).
    @Published private(set) var attention = 0

    private var server: HookServer?
    private var pruneTimer: Timer?

    var needsAttention: Bool { !asks.isEmpty }
    var workingCount: Int { sessions.filter { $0.state == .working }.count }

    func start() {
        server = HookServer { [weak self] in self?.receive($0) }
        server?.start()
        pruneTimer = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.prune() }
        }
    }

    func stop() {
        for ask in asks { answer(ask, with: nil) }
        server?.stop()
    }

    // MARK: Tree

    /// Sessions with no (known) parent, in display order.
    var roots: [CodingSession] {
        let ids = Set(sessions.map(\.id))
        return sessions.filter { $0.parentID == nil || !ids.contains($0.parentID!) }
    }

    func children(of id: String) -> [CodingSession] {
        sessions.filter { $0.parentID == id }.sorted { $0.started < $1.started }
    }

    // MARK: Events

    private func receive(_ e: HookServer.Incoming) {
        let p = e.payload
        EventLog.write(p, env: e.env)
        guard let event = p["hook_event_name"] as? String,
              let sid = p["session_id"] as? String else {
            if e.fd >= 0 { close(e.fd) }
            return
        }
        var s = sessions.first(where: { $0.id == sid })
            ?? CodingSession(id: sid, agent: AgentKind(rawValue: e.env["LINTEL_AGENT"] ?? "") ?? .claude,
                             cwd: p["cwd"] as? String ?? "")
        if let cwd = p["cwd"] as? String, !cwd.isEmpty { s.cwd = cwd }
        if let t = p["transcript_path"] as? String { s.transcriptPath = t }
        if let b = e.env["__CFBundleIdentifier"] { s.terminalBundleID = b }
        if let parent = e.env["LINTEL_PARENT"], !parent.isEmpty, parent != sid { s.parentID = parent }
        if let launch = e.env["LINTEL_LAUNCH"], !launch.isEmpty, s.launchID == nil {
            s.launchID = launch
            s.background = Launcher.shared.isBackground(launch)
        }
        s.updated = Date()

        // Events fired from inside a subagent carry its id.
        let agentID = (p["agent_id"] as? String).flatMap { $0.isEmpty ? nil : $0 }
        if let agentID, event != "SubagentStart" {
            routeToSubagent(&s, agentID: agentID, event: event, payload: p, fd: e.fd)
            commit(s)
            return
        }

        switch event {
        case "SessionStart":
            if s.state != .working { s.state = .idle }
        case "UserPromptSubmit":
            s.state = .working
            s.started = Date()
            s.finished = nil
            s.toolCount = 0
            s.lastPrompt = (p["prompt"] as? String).map(Self.oneLine)
            s.activity = "Thinking…"
        case "PreToolUse":
            s.state = .working
            s.toolCount += 1
            let tool = p["tool_name"] as? String ?? "Tool"
            let input = p["tool_input"] as? [String: Any] ?? [:]
            if Self.isDelegation(tool) {
                let type = input["subagent_type"] as? String ?? "general-purpose"
                let title = (input["description"] as? String) ?? (input["prompt"] as? String).map { String($0.prefix(60)) } ?? type
                s.pendingDelegations.append((type, title))
            }
            s.activity = Self.describe(tool: tool, input: input).0
        case "PostToolUse":
            if s.state != .permission { s.state = .working }
            dropAsks(for: sid)
        case "PermissionRequest":
            let tool = p["tool_name"] as? String ?? "Tool"
            let (title, detail) = Self.describe(tool: tool, input: p["tool_input"] as? [String: Any] ?? [:])
            s.state = .permission
            s.activity = title
            if e.fd >= 0 { addAsk(PermissionAsk(sessionID: sid, tool: tool, summary: title, detail: detail, fd: e.fd)) }
            attention += 1
            Sound.play(.ask)
        case "Notification":
            let type = p["notification_type"] as? String ?? ""
            if type == "permission_prompt" {
                s.state = .permission
            } else if s.state != .permission {
                s.state = .waiting
                if let m = p["message"] as? String { s.activity = m }
            }
        case "SubagentStart":
            let id = agentID ?? UUID().uuidString
            let type = p["agent_type"] as? String ?? "subagent"
            var title = type
            if let i = s.pendingDelegations.firstIndex(where: { $0.type == type }) ?? s.pendingDelegations.indices.first {
                title = s.pendingDelegations.remove(at: i).title
            }
            if !s.subagents.contains(where: { $0.id == id }) {
                s.subagents.append(Subagent(id: id, type: type, title: title))
            }
            s.state = .working
            s.activity = "Running \(s.activeSubagents) subagent\(s.activeSubagents == 1 ? "" : "s")"
        case "Stop":
            s.state = .done
            s.activity = nil
            s.finished = Date()
            dropAsks(for: sid)
            for i in s.subagents.indices where s.subagents[i].state == .working {
                s.subagents[i].state = .done
                s.subagents[i].finished = Date()
            }
            let message = (p["last_assistant_message"] as? String)
                ?? s.transcriptPath.flatMap(Transcript.lastAssistantText)
            if let m = message { s.lastMessage = Self.oneLine(m) }
            attention += 1
            Sound.play(.done)
        case "SessionEnd":
            dropAsks(for: sid)
            // Keep finished background runs and branches visible; drop plain sessions.
            if s.launchID != nil || s.parentID != nil || !children(of: sid).isEmpty {
                if s.state != .done { s.state = .stopped }
                commit(s)
            } else {
                sessions.removeAll { $0.id == sid }
            }
            return
        default:
            break
        }
        commit(s)
    }

    private func routeToSubagent(_ s: inout CodingSession, agentID: String, event: String,
                                 payload p: [String: Any], fd: Int32) {
        var i = s.subagents.firstIndex { $0.id == agentID }
        if i == nil {
            let type = p["agent_type"] as? String ?? "subagent"
            s.subagents.append(Subagent(id: agentID, type: type, title: type))
            i = s.subagents.count - 1
        }
        guard let i else { return }
        switch event {
        case "PreToolUse":
            s.subagents[i].state = .working
            s.subagents[i].toolCount += 1
            s.subagents[i].activity = Self.describe(tool: p["tool_name"] as? String ?? "Tool",
                                                    input: p["tool_input"] as? [String: Any] ?? [:]).0
        case "PostToolUse":
            if s.subagents[i].state == .permission { s.subagents[i].state = .working }
        case "PermissionRequest":
            let tool = p["tool_name"] as? String ?? "Tool"
            let (title, detail) = Self.describe(tool: tool, input: p["tool_input"] as? [String: Any] ?? [:])
            s.subagents[i].state = .permission
            s.subagents[i].activity = title
            s.state = .permission
            if fd >= 0 {
                addAsk(PermissionAsk(sessionID: s.id, subagentTitle: s.subagents[i].title,
                                     tool: tool, summary: title, detail: detail, fd: fd))
            }
            attention += 1
            Sound.play(.ask)
        case "SubagentStop", "Stop":
            s.subagents[i].state = .done
            s.subagents[i].finished = Date()
            s.subagents[i].activity = nil
            if let m = p["last_assistant_message"] as? String { s.subagents[i].lastMessage = Self.oneLine(m) }
            let n = s.activeSubagents
            if s.state == .working { s.activity = n > 0 ? "Running \(n) subagent\(n == 1 ? "" : "s")" : "Thinking…" }
        default:
            break
        }
        if fd >= 0 && event != "PermissionRequest" { close(fd) }
    }

    private func commit(_ s: CodingSession) {
        if let i = sessions.firstIndex(where: { $0.id == s.id }) { sessions[i] = s }
        else { sessions.insert(s, at: 0) }
        sessions.sort { rank($0) < rank($1) || (rank($0) == rank($1) && $0.updated > $1.updated) }
    }

    private func rank(_ s: CodingSession) -> Int {
        switch s.state {
        case .permission: 0
        case .waiting: 1
        case .working: 2
        case .done: 3
        case .idle: 4
        case .stopped: 5
        }
    }

    /// Marks a background run that Lintel stopped.
    func markStopped(launchID: String) {
        guard let i = sessions.firstIndex(where: { $0.launchID == launchID }) else { return }
        sessions[i].state = .stopped
        sessions[i].activity = nil
        for ask in asks where ask.sessionID == sessions[i].id { closed(ask.id) }
    }

    // MARK: Permission answers

    enum Decision { case allow, deny }

    private func addAsk(_ ask: PermissionAsk) {
        var ask = ask
        // If the agent gives up on the hook (answered in its own window, timeout, Esc),
        // the socket closes: drop the card.
        let source = DispatchSource.makeReadSource(fileDescriptor: ask.fd, queue: .main)
        let id = ask.id
        source.setEventHandler { [weak self] in
            var byte: UInt8 = 0
            if recv(ask.fd, &byte, 1, MSG_PEEK) <= 0 {
                Task { @MainActor in self?.closed(id) }
            }
        }
        source.resume()
        ask.watcher = source
        asks.append(ask)
    }

    private func closed(_ id: UUID) {
        guard let i = asks.firstIndex(where: { $0.id == id }) else { return }
        let ask = asks.remove(at: i)
        ask.watcher?.cancel()
        close(ask.fd)
        refreshState(ask.sessionID)
    }

    /// `nil` hands the decision back to the agent's own prompt.
    func answer(_ ask: PermissionAsk, with decision: Decision?) {
        guard let i = asks.firstIndex(where: { $0.id == ask.id }) else { return }
        let ask = asks.remove(at: i)
        ask.watcher?.cancel()
        var line = Data()
        if let decision {
            let d: [String: Any] = decision == .allow
                ? ["behavior": "allow"]
                : ["behavior": "deny", "message": "Denied from the notch."]
            let out: [String: Any] = ["hookSpecificOutput": ["hookEventName": "PermissionRequest", "decision": d]]
            line = (try? JSONSerialization.data(withJSONObject: out)) ?? Data()
        }
        line.append(0x0A)
        UnixSocket.writeAll(ask.fd, line)
        close(ask.fd)
        if let j = sessions.firstIndex(where: { $0.id == ask.sessionID }) {
            for k in sessions[j].subagents.indices where sessions[j].subagents[k].state == .permission {
                sessions[j].subagents[k].state = .working
            }
            if decision == .allow { sessions[j].state = .working }
        }
        refreshState(ask.sessionID)
    }

    private func dropAsks(for sid: String) {
        for ask in asks where ask.sessionID == sid { closed(ask.id) }
    }

    private func refreshState(_ sid: String) {
        guard let j = sessions.firstIndex(where: { $0.id == sid }) else { return }
        if sessions[j].state == .permission, !asks.contains(where: { $0.sessionID == sid }) {
            sessions[j].state = .working
        }
    }

    func dismiss(_ s: CodingSession) {
        dropAsks(for: s.id)
        let ids = Set([s.id] + children(of: s.id).map(\.id))
        sessions.removeAll { ids.contains($0.id) }
    }

    func focus(_ s: CodingSession) {
        if s.background {
            if let log = Launcher.shared.logURL(for: s.launchID) { NSWorkspace.shared.open(log) }
            return
        }
        let fallback = s.agent == .codex ? "com.openai.codex" : "com.apple.Terminal"
        let id = s.terminalBundleID ?? fallback
        if let app = NSRunningApplication.runningApplications(withBundleIdentifier: id).first {
            app.activate()
        }
    }

    private func prune() {
        let cutoff = Date().addingTimeInterval(-6 * 3600)
        sessions.removeAll { $0.updated < cutoff && $0.state != .permission }
    }

    // MARK: Formatting

    static func isDelegation(_ tool: String) -> Bool { tool == "Task" || tool == "Agent" }

    static func oneLine(_ s: String) -> String {
        s.replacingOccurrences(of: "\n", with: " ").trimmingCharacters(in: .whitespaces)
    }

    static func describe(tool: String, input: [String: Any]) -> (String, String) {
        func str(_ k: String) -> String? { input[k] as? String }
        func file(_ k: String) -> String { (str(k).map { ($0 as NSString).lastPathComponent }) ?? "" }
        switch tool {
        case "Bash":
            let cmd = str("command") ?? ""
            return ("Run \(oneLine(cmd).prefix(60))", cmd)
        case "Edit", "MultiEdit":
            return ("Edit \(file("file_path"))", str("new_string") ?? str("file_path") ?? "")
        case "Write":
            return ("Write \(file("file_path"))", String((str("content") ?? "").prefix(600)))
        case "Read":
            return ("Read \(file("file_path"))", str("file_path") ?? "")
        case "WebFetch":
            return ("Fetch \(URL(string: str("url") ?? "")?.host ?? "page")", str("url") ?? "")
        case "WebSearch":
            return ("Search “\(str("query") ?? "")”", str("query") ?? "")
        case "Grep", "Glob":
            return ("\(tool) \(str("pattern") ?? "")", str("path") ?? "")
        case "Task", "Agent":
            return ("Delegate: \(str("description") ?? str("subagent_type") ?? "subagent")", str("prompt") ?? "")
        default:
            let first = input.values.compactMap { $0 as? String }.first ?? ""
            let name = tool.hasPrefix("mcp__") ? tool.split(separator: "_").last.map(String.init) ?? tool : tool
            return (name, first)
        }
    }
}

/// Optional raw event log for troubleshooting (Settings → Coding agents → Log events).
enum EventLog {
    static func write(_ payload: [String: Any], env: [String: String]) {
        guard UserDefaults.standard.bool(forKey: "debugEvents") else { return }
        var line = payload
        line["_lintel_env"] = env
        line["_received"] = ISO8601DateFormatter().string(from: Date())
        guard var data = try? JSONSerialization.data(withJSONObject: line) else { return }
        data.append(0x0A)
        let url = Paths.supportDir.appendingPathComponent("events.jsonl")
        if let h = try? FileHandle(forWritingTo: url) {
            h.seekToEndOfFile(); h.write(data); try? h.close()
        } else {
            try? data.write(to: url)
        }
    }
}
