import SwiftUI
import ServiceManagement

struct SettingsView: View {
    @ObservedObject var model: NotchModel
    @ObservedObject var board = DashboardStore.shared

    @AppStorage("sounds") private var sounds = true
    @AppStorage("showInScreenshots") private var showInScreenshots = true
    @AppStorage("reviews.includeMine") private var includeMine = true
    @AppStorage("defaultTab") private var defaultTab = NotchTab.home.rawValue
    @AppStorage("focus.minutes") private var focusMinutes = 25
    @AppStorage("rest.minutes") private var restMinutes = 5
    @AppStorage("launcher.terminal") private var launchTerminal = "Terminal"
    @AppStorage("debugEvents") private var debugEvents = false
    @AppStorage("agents.autoOpen") private var autoOpen = true
    @AppStorage("media.peek") private var mediaPeek = true
    @Local private var refresh = 0
    @Local private var hookError: String? = nil
    @Local private var launchAtLogin = SMAppService.mainApp.status == .enabled

    var body: some View {
        Form {
            Section("General") {
                Toggle("Launch at login", isOn: $launchAtLogin)
                    .onChange(of: launchAtLogin) { _, on in
                        try? on ? SMAppService.mainApp.register() : SMAppService.mainApp.unregister()
                    }
                Toggle("Sounds", isOn: $sounds)
                Toggle("Show notch in screenshots & recordings", isOn: $showInScreenshots)
                Picker("Opens to", selection: $defaultTab) {
                    ForEach(model.tabs) { Text($0.title).tag($0.rawValue) }
                }
            }

            Section {
                ForEach(AgentKind.allCases) { agent in
                    let installed = HookInstaller.isInstalled(agent)
                    HStack {
                        Label(agent.name, systemImage: agent.icon)
                        Spacer()
                        Text(installed ? "Connected" : (agent.isPresent ? "Not connected" : "Not found"))
                            .foregroundStyle(installed ? .green : .secondary)
                        Button(installed ? "Remove" : "Install") {
                            do {
                                try installed ? HookInstaller.uninstall(agent) : HookInstaller.install(agent)
                                hookError = nil
                            } catch { hookError = error.localizedDescription }
                            refresh += 1
                        }
                    }
                    .id("\(agent.rawValue)-\(refresh)")
                }
                Toggle("Open the notch when an agent asks for permission", isOn: $autoOpen)
                Picker("Open new agents in", selection: $launchTerminal) {
                    Text("Terminal").tag("Terminal")
                    Text("iTerm").tag("iTerm")
                }
                Toggle("Log raw hook events (for troubleshooting)", isOn: $debugEvents)
                if let hookError { Text(hookError).font(.caption).foregroundStyle(.red) }
            } header: {
                Text("Coding agents")
            } footer: {
                Text("Adds Lintel's hook to ~/.claude/settings.json and ~/.codex/hooks.json (a .lintel-backup copy is kept). Codex asks you to review new hooks once before it runs them. Sessions started afterwards report here, and approvals wait for you in the notch.")
            }

            Section {
                ForEach(NotchTab.allCases.filter { $0 != .home }) { tab in
                    Toggle(isOn: Binding(get: { !model.hiddenTabs.contains(tab.rawValue) },
                                         set: { model.setTab(tab, visible: $0) })) {
                        Label(tab.title, systemImage: tab.icon)
                    }
                }
            } header: {
                Text("Modules")
            } footer: {
                Text("Hidden modules leave the tab bar. Their widgets can still sit on the dashboard.")
            }

            Section {
                ForEach(Widget.allCases) { w in
                    Toggle(isOn: Binding(get: { board.widgets.contains(w) },
                                         set: { $0 ? board.add(w) : board.remove(w) })) {
                        HStack {
                            Label(w.title, systemImage: w.icon)
                            if w.span > 1 { Text("wide").font(.caption).foregroundStyle(.secondary) }
                        }
                    }
                    .disabled(!board.widgets.contains(w) && !board.canAdd(w))
                }
                Button("Reset dashboard") { board.reset() }
            } header: {
                Text("Dashboard")
            } footer: {
                Text("Up to four columns; wide widgets take two. Reorder from the notch with Edit.")
            }

            Section("Media") {
                Toggle("Show the new track briefly in the notch", isOn: $mediaPeek)
                Text("Works with Spotify and Music. macOS asks once to let Lintel control them.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("Reviews") {
                Toggle("Also show my open pull requests", isOn: $includeMine)
                Text("Uses the GitHub CLI (`gh`). Sign in with `gh auth login`.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("Focus") {
                Stepper("Focus: \(focusMinutes) min", value: $focusMinutes, in: 5...90, step: 5)
                Stepper("Break: \(restMinutes) min", value: $restMinutes, in: 1...30)
            }
        }
        .formStyle(.grouped)
        .frame(width: 460, height: 640)
    }
}
