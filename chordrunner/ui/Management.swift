import Foundation

struct Management {
    var uid = getuid()
    var command = Command()
    var folder = Settings.folder
    var home = NSHomeDirectory()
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
        guard let text = try command.job(job) else { return false }
        return !requirePID || text.split(separator: "\n").contains {
            $0.hasPrefix("\tpid = ") && (Int32($0.dropFirst(7)) ?? 0) > 0
        }
    }

    func clearStatus() throws {
        if unlink(statusFile.path) != 0 && errno != ENOENT { throw Failure("Cannot clear listener status.") }
    }

    func status() throws -> String {
        for kind in ["helper", "agent"] {
            let state = try service(kind, "status")
            guard state == "enabled" else { throw Failure("Stopped. ChordRunner \(kind): \(state)") }
        }
        guard let text = try? String(contentsOf: statusFile, encoding: .utf8) else { throw Failure("Stopped") }
        if KeyboardStatus.isFailure(text) { throw Failure(text) }
        guard try loaded(agentJob, requirePID: true), try loaded(helperJob, requirePID: true) else {
            throw Failure("Stopped")
        }
        guard text.hasPrefix("Listening") else { throw Failure(text) }
        return text + (try String(contentsOf: folder.appendingPathComponent("config.json"), encoding: .utf8))
    }

    func startAgent(register: Bool = true) throws -> String {
        try clearStatus()
        let restart = try loaded(agentJob)
        if register { try enable("agent") }
        if restart { try command("/bin/launchctl", "kickstart", "-k", agentJob) }
        var last = ""
        for _ in 0..<60 {
            pause()
            last = (try? String(contentsOf: statusFile, encoding: .utf8)) ?? ""
            if KeyboardStatus.isFailure(last) { throw Failure(last) }
            if last.hasPrefix("Listening"), try loaded(agentJob, requirePID: true),
               try loaded(helperJob, requirePID: true) { return last }
        }
        if last.hasPrefix("Listening") { throw Failure("Listener exited during configuration.") }
        throw Failure(last.isEmpty ? "Agent did not report ready." : last)
    }

    func finishSetup(resume: Bool) throws {
        // After a package update, a service may still be settling even after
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

    func inputAccess(request: Bool) throws -> String {
        // Use Launch Services so the privacy check runs in the helper bundle,
        // outside the settings app, without invoking the privileged daemon.
        let fm = FileManager.default
        let dir = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try fm.createDirectory(at: dir, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        defer { try? fm.removeItem(at: dir) }
        let reply = dir.appendingPathComponent("access")
        try Data().write(to: reply)
        try command("/usr/bin/open", "-n", "-g", "--stdout", reply.path, installed.path(Layout.app),
                    "--args", request ? "--request-input" : "--check-input")
        // A fast helper can exit before open -W attaches. Wait for a complete
        // reply instead, with a bound if Launch Services never starts it.
        for _ in 0..<40 {
            let value = try String(contentsOf: reply, encoding: .utf8)
            if ["granted\n", "denied\n", "unknown\n"].contains(value) { return String(value.dropLast()) }
            pause()
        }
        throw Failure("ChordRunnerHelper could not report access. Check Input Monitoring in System Settings.")
    }

    func retryInput() throws -> String {
        // Only retry an already configured, enabled listener. Never rewrite a
        // draft, register a disabled agent or run the selected script here.
        guard try service("helper", "status") == "enabled", try service("agent", "status") == "enabled",
              let last = try? String(contentsOf: statusFile, encoding: .utf8),
              last.hasPrefix(KeyboardStatus.denied) else { return try status() }
        _ = try Settings.read(folder.appendingPathComponent("config.json"))
        return try startAgent(register: false)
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
        let receipt = try installed.verifyApproved(command, owner: uid)
        if args == ["status"] { return try status() }
        if args == ["check-input"] || args == ["request-input"] {
            return try inputAccess(request: args == ["request-input"])
        }
        if args == ["retry-input"] { return try retryInput() }
        if args == ["removal-package"] {
            try RemovalPackage.installed.verify(for: receipt)
            return RemovalPackage.installed.url.path
        }
        if args == ["prepare-removal"] { return try uninstall(forInstaller: true) }
        if args == ["uninstall"] { return try uninstall() }
        if args.count == 3 && args.first == "configure" {
            guard try prepareServices(receipt, allowSetup: true) == "ready" else {
                throw Failure("Allow ChordRunner in Login Items & Extensions before saving.")
            }
            return try configure(args[1], args[2])
        }
        throw Failure("Expected status, configure SHORTCUT SCRIPT, or uninstall.")
    }
}
