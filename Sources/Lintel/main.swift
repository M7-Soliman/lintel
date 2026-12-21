import AppKit

// The same binary doubles as the Claude Code hook command:
//   Lintel.app/Contents/MacOS/Lintel hook
if CommandLine.arguments.count > 1, CommandLine.arguments[1] == "hook" {
    exit(HookClient.run())
}

// Development aid: `Lintel snapshot <png> [tab|collapsed]` asks the running app to
// render its notch view to a PNG (no screen-recording permission needed).
if CommandLine.arguments.count > 2, CommandLine.arguments[1] == "snapshot" {
    let mode = CommandLine.arguments.count > 3 ? CommandLine.arguments[3] : "collapsed"
    DistributedNotificationCenter.default().postNotificationName(
        .init("app.lintel.snapshot"), object: CommandLine.arguments[2] + "|" + mode + (CommandLine.arguments.count > 4 ? "|" + CommandLine.arguments[4] : ""),
        userInfo: nil, deliverImmediately: true)
    exit(0)
}

// `Lintel launch <claude|codex> <folder> <terminal|background> <prompt> [parent-session-id]`
// starts an agent through the running app, exactly as the notch's launcher does.
if CommandLine.arguments.count > 5, CommandLine.arguments[1] == "launch" {
    let a = CommandLine.arguments
    let folder = URL(fileURLWithPath: a[3]).standardizedFileURL.path
    let info: [String: String] = ["agent": a[2], "folder": folder, "mode": a[4], "prompt": a[5],
                                  "parent": a.count > 6 ? a[6] : ""]
    let json = String(data: try! JSONSerialization.data(withJSONObject: info), encoding: .utf8)!
    DistributedNotificationCenter.default().postNotificationName(
        .init("app.lintel.launch"), object: json, userInfo: nil, deliverImmediately: true)
    exit(0)
}

MainActor.assumeIsolated {
    let app = NSApplication.shared
    let delegate = AppDelegate()
    app.delegate = delegate
    app.setActivationPolicy(.accessory)
    app.run()
}
