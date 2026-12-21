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
            if kind == "hyper" {
                throw Failure("Allow ChordRunner in Login Items & Extensions, then return to Hyper Key.")
            }
            throw Failure("Allow ChordRunner in System Settings → General → Login Items & Extensions. Then open ChordRunner in Applications and click Save.")
        }
        guard state == "enabled" else { throw Failure("ChordRunner \(kind) is \(state).") }
    }

    func jobs() throws -> ListenerJobs {
        try ListenerJobs(agent: command.job(agentJob), helper: command.job(helperJob))
    }

    func checkJobs() throws -> ListenerJobs {
        let snapshot = try jobs()
        if let failure = snapshot.failure { throw Failure(failure) }
        return snapshot
    }

    func clearStatus() throws {
        if unlink(statusFile.path) != 0 && errno != ENOENT { throw Failure("Cannot clear listener status.") }
    }

    // Repair may have already unregistered the agent when its exit timed out.
    // Keep the helper failure visible through that transition. Pending approval
    // always wins, and an absent agent alone is never a reason to repair.
    func listenerJobs() throws -> ListenerJobs {
        let helper = try service("helper", "status")
        guard helper == "enabled" else { throw Failure("Stopped. ChordRunner helper: \(helper)") }
        let agent = try service("agent", "status")
        if agent == "enabled" { return try jobs() }
        if agent == "unregistered" {
            let snapshot = try jobs()
            if snapshot.helperFailed { return snapshot }
        }
        throw Failure("Stopped. ChordRunner agent: \(agent)")
    }

    private func verifiedConfig(_ report: ListenerReport) throws -> (Data, Settings) {
        let data = try Data(contentsOf: folder.appendingPathComponent("config.json"))
        let settings = try JSONDecoder().decode(Settings.self, from: data)
        guard let env = try installed.plist(Layout.agentJob)["EnvironmentVariables"] as? [String: String],
              let build = env["CHORDRUNNER_SERVICE_CDHASH"],
              try report.binding == ListenerReport.identity(settings, build: build) else {
            throw Failure(ListenerReport.restart)
        }
        return (data, settings)
    }

    func status() throws -> String {
        let snapshot = try listenerJobs()
        if let failure = snapshot.failure { throw Failure(failure) }
        guard let report = ListenerReport(statusFile) else { throw Failure("Stopped") }
        // A device error may be the agent's last report before it exits.
        if KeyboardStatus.isFailure(report.text), snapshot.agentPID == nil || snapshot.agentPID == report.pid {
            throw Failure(report.text)
        }
        guard snapshot.running, snapshot.agentPID == report.pid else { throw Failure("Stopped") }
        guard report.text.hasPrefix("Listening") else { throw Failure(report.text) }
        let (data, settings) = try verifiedConfig(report)
        let blocked = settings.approvedFingerprint != nil && (try? settings.validate()) == nil
        let summary: String
        if blocked { summary = "Listening. \(Settings.review)\n" }
        else if report.text.hasPrefix("Listening. Script approval required") { summary = "Listening\n" }
        else { summary = report.text + (report.text.hasSuffix("\n") ? "" : "\n") }
        let permission = blocked ? "Blocked" : (settings.approvedFingerprint == nil ? "Off" : "On")
        return summary + "Allow while Mac is locked: \(permission)\n" + String(decoding: data, as: UTF8.self)
    }

    func startAgent(register: Bool = true) throws -> String {
        var refreshed = Set<ListenerJobs.Service>()
        func snapshot() throws -> ListenerJobs? {
            if !register { return try checkJobs() }
            return try startupJobs(refreshed: &refreshed)
        }
        while true {
            if let result = try startOnce(register: register, snapshot: snapshot) { return result }
        }
    }

    private func startOnce(register: Bool, snapshot: () throws -> ListenerJobs?) throws -> String? {
        // Invalidate the last test even if launchd rejects this attempt.
        try clearStatus()
        guard let previous = try snapshot() else { return nil }
        if register { try enable("agent") }
        if previous.agentLoaded { try command("/bin/launchctl", "kickstart", "-k", agentJob) }
        var last = ""
        for attempt in 1...60 {
            pause()
            let report = ListenerReport(statusFile)
            // Poll launchd once per second while waiting for the XPC reply.
            let connecting = report == nil || report?.text == "Connecting\n"
            if connecting && !attempt.isMultiple(of: 4) { continue }
            guard let snapshot = try snapshot() else { return nil }
            // The outgoing agent can still write after clearStatus().
            guard let report, report.pid != previous.agentPID,
                  snapshot.agentPID == nil || report.pid == snapshot.agentPID else { continue }
            last = report.text
            if KeyboardStatus.isFailure(last) { throw Failure(last) }
            if snapshot.running && last.hasPrefix("Listening") {
                _ = try verifiedConfig(report)
                return last
            }
        }
        if last.hasPrefix("Listening") { throw Failure("Listener exited during configuration.") }
        if last.trimmingCharacters(in: .whitespacesAndNewlines) == "Connecting" {
            throw Failure("The login agent timed out waiting for the keyboard helper. Check Login Items & Extensions.")
        }
        throw Failure(last.isEmpty ? "Agent did not report ready." : last)
    }

    func registerHelper(nextAction: String) throws {
        // After a package update, a service may still be settling even after
        // unregister completed. Never repeat a pending or approved request.
        var state = try service("helper", "register")
        if state == "settling" {
            for _ in 0..<4 { pause() }
            state = try service("helper", "status")
            if state == "unregistered", try command.job(helperJob) == nil {
                state = try service("helper", "register")
            }
        }
        guard state == "enabled" else {
            if state == "approval" {
                throw Failure("Allow ChordRunner in System Settings → General → Login Items & Extensions. Then click \(nextAction).")
            }
            throw Failure("Keyboard helper registration did not complete (\(state)). Check Login Items & Extensions.")
        }
    }

    func finishSetup(resume: Bool) throws {
        try registerHelper(nextAction: "Continue")
        // Uninstall keeps the user's settings. Only resume a previously
        // enabled agent on upgrade. A fresh install requires an explicit Save.
        if resume, FileManager.default.fileExists(atPath: folder.appendingPathComponent("config.json").path),
           try command.job(agentJob) == nil { _ = try startAgent() }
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
              let report = ListenerReport(statusFile), report.text.hasPrefix(KeyboardStatus.denied),
              try checkJobs().agentPID == report.pid else { return try status() }
        _ = try Settings.read(folder.appendingPathComponent("config.json"))
        return try startAgent(register: false)
    }

    func configure(_ shortcut: String, _ script: String, _ permission: Settings.Permission = .preserve,
                   receipt: Receipt? = nil) throws -> String {
        let runner = installed.path(Layout.runner)
        // Save an exact revocation before asking macOS to start anything.
        // A missing executable or a disabled service cannot strand approval.
        let binding = Settings(shortcut: shortcut, script: script)
        let revoked: Bool
        if case .disallow = permission, binding.revokesApproval(at: folder.appendingPathComponent("config.json")) {
            try command(runner, "configure", shortcut, script, "--disallow-locked")
            revoked = true
            try clearStatus()
            do { try binding.validateBinding() }
            catch { return "Locked use disabled. Fix the script and save again to restart the listener. \(error)" }
        } else { revoked = false }

        if let receipt, try prepareServices(receipt, allowSetup: true) != "ready" {
            throw Failure("Allow ChordRunner in Login Items & Extensions before saving.")
        }
        try enable("helper")
        if !revoked {
            switch permission {
            case .preserve: try command(runner, "configure", shortcut, script)
            case .disallow: try command(runner, "configure", shortcut, script, "--disallow-locked")
            case .allow(let fingerprint): try command(runner, "configure", shortcut, script, "--allow-locked", fingerprint)
            }
        }
        return try startAgent()
    }

    func handle(_ args: [String]) throws -> String {
        guard uid >= 501, geteuid() == uid else { throw Failure("Run as your normal login user.") }
        if args == ["--help"] { return "chordrunner status | \(Settings.usage) | repair | uninstall | hyper-key [status|off|on KEY]" }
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
        if args.first == "hyper-key" { return try hyperCommand(Array(args.dropFirst())) }
        if args == ["status"] { return try status() }
        if args == ["repair"] { return try repair() }
        if args == ["check-input"] || args == ["request-input"] {
            return try inputAccess(request: args == ["request-input"])
        }
        if args == ["retry-input"] { return try retryInput() }
        if args == ["removal-package"] {
            try RemovalPackage.installed.verify(for: receipt)
            return RemovalPackage.installed.url.path
        }
        if args == ["prepare-removal"] { return try prepareRemoval() }
        if args == ["confirm-removal"] { return try prepareRemoval(confirmOnly: true) }
        if args == ["uninstall"] { return try uninstall() }
        if args.first == "configure" {
            guard args.count >= 3 else { throw Failure("Expected \(Settings.usage)") }
            // Bind a CLI approval before setup can prompt or restart services.
            let permission = try Settings.Permission(Array(args.dropFirst(3)), script: args[2])
            return try configure(args[1], args[2], permission, receipt: receipt)
        }
        throw Failure("Expected status, \(Settings.usage), repair, or uninstall.")
    }
}
