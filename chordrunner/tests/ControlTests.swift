import Foundation

@main
enum ControlTests {
    static func main() async {
        for executable in [nil, URL(fileURLWithPath: "/missing-\(UUID())")] {
            let (ok, message) = await Control.run(["setup"], executable: executable)
            precondition(!ok && message.contains("ChordRunner"))
        }

        // Run disposable children instead of invoking the installed app.
        func run(_ script: String) async -> (Bool, String) {
            await Control.run(["-c", script], executable: URL(fileURLWithPath: "/bin/sh"))
        }
        let reply = await run("echo ready")
        precondition(reply == (true, "ready"))
        let failure = await run("echo 'Allow ChordRunner in Login Items.' >&2; exit 1")
        precondition(failure == (false, "Allow ChordRunner in Login Items."))

        for (script, detail) in [
            ("exit 0", "no result"),
            ("echo '   ' >&2; exit 17", "exit 17"),
            ("kill -KILL $$", "signal \(SIGKILL)")
        ] {
            let (ok, message) = await run(script)
            precondition(!ok && message.contains(detail) && message.contains("administrator"), message)
        }

        let (ok, message) = await run("echo ready; kill -KILL $$")
        precondition(!ok && message.contains("interrupted") && message.contains("ready"))
        print("Setup command replies, missing executables and interrupted process checks passed")
    }
}
