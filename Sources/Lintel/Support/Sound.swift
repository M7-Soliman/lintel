import AppKit

enum Sound {
    enum Kind { case ask, done, timer }

    static func play(_ kind: Kind) {
        guard UserDefaults.standard.object(forKey: "sounds") as? Bool ?? true else { return }
        let name: String = switch kind {
        case .ask: "Tink"
        case .done: "Glass"
        case .timer: "Hero"
        }
        NSSound(named: NSSound.Name(name))?.play()
    }
}
