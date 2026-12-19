import Foundation

@main
enum RunTest {
    static func main() throws {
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
        let test = Settings(shortcut: settings.shortcut, script: "/usr/bin/true")
        let harmless = Runner(test, lockFile: lock) { message in
            try? FileManager.default.removeItem(at: dir)
            precondition(message == "Listening. Last script exit 0")
            print("Recording lock, delayed keypress and login-user script checks passed")
            exit(0)
        }
        let runner = Runner(settings, lockFile: lock) { message in
            precondition(message == "Listening. Last script exit 7")
            harmless.trigger(at: mach_absolute_time())
        }
        alarm(10)
        runner.trigger(at: mach_absolute_time())
        dispatchMain()
    }
}
