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
        .init("app.lintel.snapshot"), object: CommandLine.arguments[2] + "|" + mode,
        userInfo: nil, deliverImmediately: true)
    exit(0)
}

MainActor.assumeIsolated {
    let app = NSApplication.shared
    let delegate = AppDelegate()
    app.delegate = delegate
    app.setActivationPolicy(.accessory)
    app.run()
}
