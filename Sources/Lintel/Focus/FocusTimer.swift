import Foundation

@MainActor
final class FocusTimer: ObservableObject {
    static let shared = FocusTimer()

    enum Phase: String { case focus = "Focus", rest = "Break" }

    @Published private(set) var phase: Phase = .focus
    @Published private(set) var remaining: TimeInterval
    @Published private(set) var running = false
    @Published private(set) var completedToday = 0
    /// Set briefly when a phase ends so the notch can announce it.
    @Published private(set) var justFinished: Phase?

    var focusMinutes: Int { UserDefaults.standard.object(forKey: "focus.minutes") as? Int ?? 25 }
    var restMinutes: Int { UserDefaults.standard.object(forKey: "rest.minutes") as? Int ?? 5 }

    private var endDate: Date?
    private var timer: Timer?

    init() {
        remaining = TimeInterval((UserDefaults.standard.object(forKey: "focus.minutes") as? Int ?? 25) * 60)
    }

    var duration: TimeInterval { TimeInterval((phase == .focus ? focusMinutes : restMinutes) * 60) }
    var progress: Double { duration == 0 ? 0 : 1 - remaining / duration }
    var isActive: Bool { running || remaining < duration }

    var clock: String {
        let s = max(0, Int(remaining.rounded(.up)))
        return String(format: "%d:%02d", s / 60, s % 60)
    }

    func toggle() { running ? pause() : startTimer() }

    func startTimer() {
        endDate = Date().addingTimeInterval(remaining)
        running = true
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.tick() }
        }
    }

    func pause() {
        running = false
        timer?.invalidate()
        if let endDate { remaining = max(0, endDate.timeIntervalSinceNow) }
    }

    func reset() {
        pause()
        phase = .focus
        remaining = duration
    }

    func skip() { finish(sound: false) }

    private func tick() {
        guard let endDate else { return }
        remaining = max(0, endDate.timeIntervalSinceNow)
        if remaining <= 0 { finish(sound: true) }
    }

    private func finish(sound: Bool) {
        let ended = phase
        if ended == .focus { completedToday += 1 }
        phase = ended == .focus ? .rest : .focus
        remaining = duration
        if sound {
            Sound.play(.timer)
            justFinished = ended
            DispatchQueue.main.asyncAfter(deadline: .now() + 6) { [weak self] in self?.justFinished = nil }
        }
        if running { startTimer() }
    }
}
