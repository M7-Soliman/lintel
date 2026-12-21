import Foundation

/// Adds or removes Lintel's entries in ~/.claude/settings.json, leaving everything else alone.
enum HookInstaller {
    static let toolEvents = ["PreToolUse", "PostToolUse", "PermissionRequest"]
    static let plainEvents = ["SessionStart", "SessionEnd", "UserPromptSubmit", "Notification", "Stop"]
    static let marker = "Lintel.app/Contents/MacOS/Lintel"

    static var command: String {
        "\"\(Bundle.main.executablePath ?? "/Applications/Lintel.app/Contents/MacOS/Lintel")\" hook"
    }

    static var isInstalled: Bool {
        guard let hooks = load()["hooks"] as? [String: Any] else { return false }
        return (toolEvents + plainEvents).allSatisfy { event in
            entries(hooks[event]).contains(where: isOurs)
        }
    }

    static func install() throws {
        var settings = load()
        var hooks = settings["hooks"] as? [String: Any] ?? [:]
        for event in toolEvents + plainEvents {
            var list = entries(hooks[event]).filter { !isOurs($0) }
            var entry: [String: Any] = [
                "hooks": [[
                    "type": "command",
                    "command": command,
                    // Permission requests wait for you in the notch.
                    "timeout": event == "PermissionRequest" ? 86400 : 10,
                ]],
            ]
            if toolEvents.contains(event) { entry["matcher"] = "*" }
            list.append(entry)
            hooks[event] = list
        }
        settings["hooks"] = hooks
        try save(settings)
    }

    static func uninstall() throws {
        var settings = load()
        guard var hooks = settings["hooks"] as? [String: Any] else { return }
        for event in toolEvents + plainEvents {
            let list = entries(hooks[event]).filter { !isOurs($0) }
            hooks[event] = list.isEmpty ? nil : list
        }
        settings["hooks"] = hooks.isEmpty ? nil : hooks
        try save(settings)
    }

    private static func entries(_ any: Any?) -> [[String: Any]] { any as? [[String: Any]] ?? [] }

    private static func isOurs(_ entry: [String: Any]) -> Bool {
        let hooks = entry["hooks"] as? [[String: Any]] ?? []
        return hooks.contains { ($0["command"] as? String)?.contains(marker) == true }
    }

    private static func load() -> [String: Any] {
        guard let data = try? Data(contentsOf: Paths.claudeSettings),
              let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return [:] }
        return obj
    }

    private static func save(_ settings: [String: Any]) throws {
        let url = Paths.claudeSettings
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        if FileManager.default.fileExists(atPath: url.path) {
            let backup = url.deletingLastPathComponent().appendingPathComponent("settings.json.lintel-backup")
            try? FileManager.default.removeItem(at: backup)
            try? FileManager.default.copyItem(at: url, to: backup)
        }
        let data = try JSONSerialization.data(withJSONObject: settings, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
        try data.write(to: url, options: .atomic)
    }
}
