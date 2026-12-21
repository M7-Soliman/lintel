import AppKit

/// Starts Claude Code and Codex sessions from the notch: brand-new agents, or
/// subagents branched off a running session (they inherit its conversation).
/// Every launch carries LINTEL_LAUNCH (and LINTEL_PARENT for branches) in its
/// environment; the hooks forward those so the session lands in the right
/// place in the tree.
@MainActor
final class Launcher: ObservableObject {
    static let shared = Launcher()

    enum Mode: String, CaseIterable, Identifiable {
        case terminal, background
        var id: String { rawValue }
        var title: String { self == .terminal ? "In Terminal" : "In background" }
        var icon: String { self == .terminal ? "terminal" : "moon.stars" }
    }

    enum Kind: Equatable {
        case new
        /// Branch off a session, keeping its conversation as context.
        case branch(parentID: String)
        /// Send a message into a running Codex session.
        case message(sessionID: String)
    }

    struct Request {
        var agent: AgentKind
        var prompt: String
        var folder: String
        var mode: Mode
        var kind: Kind
    }

    enum LaunchError: LocalizedError {
        case missing(AgentKind), emptyPrompt, noFolder, failed(String)
        var errorDescription: String? {
            switch self {
            case .missing(let a): "\(a.name) isn't installed (couldn't find the `\(a.rawValue)` command)."
            case .emptyPrompt: "Write what the agent should do."
            case .noFolder: "Pick a project folder."
            case .failed(let m): m
            }
        }
    }

    @Published private(set) var recentFolders: [String] =
        UserDefaults.standard.stringArray(forKey: "launcher.recentFolders") ?? []

    private var processes: [String: Process] = [:]
    private var backgroundIDs = Set<String>()

    func isBackground(_ launchID: String) -> Bool { backgroundIDs.contains(launchID) }
    func isRunning(_ launchID: String?) -> Bool { launchID.flatMap { processes[$0]?.isRunning } ?? false }

