import Foundation

// Management runs as the login user. Only the fixed install/removal operations
// use an administrator prompt. The agent and its script never run as root.
struct Command {
    var run: ([String]) throws -> (Int32, String) = { args in
        let task = Process()
        task.executableURL = URL(fileURLWithPath: args[0])
        task.arguments = Array(args.dropFirst())
        let pipe = Pipe()
        task.standardOutput = pipe
        task.standardError = pipe
        try task.run()
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        task.waitUntilExit()
        return (task.terminationStatus, String(decoding: data, as: UTF8.self)
            .trimmingCharacters(in: .whitespacesAndNewlines))
    }

    @discardableResult
    func callAsFunction(_ args: String...) throws -> String {
        let (code, output) = try run(args)
        guard code == 0 else { throw Failure(output.isEmpty ? "\(args[0]) failed (\(code))" : output) }
        return output
    }
}

struct Management {
    var uid = getuid()
    var command = Command()
    var folder = Settings.folder
    var pause: () -> Void = { Thread.sleep(forTimeInterval: 0.25) }
    var installed = Layout.installed
    var statusFile: URL { folder.appendingPathComponent("status") }
    var agentJob: String { "gui/\(uid)/\(Layout.agent)" }
    var helperJob: String { "system/\(Layout.helper)" }

    func service(_ kind: String, _ action: String) throws -> String {
        try command(installed.path(Layout.control), "--service", kind, action)
    }

    func enable(_ kind: String) throws {
        let state = try service(kind, "register")
        if state == "approval" {
            throw Failure("Allow ChordRunner in System Settings → General → Login Items & Extensions. Then open ChordRunner in Applications and click Save.")
        }
        guard state == "enabled" else { throw Failure("ChordRunner \(kind) is \(state).") }
    }

    func loaded(_ job: String, requirePID: Bool = false) throws -> Bool {
        let (code, text) = try command.run(["/bin/launchctl", "print", job])
        return code == 0 && (!requirePID || text.split(separator: "\n").contains {
            $0.hasPrefix("\tpid = ") && (Int32($0.dropFirst(7)) ?? 0) > 0
        })
    }

    func clearStatus() throws {
        if unlink(statusFile.path) != 0 && errno != ENOENT { throw Failure("Cannot clear listener status.") }
    }

    func status() throws -> String {
        for kind in ["helper", "agent"] {
            let state = try service(kind, "status")
            guard state == "enabled" else { throw Failure("Stopped. ChordRunner \(kind): \(state)") }
        }
        guard try loaded(agentJob, requirePID: true), try loaded(helperJob, requirePID: true),
              let text = try? String(contentsOf: statusFile, encoding: .utf8) else { throw Failure("Stopped") }
        guard text.hasPrefix("Listening") else { throw Failure(text) }
        return text + (try String(contentsOf: folder.appendingPathComponent("config.json"), encoding: .utf8))
    }

    func startAgent() throws -> String {
        try clearStatus()
        let restart = try loaded(agentJob)
        try enable("agent")
        if restart { try command("/bin/launchctl", "kickstart", "-k", agentJob) }
        var last = ""
        for _ in 0..<60 {
            pause()
            last = (try? String(contentsOf: statusFile, encoding: .utf8)) ?? ""
            if last.hasPrefix("Listening"), try loaded(agentJob, requirePID: true),
               try loaded(helperJob, requirePID: true) { return last }
        }
        if last.hasPrefix("Listening") { throw Failure("Listener exited during configuration.") }
        throw Failure(last.isEmpty ? "Agent did not report ready." : last)
    }

    func finishSetup(resume: Bool) throws {
        // After Finder Replace, a service may still be settling even after
        // unregister completed. Never repeat a pending or approved request.
        var state = try service("helper", "register")
        if state == "settling" {
            for _ in 0..<4 { pause() }
            state = try service("helper", "status")
            if state == "unregistered", try !loaded(helperJob) {
                state = try service("helper", "register")
            }
        }
        guard state == "enabled" else {
            if state == "approval" {
                throw Failure("Allow ChordRunner in System Settings → General → Login Items & Extensions. Then click Continue.")
            }
            throw Failure("Keyboard helper registration did not complete (\(state)). Check Login Items & Extensions.")
        }
        // Uninstall keeps the user's settings. Only resume a previously
        // enabled agent on upgrade. A fresh install requires an explicit Save.
        if resume, FileManager.default.fileExists(atPath: folder.appendingPathComponent("config.json").path),
           try !loaded(agentJob) { _ = try startAgent() }
    }

    func configure(_ shortcut: String, _ script: String) throws -> String {
        try enable("helper")
        try command(installed.path(Layout.runner), "configure", shortcut, script)
        return try startAgent()
    }

    func handle(_ args: [String]) throws -> String {
        guard uid >= 501, geteuid() == uid else { throw Failure("Run as your normal login user.") }
        if args == ["--help"] { return "chordrunner status | configure SHORTCUT SCRIPT | uninstall" }
        let source = Layout(root: Bundle.main.bundleURL.path)
        if args == ["verify"] {
            try source.verify(command)
            return "Verified ChordRunner package."
        }
        if args == ["launch"] || args == ["setup"] {
            guard source.root == installed.root else { throw Failure("Open ChordRunner from Applications.") }
            return try prepare(allowSetup: args == ["setup"])
        }
        if args == ["install"] || args == ["update"] {
            return try install(source, updating: args == ["update"])
        }
        if args == ["activate"] || args == ["resume"] {
            guard source.root == installed.root else { throw Failure("Open ChordRunner from Applications.") }
            try installed.verifyApproved(command, owner: uid)
            try finishSetup(resume: args == ["resume"])
            return "ready"
        }
        try installed.verify(command, owner: uid)
        if args == ["status"] { return try status() }
        if args == ["uninstall"] { return try uninstall() }
        if args.count == 3 && args.first == "configure" { return try configure(args[1], args[2]) }
        throw Failure("Expected status, configure SHORTCUT SCRIPT, or uninstall.")
    }
}
