import Foundation

@main
enum RunTest {
    // Flush the runner's queued main-thread delivery before mutating a fixture.
    static func deliver() async {
        await withCheckedContinuation { done in DispatchQueue.main.async { done.resume() } }
    }

    @MainActor
    static func main() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let lock = dir.appendingPathComponent("recording.lock")
        let recording = try RecordingLock.begin(at: lock)
        let recorded = mach_absolute_time()
        let paused = try RecordingLock.permit(recorded, at: lock)
        precondition(paused == nil)
        try RecordingLock.finish(recording)

        // Deliver the original keypress only after the editor has released its lock.
        let delayed = try RecordingLock.permit(recorded, at: lock)
        precondition(delayed == nil)
        let next = try RecordingLock.permit(mach_absolute_time(), at: lock)
        precondition(next != nil)
        do {
            _ = try RecordingLock.begin(at: lock)
            preconditionFailure("Recording started during a launch")
        } catch is Failure {}
        try next?.close()

        // A cutoff from an earlier boot must not suppress a new keypress.
        try Data("previous-boot 18446744073709551615".utf8).write(to: lock)
        let script = dir.appendingPathComponent("script; exit 9")
        try Data("#!/bin/sh\n[ \"$(/usr/bin/id -u)\" = '\(getuid())' ] || exit 10\nexit 7\n".utf8).write(to: script)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: script.path)
        let settings = Settings(shortcut: "ctrl+cmd+j", script: script.path)
        defer { try? FileManager.default.removeItem(at: dir) }
        let file = dir.appendingPathComponent("config.json")
        try settings.save(file)
        var snapshot = HyperSession.active
        let monitor = SessionMonitor(read: { snapshot })
        func setLocked(_ value: Bool) {
            snapshot = value ? .locked : .active
            monitor.transition(value ? .lock : .unlock)
        }
        var reports: [String] = []
        let runner = Runner(settings, lockFile: lock, monitor: monitor) { reports.append($0) }
        alarm(10)
        setLocked(true)
        runner.trigger(at: mach_absolute_time())
        await deliver()
        precondition(reports.count == 1 && reports.removeFirst().contains("blocked while locked"))
        runner.trigger(at: mach_absolute_time())
        setLocked(false)
        await deliver()
        monitor.transition(.resign)
        runner.trigger(at: mach_absolute_time())
        await deliver()
        monitor.transition(.activate)
        precondition(reports.isEmpty)

        // Only ordinary physical matches remain usable during Secure Input.
        let secure = Runner(settings, lockFile: lock, monitor: SessionMonitor(read: { .paused })) { reports.append($0) }
        secure.trigger(at: mach_absolute_time())
        while reports.isEmpty { try await Task.sleep(nanoseconds: 10_000_000) }
        precondition(reports.removeFirst() == "Listening. Last script exit 7")

        let approved = Settings(shortcut: settings.shortcut, script: script.path,
                                approvedFingerprint: try ScriptTrust.fingerprint(script.path))
        try approved.save(file)
        let pinned = Runner(try Settings.read(file), lockFile: lock, monitor: monitor) { reports.append($0) }
        setLocked(true)
        try settings.save(file)
        pinned.trigger(at: mach_absolute_time())
        await deliver()
        precondition(reports.removeFirst().contains("blocked")) // old listener after revocation
        try approved.save(file)
        try Data("#!/bin/sh\nexit 99\n".utf8).write(to: script)
        for locked in [true, false] {
            setLocked(locked)
            pinned.trigger(at: mach_absolute_time())
            await deliver()
            precondition(reports.removeFirst().contains(Settings.review))
        }
        try Settings.configure(settings.shortcut, script.path, .allow(ScriptTrust.fingerprint(script.path)), at: file)
        setLocked(true)
        let current = Runner(try Settings.read(file), lockFile: lock, monitor: monitor) { reports.append($0) }
        current.trigger(at: mach_absolute_time())
        current.trigger(at: mach_absolute_time())
        while reports.isEmpty { try await Task.sleep(nanoseconds: 10_000_000) }
        precondition(reports == ["Listening. Last script exit 99"])
        reports.removeAll()

        // A session change between validation and spawn also cancels launch.
        let test = Settings(shortcut: settings.shortcut, script: "/usr/bin/true")
        try test.save(file)
        var reads = 0
        let changing = SessionMonitor(read: { reads += 1; return reads == 1 ? .active : .locked })
        let interrupted = Runner(test, lockFile: lock, monitor: changing) { reports.append($0) }
        interrupted.trigger(at: mach_absolute_time())
        await deliver()
        precondition(reads == 2 && reports.isEmpty)
        setLocked(false)
        let harmless = Runner(test, lockFile: lock, monitor: monitor) { reports.append($0) }
        harmless.trigger(at: mach_absolute_time())
        while reports.isEmpty { try await Task.sleep(nanoseconds: 10_000_000) }
        precondition(reports == ["Listening. Last script exit 0"])
        print("Recording, session transitions, script approval, revocation and login-user execution checks passed")
    }
}
