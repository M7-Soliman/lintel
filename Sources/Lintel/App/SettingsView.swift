import SwiftUI
import ServiceManagement

struct SettingsView: View {
    @AppStorage("sounds") private var sounds = true
    @AppStorage("showInScreenshots") private var showInScreenshots = true
    @AppStorage("reviews.includeMine") private var includeMine = true
    @AppStorage("defaultTab") private var defaultTab = NotchTab.coding.rawValue
    @AppStorage("focus.minutes") private var focusMinutes = 25
    @AppStorage("rest.minutes") private var restMinutes = 5
    @Local private var hooks = HookInstaller.isInstalled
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
                    ForEach(NotchTab.allCases) { Text($0.title).tag($0.rawValue) }
                }
            }
            Section("Claude Code") {
                HStack {
                    Label(hooks ? "Hooks installed" : "Hooks not installed",
                          systemImage: hooks ? "checkmark.circle.fill" : "circle.dashed")
                        .foregroundStyle(hooks ? .green : .secondary)
                    Spacer()
                    Button(hooks ? "Remove" : "Install") {
                        do {
                            try hooks ? HookInstaller.uninstall() : HookInstaller.install()
                            hookError = nil
                        } catch { hookError = error.localizedDescription }
                        hooks = HookInstaller.isInstalled
                    }
                }
                Text("Writes to ~/.claude/settings.json (backup: settings.json.lintel-backup). Sessions started after installing report to the notch; approvals wait for you there.")
                    .font(.caption).foregroundStyle(.secondary)
                if let hookError { Text(hookError).font(.caption).foregroundStyle(.red) }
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
        .frame(width: 440, height: 560)
    }
}
