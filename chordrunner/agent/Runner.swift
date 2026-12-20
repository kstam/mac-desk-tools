import Foundation

final class Runner: NSObject, Receiver {
    let settings: Settings
    var hyper: HyperBinding?
    private var running: Process?
    private var last = -Double.infinity

    private let report: (String) -> Void
    private let lockFile: URL

    init(_ settings: Settings, lockFile: URL = RecordingLock.file,
         report: @escaping (String) -> Void) {
        self.lockFile = lockFile
        self.settings = settings
        self.report = report
    }

    func trigger(at timestamp: UInt64) { launch(timestamp, requiresHyper: false) }
    func triggerHyper(at timestamp: UInt64) { launch(timestamp, requiresHyper: true) }

    private func launch(_ timestamp: UInt64, requiresHyper: Bool) {
        DispatchQueue.main.async {
            if requiresHyper && self.hyper?.permits(timestamp) != true { return }
            let now = ProcessInfo.processInfo.systemUptime
            guard getuid() != 0, geteuid() != 0, self.running == nil, now - self.last > 1 else { return }
            let permit: FileHandle
            do {
                guard let lock = try RecordingLock.permit(timestamp, at: self.lockFile) else { return }
                permit = lock
            } catch { self.report(String(describing: error)); return }
            defer { try? permit.close() }
            let task = Process()
            task.executableURL = URL(fileURLWithPath: self.settings.script)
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
            do {
                try task.run()
                self.last = now
                self.running = task
            } catch { self.report("Listening. Failed to run script: \(error.localizedDescription)") }
        }
    }
}
