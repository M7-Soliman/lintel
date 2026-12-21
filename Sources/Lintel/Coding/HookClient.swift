import Foundation

/// Runs inside Claude Code as a hook command. Forwards the hook's stdin to the
/// Lintel app over a Unix socket. For permission requests it waits for the
/// answer from the notch and prints it as the hook's decision. If Lintel is not
/// running, it exits silently so Claude Code behaves exactly as without hooks.
enum HookClient {
    static let forwardedEnv = ["TERM_PROGRAM", "__CFBundleIdentifier", "TERM_SESSION_ID",
                               "ITERM_SESSION_ID", "TMUX", "VSCODE_PID", "CURSOR_TRACE_ID",
                               "LINTEL_PARENT", "LINTEL_LAUNCH"]

    static func run() -> Int32 {
        signal(SIGPIPE, SIG_IGN)
        let input = FileHandle.standardInput.readDataToEndOfFile()
        guard let payload = (try? JSONSerialization.jsonObject(with: input)) as? [String: Any],
              let event = payload["hook_event_name"] as? String else { return 0 }

        var env: [String: String] = [:]
        let pe = ProcessInfo.processInfo.environment
        for key in forwardedEnv { if let v = pe[key] { env[key] = v } }
        env["PPID"] = String(getppid())
        // `Lintel hook codex` marks events from Codex; plain `hook` is Claude Code.
        let args = CommandLine.arguments
        env["LINTEL_AGENT"] = args.count > 2 ? args[2] : "claude"

        let envelope: [String: Any] = ["payload": payload, "env": env]
        guard var data = try? JSONSerialization.data(withJSONObject: envelope) else { return 0 }
        data.append(0x0A)

        let fd = UnixSocket.connect(path: Paths.socket)
        guard fd >= 0 else { return 0 }
        defer { close(fd) }
        guard UnixSocket.writeAll(fd, data) else { return 0 }

        guard event == "PermissionRequest" else { return 0 }
        // Blocks until the user answers in the notch (or hands it back to the terminal).
        guard let answer = UnixSocket.readLine(fd), !answer.isEmpty else { return 0 }
        FileHandle.standardOutput.write(answer)
        FileHandle.standardOutput.write(Data([0x0A]))
        return 0
    }
}
