import Foundation

// Use an actual executable with spaces and shell syntax in its name.
@main
enum RunTest {
    static func main() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: false)
        let script = dir.appendingPathComponent("script; exit 9")
        try Data("#!/bin/sh\n[ \"$(/usr/bin/id -u)\" = '\(getuid())' ] || exit 10\nexit 7\n".utf8).write(to: script)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: script.path)
        let settings = Settings(shortcut: "ctrl+cmd+j", script: script.path)
        let runner = Runner(settings) { message in
            try? FileManager.default.removeItem(at: dir)
            precondition(message == "Listening. Last script exit 7")
            print("Script ran as the login user and reported its exit code")
            exit(0)
        }
        alarm(10)
        runner.trigger()
        dispatchMain()
    }
}
