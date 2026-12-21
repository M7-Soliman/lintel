import Foundation

/// Accepts connections from `Lintel hook` processes and hands decoded events to the store.
final class HookServer {
    struct Incoming {
        let payload: [String: Any]
        let env: [String: String]
        let fd: Int32   // still open only for PermissionRequest
    }

    private var listenFD: Int32 = -1
    private let onEvent: (Incoming) -> Void

    init(onEvent: @escaping (Incoming) -> Void) {
        self.onEvent = onEvent
    }

    func start() {
        signal(SIGPIPE, SIG_IGN)
        listenFD = UnixSocket.listen(path: Paths.socket)
        guard listenFD >= 0 else {
            NSLog("Lintel: could not listen on \(Paths.socket)")
            return
        }
        let fd = listenFD
        Thread.detachNewThread { [weak self] in
            while true {
                let client = accept(fd, nil, nil)
                if client < 0 { if errno == EINTR { continue } else { break } }
                var one: Int32 = 1
                setsockopt(client, SOL_SOCKET, SO_NOSIGPIPE, &one, socklen_t(MemoryLayout<Int32>.size))
                DispatchQueue.global(qos: .userInitiated).async { self?.handle(client) }
            }
        }
    }

    func stop() {
        if listenFD >= 0 { close(listenFD) }
        unlink(Paths.socket)
    }

    private func handle(_ fd: Int32) {
        guard let line = UnixSocket.readLine(fd),
              let obj = (try? JSONSerialization.jsonObject(with: line)) as? [String: Any],
              let payload = obj["payload"] as? [String: Any] else {
            close(fd); return
        }
        let env = obj["env"] as? [String: String] ?? [:]
        let isPermission = (payload["hook_event_name"] as? String) == "PermissionRequest"
        if !isPermission { close(fd) }
        let incoming = Incoming(payload: payload, env: env, fd: isPermission ? fd : -1)
        DispatchQueue.main.async { self.onEvent(incoming) }
    }
}
