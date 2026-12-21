import AppKit
import Combine

enum NotchTab: String, CaseIterable, Identifiable {
    case home, agents, media, tasks, notes, shelf, reviews, system, focus
    var id: String { rawValue }

    var icon: String {
        switch self {
        case .home: "square.grid.2x2.fill"
        case .agents: "sparkles"
        case .media: "music.note"
        case .tasks: "checklist"
        case .notes: "note.text"
        case .shelf: "tray.full.fill"
        case .reviews: "arrow.triangle.pull"
        case .system: "cpu"
        case .focus: "timer"
        }
    }

    var title: String {
        switch self {
        case .home: "Dashboard"
        case .agents: "Agents"
        case .media: "Now Playing"
        case .tasks: "Tasks"
        case .notes: "Notes"
        case .shelf: "Shelf"
        case .reviews: "Reviews"
        case .system: "System"
        case .focus: "Focus"
        }
    }

    var index: Int { Self.allCases.firstIndex(of: self) ?? 0 }
}

/// A brief, wider collapsed state that announces something (agent finished, new track, timer).
struct Peek: Equatable {
    var icon: String
    var tint: String
    var text: String
    var artwork = false
}

enum DropZone { case shelf, airdrop }

@MainActor
final class NotchModel: ObservableObject {
    @Published var expanded = false
    @Published var tab: NotchTab = NotchTab(rawValue: UserDefaults.standard.string(forKey: "defaultTab") ?? "") ?? .home {
        didSet { if oldValue != tab { forward = tab.index > oldValue.index } }
    }
    /// Direction of the last tab change, for the slide transition.
    @Published private(set) var forward = true
    @Published var notchSize = CGSize(width: 190, height: 32)
    @Published var hasPhysicalNotch = false
    @Published var peek: Peek?
    @Published var hovering = false
    /// A text field has focus: keep the notch open until you click away.
    @Published var editing = false
    @Published var dropZone: DropZone?
    @Published var dropTargeted = false
    @Published var editingDashboard = false
    @Published var hiddenTabs: Set<String> = Set(UserDefaults.standard.stringArray(forKey: "hiddenTabs") ?? []) {
        didSet { UserDefaults.standard.set(Array(hiddenTabs), forKey: "hiddenTabs") }
    }

    let expandedSize = CGSize(width: 680, height: 300)
    let sideWidth: CGFloat = 72

    var tabs: [NotchTab] { NotchTab.allCases.filter { !hiddenTabs.contains($0.rawValue) } }

    private var peekWork: DispatchWorkItem?

    func show(_ peek: Peek, for seconds: Double = 4.5) {
        peekWork?.cancel()
        self.peek = peek
        let work = DispatchWorkItem { [weak self] in self?.peek = nil }
        peekWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds, execute: work)
    }

    func setTab(_ t: NotchTab, visible: Bool) {
        if visible { hiddenTabs.remove(t.rawValue) } else if t != .home { hiddenTabs.insert(t.rawValue) }
        if !tabs.contains(tab) { tab = .home }
    }
}

// MARK: Dashboard

enum Widget: String, CaseIterable, Identifiable {
    case agents, media, focus, tasks, clock, system, reviews, notes, shelf
    var id: String { rawValue }

    /// Columns the widget takes (the dashboard has 4).
    var span: Int {
        switch self {
        case .agents, .media: 2
        default: 1
        }
    }

    var title: String {
        switch self {
        case .agents: "Agents"
        case .media: "Now Playing"
        case .focus: "Focus"
        case .tasks: "Tasks"
        case .clock: "Today"
        case .system: "System"
        case .reviews: "Reviews"
        case .notes: "Note"
        case .shelf: "Shelf"
        }
    }

    var icon: String {
        switch self {
        case .clock: "calendar"
        case .agents: NotchTab.agents.icon
        case .media: NotchTab.media.icon
        case .focus: NotchTab.focus.icon
        case .tasks: NotchTab.tasks.icon
        case .system: NotchTab.system.icon
        case .reviews: NotchTab.reviews.icon
        case .notes: NotchTab.notes.icon
        case .shelf: NotchTab.shelf.icon
        }
    }

    var tab: NotchTab? {
        switch self {
        case .clock: nil
        case .agents: .agents
        case .media: .media
        case .focus: .focus
        case .tasks: .tasks
        case .system: .system
        case .reviews: .reviews
        case .notes: .notes
        case .shelf: .shelf
        }
    }
}

@MainActor
final class DashboardStore: ObservableObject {
    static let shared = DashboardStore()
    static let columns = 4

    @Published private(set) var widgets: [Widget] {
        didSet { UserDefaults.standard.set(widgets.map(\.rawValue), forKey: "dashboard") }
    }

    init() {
        let saved = (UserDefaults.standard.stringArray(forKey: "dashboard") ?? []).compactMap(Widget.init(rawValue:))
        widgets = saved.isEmpty ? [.agents, .media] : saved
    }

    var used: Int { widgets.reduce(0) { $0 + $1.span } }

    func canAdd(_ w: Widget) -> Bool { !widgets.contains(w) && used + w.span <= Self.columns }

    func add(_ w: Widget) { if canAdd(w) { widgets.append(w) } }
    func remove(_ w: Widget) { widgets.removeAll { $0 == w } }

    func move(_ w: Widget, by delta: Int) {
        guard let i = widgets.firstIndex(of: w) else { return }
        let j = max(0, min(widgets.count - 1, i + delta))
        guard i != j else { return }
        widgets.swapAt(i, j)
    }

    func reset() { widgets = [.agents, .media] }
}
