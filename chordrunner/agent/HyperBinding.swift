import Foundation

// Only the login agent reads user settings. Observe atomic replacements of
// hyper.json and hyper-status without starting or controlling the remapper.
final class HyperBinding {
    private struct Source: Equatable {
        let pid: Int32
        let usage: UInt32
        let session: HyperSession
    }

    private let folder: URL
    private let running: (Int32) -> Bool
    private let session: () -> HyperSession
    private var watcher: DispatchSourceFileSystemObject?
    private var source: Source?
    private var generation = 0
    private var since: UInt64 = .max

    init(folder: URL, running: @escaping (Int32) -> Bool,
         session: @escaping () -> HyperSession = { .current() }) {
        self.folder = folder
        self.running = running
        self.session = session
    }

    private func current() -> Source? {
        guard let settings = try? HyperSettings.read(folder.appendingPathComponent("hyper.json")),
              settings.enabled, let report = ListenerReport(folder.appendingPathComponent("hyper-status")),
              running(report.pid) else { return nil }
        let text = report.text.trimmingCharacters(in: .whitespacesAndNewlines)
        let modes: [HyperSession] = [.active, .locked]
        guard let mode = modes.first(where: { $0.status(for: settings.key) == text }) else { return nil }
        // A lock transition re-arms the same usage so the helper drops
        // any Hyper key held in the previous session state.
        return Source(pid: report.pid, usage: settings.key.usage, session: mode)
    }

    func watch(select: @escaping (UInt32, @escaping () -> Void) -> Void) {
        let fd = open(folder.path, O_EVTONLY | O_CLOEXEC | O_DIRECTORY)
        guard fd >= 0 else { return }
        let events = DispatchSource.makeFileSystemObjectSource(fileDescriptor: fd, eventMask: .write, queue: .main)
        let refresh = { [weak self] in
            guard let self else { return }
            let next = self.current()
            guard self.source != next else { return }
            self.source = next
            // Reject in-flight matches until the helper has switched keys.
            self.since = .max
            self.generation += 1
            let request = self.generation
            select(next?.usage ?? 0) { [weak self] in
                DispatchQueue.main.async {
                    guard let self, self.generation == request else { return }
                    self.since = mach_absolute_time()
                }
            }
        }
        events.setRegistrationHandler(handler: refresh)
        events.setEventHandler(handler: refresh)
        events.setCancelHandler { close(fd) }
        watcher = events
        events.resume()
    }

    deinit { watcher?.cancel() }

    // Recheck on delivery. The remapper can quit, pause or change keys
    // before the directory notification or an earlier XPC match arrives.
    func permits(_ timestamp: UInt64) -> Bool {
        guard let source, timestamp > since, source == current() else { return false }
        return session() == source.session
    }
}