    func logURL(for launchID: String?) -> URL? {
        guard let launchID else { return nil }
        let url = Self.logsDir.appendingPathComponent("\(launchID).log")
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    static var logsDir: URL {
        let d = Paths.supportDir.appendingPathComponent("runs", isDirectory: true)
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        return d
    }

    /// Folders worth offering: recent launches first, then where sessions are running.
    func folders(including sessions: [CodingSession]) -> [String] {
        var seen = Set<String>()
        return (recentFolders + sessions.map(\.cwd)).filter { !$0.isEmpty && seen.insert($0).inserted }.prefix(8).map { $0 }
    }

    static func executable(for agent: AgentKind) -> String? {
        switch agent {
        case .claude:
            return Paths.tool("claude")
        case .codex:
            return Paths.tool("codex")
                ?? ["/Applications/ChatGPT.app/Contents/Resources/codex-cli/bin/codex",
                    "/Applications/Codex.app/Contents/Resources/codex-cli/bin/codex"]
                    .first { FileManager.default.isExecutableFile(atPath: $0) }
        }
    }

    // MARK: Launch

    @discardableResult
    func launch(_ r: Request) throws -> String {
        let prompt = r.prompt.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !prompt.isEmpty else { throw LaunchError.emptyPrompt }
        guard !r.folder.isEmpty, FileManager.default.fileExists(atPath: r.folder) else { throw LaunchError.noFolder }
        guard let exe = Self.executable(for: r.agent) else { throw LaunchError.missing(r.agent) }

        let launchID = UUID().uuidString
        var env: [String: String] = ["LINTEL_LAUNCH": launchID]
        if case .branch(let parent) = r.kind { env["LINTEL_PARENT"] = parent }

        let args = Self.arguments(agent: r.agent, kind: r.kind, mode: r.mode, prompt: prompt, folder: r.folder)
        switch r.mode {
        case .background:
            try runBackground(exe: exe, args: args, folder: r.folder, env: env, launchID: launchID)
        case .terminal:
            try runInTerminal(exe: exe, args: args, folder: r.folder, env: env)
        }
        remember(r.folder)
        return launchID
    }

    static func arguments(agent: AgentKind, kind: Kind, mode: Mode, prompt: String, folder: String) -> [String] {
        let bg = mode == .background
        switch (agent, kind) {
        case (.claude, .new):
            return bg ? ["-p", prompt] : [prompt]
        case (.claude, .branch(let parent)):
            return (bg ? ["-p"] : []) + ["--resume", parent, "--fork-session", prompt]
        case (.codex, .new):
            return bg ? ["exec", "--skip-git-repo-check", prompt] : [prompt]
        case (.codex, .branch(let parent)):
            return bg ? ["exec", "fork", parent, prompt] : ["fork", parent, prompt]
        case (_, .message(let sid)):
            return ["queue", "--thread", sid, "--message", prompt]
        }
    }

    private func runBackground(exe: String, args: [String], folder: String, env: [String: String], launchID: String) throws {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: exe)
        p.arguments = args
        p.currentDirectoryURL = URL(fileURLWithPath: folder)
        var e = ProcessInfo.processInfo.environment
        e["PATH"] = "/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin:" + NSHomeDirectory() + "/.local/bin"
        for (k, v) in env { e[k] = v }
        p.environment = e
        let log = Self.logsDir.appendingPathComponent("\(launchID).log")
        FileManager.default.createFile(atPath: log.path, contents: Data("$ \(([exe] + args).map(Self.shellQuote).joined(separator: " "))\n\n".utf8))
        let handle = try FileHandle(forWritingTo: log)
        handle.seekToEndOfFile()
        p.standardOutput = handle
        p.standardError = handle
        p.standardInput = FileHandle.nullDevice
        p.terminationHandler = { [weak self] proc in
            try? handle.close()
            let status = proc.terminationStatus
            Task { @MainActor in
                self?.processes[launchID] = nil
                if proc.terminationReason == .uncaughtSignal || status != 0 {
                    SessionStore.shared.markStopped(launchID: launchID)
                }
                self?.objectWillChange.send()
            }
        }
        do { try p.run() } catch { throw LaunchError.failed(error.localizedDescription) }
        processes[launchID] = p
        backgroundIDs.insert(launchID)
        objectWillChange.send()
    }

    func stop(launchID: String?) {
        guard let launchID, let p = processes[launchID], p.isRunning else { return }
        p.interrupt()
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) { if p.isRunning { p.terminate() } }
        SessionStore.shared.markStopped(launchID: launchID)
    }

    private func runInTerminal(exe: String, args: [String], folder: String, env: [String: String]) throws {
        let exports = env.map { "\($0.key)=\(Self.shellQuote($0.value))" }.joined(separator: " ")
        let command = "cd \(Self.shellQuote(folder)) && export \(exports) && " + ([exe] + args).map(Self.shellQuote).joined(separator: " ")
        let app = UserDefaults.standard.string(forKey: "launcher.terminal") ?? "Terminal"
        let escaped = command.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
        let script: String
        if app == "iTerm" {
            script = """
            tell application "iTerm"
              activate
              set w to (create window with default profile)
              tell current session of w to write text "\(escaped)"
            end tell
            """
        } else {
            script = """
            tell application "Terminal"
              activate
              do script "\(escaped)"
            end tell
            """
        }
        var err: NSDictionary?
        NSAppleScript(source: script)?.executeAndReturnError(&err)
        if let err {
            throw LaunchError.failed((err[NSAppleScript.errorMessage] as? String) ?? "Couldn't open \(app).")
        }
    }

    private func remember(_ folder: String) {
        var list = recentFolders.filter { $0 != folder }
        list.insert(folder, at: 0)
        recentFolders = Array(list.prefix(10))
        UserDefaults.standard.set(recentFolders, forKey: "launcher.recentFolders")
    }

    static func shellQuote(_ s: String) -> String {
        "'" + s.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }
}
