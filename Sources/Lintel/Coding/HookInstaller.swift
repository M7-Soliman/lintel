import Foundation

enum AgentKind: String, CaseIterable, Identifiable {
    case claude, codex
    var id: String { rawValue }

    var name: String {
        switch self {
        case .claude: "Claude Code"
        case .codex: "Codex"
        }
    }

    var short: String {
        switch self {
        case .claude: "Claude"
        case .codex: "Codex"
        }
    }

    var icon: String {
        switch self {
        case .claude: "sparkle"
        case .codex: "chevron.left.forwardslash.chevron.right"
        }
    }

    /// Where the agent reads its hooks from. Both use the same `{"hooks": {...}}` shape.
    var hooksFile: URL {
        let home = FileManager.default.homeDirectoryForCurrentUser
        switch self {
        case .claude: return home.appendingPathComponent(".claude/settings.json")
        case .codex: return home.appendingPathComponent(".codex/hooks.json")
        }
    }

    /// True when the agent looks installed on this Mac.
    var isPresent: Bool {
        let home = FileManager.default.homeDirectoryForCurrentUser
        switch self {
        case .claude: return FileManager.default.fileExists(atPath: home.appendingPathComponent(".claude").path)
        case .codex: return FileManager.default.fileExists(atPath: home.appendingPathComponent(".codex").path)
        }
    }
}

/// Adds or removes Lintel's entries in an agent's hooks file, leaving everything else alone.
/// Claude Code and Codex share the hook protocol, so one installer serves both.
enum HookInstaller {
    static let toolEvents = ["PreToolUse", "PostToolUse", "PermissionRequest"]
    static let plainEvents = ["SessionStart", "SessionEnd", "UserPromptSubmit", "Notification", "Stop",
                               "SubagentStart", "SubagentStop"]
    static let marker = "Lintel.app/Contents/MacOS/Lintel"

    static func events(for agent: AgentKind) -> [String] {
        // Codex has no Notification hook.
        agent == .codex ? toolEvents + plainEvents.filter { $0 != "Notification" } : toolEvents + plainEvents
    }

    static func command(for agent: AgentKind) -> String {
        let exe = Bundle.main.executablePath ?? "/Applications/Lintel.app/Contents/MacOS/Lintel"
        return "\"\(exe)\" hook \(agent.rawValue)"
    }

    static func isInstalled(_ agent: AgentKind) -> Bool {
        guard let hooks = load(agent)["hooks"] as? [String: Any] else { return false }
        return events(for: agent).allSatisfy { entries(hooks[$0]).contains(where: isOurs) }
    }

    static func install(_ agent: AgentKind) throws {
        var settings = load(agent)
        var hooks = settings["hooks"] as? [String: Any] ?? [:]
        for event in events(for: agent) {
            var list = entries(hooks[event]).filter { !isOurs($0) }
            var entry: [String: Any] = [
                "hooks": [[
                    "type": "command",
                    "command": command(for: agent),
                    // Permission requests wait for you in the notch.
                    "timeout": event == "PermissionRequest" ? 86400 : 10,
                ]],
            ]
            if toolEvents.contains(event) { entry["matcher"] = "*" }
            list.append(entry)
            hooks[event] = list
        }
        settings["hooks"] = hooks
        try save(settings, agent)
    }

    static func uninstall(_ agent: AgentKind) throws {
        var settings = load(agent)
        guard var hooks = settings["hooks"] as? [String: Any] else { return }
        for event in toolEvents + plainEvents {
            let list = entries(hooks[event]).filter { !isOurs($0) }
            hooks[event] = list.isEmpty ? nil : list
        }
        settings["hooks"] = hooks.isEmpty ? nil : hooks
        try save(settings, agent)
    }

    private static func entries(_ any: Any?) -> [[String: Any]] { any as? [[String: Any]] ?? [] }

    private static func isOurs(_ entry: [String: Any]) -> Bool {
        let hooks = entry["hooks"] as? [[String: Any]] ?? []
        return hooks.contains { ($0["command"] as? String)?.contains(marker) == true }
    }

    private static func load(_ agent: AgentKind) -> [String: Any] {
        guard let data = try? Data(contentsOf: agent.hooksFile),
              let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return [:] }
        return obj
    }

    private static func save(_ settings: [String: Any], _ agent: AgentKind) throws {
        let url = agent.hooksFile
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        if FileManager.default.fileExists(atPath: url.path) {
            let backup = url.appendingPathExtension("lintel-backup")
            try? FileManager.default.removeItem(at: backup)
            try? FileManager.default.copyItem(at: url, to: backup)
        }
        let data = try JSONSerialization.data(withJSONObject: settings, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
        try data.write(to: url, options: .atomic)
    }
}
