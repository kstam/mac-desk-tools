import Foundation

final class Runner: NSObject, Receiver {
    let settings: Settings
    var hyper: HyperBinding?
    private var running: Process?
    private var last = -Double.infinity

    private let report: (String) -> Void
    private let lockFile: URL
    private let monitor: SessionMonitor

    init(_ settings: Settings, lockFile: URL = RecordingLock.file, monitor: SessionMonitor,
         report: @escaping (String) -> Void) {
        self.lockFile = lockFile
        self.monitor = monitor
        self.settings = settings
        self.report = report
    }

    func trigger(at timestamp: UInt64) { launch(timestamp, requiresHyper: false) }
    func triggerHyper(at timestamp: UInt64) { launch(timestamp, requiresHyper: true) }

    private func permits(_ timestamp: UInt64, requiresHyper: Bool) -> Bool {
        let session = monitor.current()
        guard session != .inactive, monitor.fresh(timestamp, hyper: requiresHyper) else { return false }
        if session == .locked && settings.approvedFingerprint == nil {
            report("Listening. Script blocked while locked. Unlock your Mac or review and allow this script in ChordRunner.")
            return false
        }
        return !requiresHyper || (session != .paused && hyper?.permits(timestamp) == true)
    }

    private func launch(_ timestamp: UInt64, requiresHyper: Bool) {
        DispatchQueue.main.async {
            let now = ProcessInfo.processInfo.systemUptime
            guard getuid() != 0, geteuid() == getuid(), self.running == nil, now - self.last > 1,
                  self.permits(timestamp, requiresHyper: requiresHyper) else { return }
            let permit: FileHandle
            do {
                guard let lock = try RecordingLock.permit(timestamp, at: self.lockFile) else { return }
                permit = lock
            } catch { self.report(String(describing: error)); return }
            defer { try? permit.close() }
            // Configure holds the exclusive lock while saving. A previous
            // listener can outlive the save if a restart is slow or fails.
            let file = self.lockFile.deletingLastPathComponent().appendingPathComponent("config.json")
            guard (try? Settings.read(file)) == self.settings else {
                self.report("Listening. Script blocked. Check the saved settings and save again to restart the listener.")
                return
            }
            let task = Process()
            task.currentDirectoryURL = FileManager.default.homeDirectoryForCurrentUser
            task.standardInput = FileHandle.nullDevice
            task.standardOutput = FileHandle.nullDevice
            task.standardError = FileHandle.nullDevice
            task.terminationHandler = { process in
                DispatchQueue.main.async {
                    self.running = nil
                    self.report("Listening. Last script exit \(process.terminationStatus)")
                }
            }
            let launch: ScriptLaunch
            do {
                launch = try ScriptTrust.prepare(self.settings.script, approved: self.settings.approvedFingerprint)
            } catch {
                self.report("Listening. " + (self.settings.approvedFingerprint == nil ? "Script blocked. \(error)" : Settings.review))
                return
            }
            guard self.permits(timestamp, requiresHyper: requiresHyper) else { return }
            do {
                try launch.start(task)
                self.last = now
                self.running = task
            } catch { self.report("Listening. Failed to run script: \(error)") }
        }
    }
}
