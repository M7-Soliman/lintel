import AppKit
import SwiftUI
import Combine

final class NotchPanel: NSPanel {
    var onEscape: (() -> Void)?
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
    override func cancelOperation(_ sender: Any?) { onEscape?() }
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
    private let shadowPad: CGFloat = 26
    private let flare: CGFloat = 16
    /// Opened by an agent rather than the pointer: stays open until you've been in and out.
    private var pinned = false

    /// Width of the collapsed strip, reported by the view (it grows with live activity).
    var collapsedWidth: CGFloat = 0
    var panelWidth: CGFloat { panel?.frame.width ?? 0 }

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
        panel.onEscape = { [weak self] in self?.collapse() }
        applySharing()

        let root = NotchView(controller: self)
            .environmentObject(model)
            .environmentObject(SessionStore.shared)
            .environmentObject(ReviewStore.shared)
            .environmentObject(SystemStats.shared)
            .environmentObject(FocusTimer.shared)
            .environmentObject(MediaController.shared)
            .environmentObject(TaskStore.shared)
            .environmentObject(ShelfStore.shared)
            .environmentObject(DashboardStore.shared)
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

        DistributedNotificationCenter.default().addObserver(forName: .init("app.lintel.launch"), object: nil, queue: .main) { n in
            guard let json = n.object as? String,
                  let d = try? JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: String] else { return }
            Task { @MainActor in
                let parent = d["parent"] ?? ""
                let req = Launcher.Request(agent: AgentKind(rawValue: d["agent"] ?? "") ?? .claude,
                                           prompt: d["prompt"] ?? "", folder: d["folder"] ?? "",
                                           mode: Launcher.Mode(rawValue: d["mode"] ?? "") ?? .background,
                                           kind: parent.isEmpty ? .new : .branch(parentID: parent))
                do { try Launcher.shared.launch(req) } catch { NSLog("Lintel launch failed: \(error.localizedDescription)") }
            }
        }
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
        // A click anywhere else ends text editing and closes the notch.
        if let g = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown], handler: { [weak self] _ in
            Task { @MainActor in self?.clickedOutside() }
        }) { monitors.append(g) }

        // Pop open when an agent asks for permission; peek when one finishes.
        SessionStore.shared.$attention
            .dropFirst()
            .sink { [weak self] _ in DispatchQueue.main.async { self?.agentEvent() } }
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
        // Brief wider strip when the track changes.
        MediaController.shared.$trackChange
            .dropFirst()
            .debounce(for: .milliseconds(400), scheduler: RunLoop.main)
            .sink { [weak self] _ in
                let m = MediaController.shared
                guard let self, m.hasTrack, m.playing, !self.model.expanded,
                      UserDefaults.standard.object(forKey: "media.peek") as? Bool ?? true else { return }
                self.model.show(Peek(icon: "music.note", tint: "media", text: m.title, artwork: true), for: 3.5)
            }
            .store(in: &bag)
    }

    // MARK: Snapshot (development aid)

    private func snapshot(_ arg: String) {
        let parts = arg.split(separator: "|").map(String.init)
        guard parts.count >= 2 else { return }
        let mode = parts[1]
        if parts.count > 2 { AgentsPanel.shared.prompt = parts[2] }
        if mode == "allow" || mode == "deny", let ask = SessionStore.shared.asks.first {
            SessionStore.shared.answer(ask, with: mode == "allow" ? .allow : .deny)
        }
        model.editingDashboard = mode == "edit"
        model.dropTargeted = mode == "drop"
        model.dropZone = mode == "drop" ? .shelf : nil
        if mode == "launcher" {
            let text = AgentsPanel.shared.prompt
            AgentsPanel.shared.openNew(); AgentsPanel.shared.prompt = text
            model.tab = .agents; model.expanded = true
        }
        if mode == "branch", let s = SessionStore.shared.roots.first {
            let text = AgentsPanel.shared.prompt
            AgentsPanel.shared.openBranch(of: s); AgentsPanel.shared.prompt = text
            model.tab = .agents; model.expanded = true
        }
        if mode == "agents" { AgentsPanel.shared.close() }
        if mode == "peek" { model.show(Peek(icon: "checkmark.circle.fill", tint: "done", text: "sofra finished")) }
        if let tab = NotchTab(rawValue: mode) {
            model.tab = tab
            model.expanded = true
        } else if mode == "launcher" || mode == "branch" {
        } else if mode == "edit" || mode == "drop" {
            model.tab = .home
            model.expanded = true
        } else {
            model.expanded = false
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) { [weak self] in
            guard let view = self?.panel.contentView,
                  let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
            view.cacheDisplay(in: view.bounds, to: rep)
            try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: parts[0]))
            self?.model.dropTargeted = false
            self?.model.editingDashboard = false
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
        let h = model.expanded ? model.expandedSize.height : model.notchSize.height + 4
        return NSRect(x: f.midX - w / 2, y: f.maxY - h, width: w, height: h)
    }

    // MARK: Open / close

    private func mouseMoved() {
        let inside = hotRect.insetBy(dx: -2, dy: -2).contains(NSEvent.mouseLocation)
        panel.ignoresMouseEvents = !inside
        if model.hovering != (inside && !model.expanded) {
            model.hovering = inside && !model.expanded
        }
        if inside { pinned = false }
        if !inside, pinned || model.editing { return }
        if inside {
            closeWork?.cancel(); closeWork = nil
            if !model.expanded, openWork == nil {
                let w = DispatchWorkItem { [weak self] in self?.setExpanded(true); self?.openWork = nil }
                openWork = w
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.14, execute: w)
            }
        } else {
            openWork?.cancel(); openWork = nil
            if model.expanded, closeWork == nil, !model.dropTargeted {
                let w = DispatchWorkItem { [weak self] in self?.setExpanded(false); self?.closeWork = nil }
                closeWork = w
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.35, execute: w)
            }
        }
    }

    private func clickedOutside() {
        guard model.expanded, !hotRect.contains(NSEvent.mouseLocation) else { return }
        if model.editing || pinned { collapse() }
    }

    private func collapse() {
        model.editing = false
        pinned = false
        panel.makeFirstResponder(nil)
        setExpanded(false)
    }

    func setExpanded(_ open: Bool) {
        guard model.expanded != open else { return }
        model.hovering = false
        withAnimation(open ? Motion.open : Motion.close) {
            model.expanded = open
            if !open { model.editingDashboard = false }
        }
        panel.ignoresMouseEvents = !open && !hotRect.contains(NSEvent.mouseLocation)
    }

    private func agentEvent() {
        let store = SessionStore.shared
        if store.needsAttention {
            if UserDefaults.standard.object(forKey: "agents.autoOpen") as? Bool ?? true {
                model.tab = .agents
                pinned = true
                setExpanded(true)
                panel.ignoresMouseEvents = false
            }
        } else if let s = store.sessions.filter({ $0.finished != nil }).max(by: { $0.finished! < $1.finished! }),
                  s.state == .done, !model.expanded {
            model.show(Peek(icon: "checkmark.circle.fill", tint: "done", text: "\(s.project) done"))
        }
    }
}

extension UserDefaults {
    @objc dynamic var showInScreenshots: Bool { object(forKey: "showInScreenshots") as? Bool ?? true }
}
