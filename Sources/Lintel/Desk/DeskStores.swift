import AppKit

struct TaskItem: Identifiable, Codable, Equatable {
    var id = UUID()
    var title: String
    var done = false
    var created = Date()
}

/// Quick checklist, saved on this Mac.
@MainActor
final class TaskStore: ObservableObject {
    static let shared = TaskStore()

    @Published var items: [TaskItem] {
        didSet { save() }
    }

    init() {
        let data = UserDefaults.standard.data(forKey: "tasks") ?? Data()
        items = (try? JSONDecoder().decode([TaskItem].self, from: data)) ?? []
    }

    var openCount: Int { items.filter { !$0.done }.count }

    func add(_ title: String) {
        let t = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return }
        items.insert(TaskItem(title: t), at: 0)
    }

    func toggle(_ item: TaskItem) {
        guard let i = items.firstIndex(of: item) else { return }
        items[i].done.toggle()
        // Finished tasks sink below open ones.
        items.sort { !$0.done && $1.done }
    }

    func remove(_ item: TaskItem) { items.removeAll { $0.id == item.id } }
    func clearDone() { items.removeAll { $0.done } }

    private func save() {
        UserDefaults.standard.set(try? JSONEncoder().encode(items), forKey: "tasks")
    }
}

/// Files parked on the notch to drag out later. Keeps paths only, never copies.
@MainActor
final class ShelfStore: ObservableObject {
    static let shared = ShelfStore()

    @Published private(set) var files: [URL] {
        didSet { UserDefaults.standard.set(files.map(\.path), forKey: "shelf") }
    }

    init() {
        files = (UserDefaults.standard.stringArray(forKey: "shelf") ?? [])
            .map(URL.init(fileURLWithPath:))
            .filter { FileManager.default.fileExists(atPath: $0.path) }
    }

    func add(_ urls: [URL]) {
        for u in urls where u.isFileURL && !files.contains(u) { files.insert(u, at: 0) }
    }

    func remove(_ url: URL) { files.removeAll { $0 == url } }
    func clear() { files = [] }

    static func airDrop(_ urls: [URL]) {
        NSSharingService(named: .sendViaAirDrop)?.perform(withItems: urls)
    }
}
