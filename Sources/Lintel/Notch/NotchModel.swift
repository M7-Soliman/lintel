import AppKit
import Combine

enum NotchTab: String, CaseIterable, Identifiable {
    case coding, reviews, system, focus
    var id: String { rawValue }

    var icon: String {
        switch self {
        case .coding: "sparkles"
        case .reviews: "arrow.triangle.pull"
        case .system: "cpu"
        case .focus: "timer"
        }
    }

    var title: String {
        switch self {
        case .coding: "Agents"
        case .reviews: "Reviews"
        case .system: "System"
        case .focus: "Focus"
        }
    }
}

/// A brief, wider collapsed state that announces something (agent finished, timer ended).
struct Peek: Equatable {
    var icon: String
    var tint: String
    var text: String
}

@MainActor
final class NotchModel: ObservableObject {
    @Published var expanded = false
    @Published var tab: NotchTab = NotchTab(rawValue: UserDefaults.standard.string(forKey: "defaultTab") ?? "") ?? .coding
    @Published var notchSize = CGSize(width: 190, height: 32)
    @Published var hasPhysicalNotch = false
    @Published var peek: Peek?

    let expandedSize = CGSize(width: 620, height: 270)
    let sideWidth: CGFloat = 70

    private var peekWork: DispatchWorkItem?

    func show(_ peek: Peek, for seconds: Double = 5) {
        peekWork?.cancel()
        self.peek = peek
        let work = DispatchWorkItem { [weak self] in self?.peek = nil }
        peekWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds, execute: work)
    }
}
