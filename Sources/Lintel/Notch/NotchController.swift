import AppKit
import SwiftUI
import Combine

final class NotchPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

final class NotchHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

/// Owns the borderless panel pinned over the notch and decides when it opens and closes.
@MainActor
final class NotchController {
    let model = NotchModel()
    private var panel: NotchPanel!
    private var monitors: [Any] = []
    private var openWork: DispatchWorkItem?
    private var closeWork: DispatchWorkItem?
    private var bag = Set<AnyCancellable>()
    private let shadowPad: CGFloat = 24
    private let flare: CGFloat = 16
    /// Opened by an agent rather than the pointer: stays open until you've been in and out.
    private var pinned = false

    /// Width of the collapsed strip, reported by the view (it grows with live activity).
    var collapsedWidth: CGFloat = 0

    func start() {
        let size = NSSize(width: model.expandedSize.width + 2 * flare + 2 * shadowPad,
                          height: model.expandedSize.height + shadowPad)
        panel = NotchPanel(contentRect: NSRect(origin: .zero, size: size),
                           styleMask: [.borderless, .nonactivatingPanel],
                           backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.level = NSWindow.Level(rawValue: NSWindow.Level.mainMenu.rawValue + 3)
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        panel.isMovable = false
        panel.hidesOnDeactivate = false
        panel.ignoresMouseEvents = true
        applySharing()

        let root = NotchView(controller: self)
            .environmentObject(model)
            .environmentObject(SessionStore.shared)
            .environmentObject(ReviewStore.shared)
            .environmentObject(SystemStats.shared)
            .environmentObject(FocusTimer.shared)
        let host = NotchHostingView(rootView: root)
        host.frame = NSRect(origin: .zero, size: size)
        panel.contentView = host

        position()
        panel.orderFrontRegardless()

        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification,
                                               object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.position() }
        }
        UserDefaults.standard.publisher(for: \.showInScreenshots)
            .sink { [weak self] _ in self?.applySharing() }
            .store(in: &bag)

        DistributedNotificationCenter.default().addObserver(forName: .init("app.lintel.snapshot"), object: nil, queue: .main) { [weak self] n in
            guard let arg = n.object as? String else { return }
            Task { @MainActor in self?.snapshot(arg) }
        }

        let mask: NSEvent.EventTypeMask = [.mouseMoved, .leftMouseDragged]
        if let g = NSEvent.addGlobalMonitorForEvents(matching: mask, handler: { [weak self] _ in
            Task { @MainActor in self?.mouseMoved() }
        }) { monitors.append(g) }
        if let l = NSEvent.addLocalMonitorForEvents(matching: mask, handler: { [weak self] e in
            Task { @MainActor in self?.mouseMoved() }
            return e
        }) { monitors.append(l) }

        // Pop open when an agent asks for permission.
        SessionStore.shared.$attention
            .dropFirst()
            .sink { [weak self] _ in self?.agentEvent() }
            .store(in: &bag)
        SessionStore.shared.$asks
            .map(\.isEmpty)
            .removeDuplicates()
            .filter { $0 }
            .sink { [weak self] _ in
                guard let self, self.pinned else { return }
                self.pinned = false
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
                    if !self.hotRect.contains(NSEvent.mouseLocation) { self.setExpanded(false) }
                }
            }
            .store(in: &bag)
        FocusTimer.shared.$justFinished
            .compactMap { $0 }
            .sink { [weak self] phase in
                self?.model.show(Peek(icon: phase == .focus ? "cup.and.saucer.fill" : "bolt.fill",
                                      tint: "focus",
                                      text: phase == .focus ? "Break time" : "Back to focus"))
            }
            .store(in: &bag)
    }

    private func snapshot(_ arg: String) {
        let parts = arg.split(separator: "|").map(String.init)
        guard parts.count == 2 else { return }
        if parts[1] == "allow" || parts[1] == "deny", let ask = SessionStore.shared.asks.first {
            SessionStore.shared.answer(ask, with: parts[1] == "allow" ? .allow : .deny)
        }
        if let tab = NotchTab(rawValue: parts[1]) {
            model.tab = tab
            model.expanded = true
        } else {
            model.expanded = false
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { [weak self] in
            guard let view = self?.panel.contentView,
                  let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
            view.cacheDisplay(in: view.bounds, to: rep)
            try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: parts[0]))
        }
    }

    private func applySharing() {
        let show = UserDefaults.standard.object(forKey: "showInScreenshots") as? Bool ?? true
        panel?.sharingType = show ? .readOnly : .none
    }

    // MARK: Geometry

    var screen: NSScreen {
        NSScreen.screens.first(where: { $0.safeAreaInsets.top > 0 }) ?? NSScreen.main ?? NSScreen.screens[0]
    }

    func position() {
        let s = screen
        let f = s.frame
        if s.safeAreaInsets.top > 0,
           let left = s.auxiliaryTopLeftArea, let right = s.auxiliaryTopRightArea {
            model.hasPhysicalNotch = true
            model.notchSize = CGSize(width: f.width - left.width - right.width, height: s.safeAreaInsets.top)
        } else {
            model.hasPhysicalNotch = false
            let bar = max(24, f.maxY - s.visibleFrame.maxY)
            model.notchSize = CGSize(width: 185, height: bar)
        }
        let size = panel.frame.size
        panel.setFrameOrigin(NSPoint(x: f.midX - size.width / 2, y: f.maxY - size.height))
    }

    /// The part of the screen that currently belongs to the notch.
    private var hotRect: NSRect {
        let f = screen.frame
        let w = model.expanded ? model.expandedSize.width + 2 * flare : max(collapsedWidth, model.notchSize.width)
        let h = model.expanded ? model.expandedSize.height : model.notchSize.height + 2
        return NSRect(x: f.midX - w / 2, y: f.maxY - h, width: w, height: h)
    }

    // MARK: Open / close

    private func mouseMoved() {
        let inside = hotRect.insetBy(dx: -2, dy: -2).contains(NSEvent.mouseLocation)
        panel.ignoresMouseEvents = !inside
        if inside { pinned = false }
        if !inside, pinned { return }
        if inside {
            closeWork?.cancel(); closeWork = nil
            if !model.expanded, openWork == nil {
                let w = DispatchWorkItem { [weak self] in self?.setExpanded(true); self?.openWork = nil }
                openWork = w
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.12, execute: w)
            }
        } else {
            openWork?.cancel(); openWork = nil
            if model.expanded, closeWork == nil {
                let w = DispatchWorkItem { [weak self] in self?.setExpanded(false); self?.closeWork = nil }
                closeWork = w
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.35, execute: w)
            }
        }
    }

    func setExpanded(_ open: Bool) {
        guard model.expanded != open else { return }
        withAnimation(.spring(response: 0.38, dampingFraction: 0.78)) {
            model.expanded = open
        }
        panel.ignoresMouseEvents = !open && !hotRect.contains(NSEvent.mouseLocation)
    }

    private func agentEvent() {
        let store = SessionStore.shared
        if store.needsAttention {
            model.tab = .coding
            pinned = true
            setExpanded(true)
            panel.ignoresMouseEvents = false
        } else if let s = store.sessions.first(where: { $0.state == .done }), !model.expanded {
            model.show(Peek(icon: "checkmark.circle.fill", tint: "done", text: s.project))
        }
    }
}

extension UserDefaults {
    @objc dynamic var showInScreenshots: Bool { object(forKey: "showInScreenshots") as? Bool ?? true }
}
