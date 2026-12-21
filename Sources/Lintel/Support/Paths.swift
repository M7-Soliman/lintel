import Foundation

enum Paths {
    static var supportDir: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let dir = base.appendingPathComponent("Lintel", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    /// LINTEL_SOCKET points a second copy of the app (and its hook client) at its own
    /// socket, e.g. for demo screenshots that shouldn't pick up real sessions.
    static var socket: String {
        ProcessInfo.processInfo.environment["LINTEL_SOCKET"] ?? supportDir.appendingPathComponent("lintel.sock").path
    }

    static var claudeSettings: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(".claude/settings.json")
    }

    /// Finds a command-line tool even when launched from Finder (no shell PATH).
    static func tool(_ name: String) -> String? {
        let candidates = ["/opt/homebrew/bin", "/usr/local/bin", "/usr/bin", "/bin",
                          NSHomeDirectory() + "/.local/bin"]
        for dir in candidates {
            let p = dir + "/" + name
            if FileManager.default.isExecutableFile(atPath: p) { return p }
        }
        return nil
    }
}
