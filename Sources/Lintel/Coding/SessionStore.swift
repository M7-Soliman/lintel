import AppKit
import Combine

struct PermissionAsk: Identifiable {
    let id = UUID()
    let sessionID: String
    let tool: String
    let summary: String
    let detail: String
    let created = Date()
    fileprivate let fd: Int32
    fileprivate var watcher: DispatchSourceRead?
}

struct CodingSession: Identifiable {
    enum State: String {
        case working, permission, waiting, done, idle

        var label: String {
            switch self {
            case .working: "Working"
            case .permission: "Needs approval"
            case .waiting: "Waiting for you"
            case .done: "Done"
            case .idle: "Idle"
            }
        }
    }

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

    var project: String {
        let name = (cwd as NSString).lastPathComponent
        return name.isEmpty ? "Session" : name
    }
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

    // MARK: Events

    private func receive(_ e: HookServer.Incoming) {
        let p = e.payload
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
        s.updated = Date()

        switch event {
        case "SessionStart":
            s.state = .idle
        case "UserPromptSubmit":
            s.state = .working
            s.started = Date()
            s.toolCount = 0
            s.lastPrompt = (p["prompt"] as? String).map(Self.oneLine)
            s.activity = "Thinking…"
        case "PreToolUse":
            s.state = .working
            s.toolCount += 1
            let (title, _) = Self.describe(tool: p["tool_name"] as? String ?? "Tool",
                                           input: p["tool_input"] as? [String: Any] ?? [:])
            s.activity = title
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
        case "Stop", "SubagentStop":
            if event == "Stop" {
                s.state = .done
                s.activity = nil
                s.finished = Date()
                dropAsks(for: sid)
                let message = (p["last_assistant_message"] as? String)
                    ?? s.transcriptPath.flatMap(Transcript.lastAssistantText)
                if let m = message { s.lastMessage = Self.oneLine(m) }
                attention += 1
                Sound.play(.done)
            }
        case "SessionEnd":
            dropAsks(for: sid)
            sessions.removeAll { $0.id == sid }
            return
        default:
            break
        }

        if let i = sessions.firstIndex(where: { $0.id == sid }) { sessions[i] = s }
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
        }
    }

    // MARK: Permission answers

    enum Decision { case allow, deny }

    private func addAsk(_ ask: PermissionAsk) {
        var ask = ask
        // If Claude Code gives up on the hook (answered in the terminal, timeout, Esc),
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

    /// `nil` hands the decision back to the terminal prompt.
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
            sessions[j].state = decision == .allow ? .working : sessions[j].state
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
        sessions.removeAll { $0.id == s.id }
    }

    func focus(_ s: CodingSession) {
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
        default:
            let first = input.values.compactMap { $0 as? String }.first ?? ""
            let name = tool.hasPrefix("mcp__") ? tool.split(separator: "_").last.map(String.init) ?? tool : tool
            return (name, first)
        }
    }
}
