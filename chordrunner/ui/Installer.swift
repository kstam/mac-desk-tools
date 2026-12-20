import Foundation

// Service registration stays in the installing user’s session. Only macOS
// Installer manages the protected application and records.
extension Management {
    func waitForRemoval(agentOnly: Bool = false) throws {
        // A disappeared PID alone says nothing about the background item.
        // Require both ServiceManagement and launchd to finish the transition.
        for _ in 0..<40 {
            if try command.job(agentJob) == nil && (agentOnly || command.job(helperJob) == nil) {
                let states = try (agentOnly ? ["agent"] : ["agent", "helper"]).map { try service($0, "status") }
                if states.allSatisfy({ $0 == "unregistered" || $0 == "missing" }) { return }
                if states.contains("approval") {
                    throw Failure("Allow ChordRunner in Login Items & Extensions before continuing.")
                }
            }
            pause()
        }
        throw Failure("Previous jobs are still stopping. Reopen ChordRunner in Applications to continue.")
    }

    // The keep-alive agent connects to the helper on demand. Do not let a
    // reconnect race the removal or replacement of its Mach service.
    private func stopServices() throws {
        _ = try service("agent", "unregister")
        try waitForRemoval(agentOnly: true)
        _ = try service("helper", "unregister")
        try waitForRemoval()
    }

    func repair() throws -> String {
        // Recheck the live failure. A stale error in a window must never
        // tear down a working listener or re-enable a disabled service.
        guard try listenerJobs().failure != nil else { return try status() }
        try replaceServices()
        return try startAgent()
    }

    private func replaceServices() throws {
        _ = try Settings.read(folder.appendingPathComponent("config.json"))
        try stopServices()
        try clearStatus()
        try registerHelper(nextAction: "Save")
    }

    // Only a start requested by setup, Save or repair may replace jobs.
    // A nil result tells the caller to start again with a fresh agent PID.
    func startupJobs(refreshed: inout Set<ListenerJobs.Service>) throws -> ListenerJobs? {
        var snapshot = try jobs()
        guard let failure = snapshot.failure else { return snapshot }
        guard let update = snapshot.pendingUpdate, !refreshed.contains(update.service) else {
            throw Failure(failure)
        }

        // Give launchd its throttled second spawn. The agent and the
        // on-demand helper can encounter stale requirements in succession.
        for second in 1...25 {
            for _ in 0..<4 { pause() }
            snapshot = try jobs()
            guard let current = snapshot.failure else { return snapshot }
            guard snapshot.pendingUpdate == update else { throw Failure(current) }
            guard snapshot.retried else { continue }
            let states = try ["helper", "agent"].map { try service($0, "status") }
            if states.contains("approval") {
                // A replacement item can be awaiting the user's decision.
                // Only observe it. Never register over a pending approval.
                if second < 25 { continue }
                throw Failure("Allow ChordRunner in Login Items & Extensions, then click Save.")
            }
            guard states.allSatisfy({ $0 == "enabled" }) else { throw Failure(current) }
            // Status queries span separate processes. Recheck the same
            // failing item immediately before touching either registration.
            let live = try jobs()
            guard let message = live.failure else { return live }
            guard live.pendingUpdate == update, live.retried else { throw Failure(message) }
            try replaceServices()
            refreshed.insert(update.service)
            return nil
        }
        throw Failure(snapshot.failure ?? failure)
    }

    private var activation: URL { folder.appendingPathComponent("activated") }

    func prepare(allowSetup: Bool) throws -> String {
        let receipt = try installed.verifyApproved(command, owner: uid)
        return try prepareServices(receipt, allowSetup: allowSetup)
    }

    func prepareServices(_ receipt: Receipt, allowSetup: Bool) throws -> String {
        let oldAgent = home + "/Library/LaunchAgents/local.chordrunner.agent.plist"
        guard !Layout(root: oldAgent).exists else {
            throw Failure("Remove the previous standalone ChordRunner agent before setup.")
        }
        let helper = try service("helper", "status")
        let agent = try service("agent", "status")
        if helper == "approval" || agent == "approval" { return "permissions" }

        // This per-user marker only decides whether to refresh SMAppService.
        // Registration independently checks the root-owned installation receipt.
        let refreshed = (try? String(contentsOf: activation, encoding: .utf8)) == receipt.text
        if refreshed && helper == "enabled" { return "ready" }
        let update = !refreshed && (helper == "enabled" || agent == "enabled")
        guard allowSetup else { return update ? "update" : "install" }
        if update {
            try stopServices()
        } else if helper != "enabled" && agent != "enabled" {
            // A reinstall can report both services unregistered before
            // launchd has released the previous jobs with these labels.
            try waitForRemoval()
        }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true,
                                                attributes: [.posixPermissions: 0o700])
        try receipt.text.write(to: activation, atomically: true, encoding: .utf8)
        try finishSetup(resume: update && agent == "enabled")
        return "ready"
    }

    func prepareRemoval(confirmOnly: Bool = false) throws -> String {
        // On a lost reply, independently check launchd and ServiceManagement.
        // Never repeat unregister or clear state while a job might still exist.
        if confirmOnly { try waitForRemoval() }
        else { try stopServices() }
        try stopHyper(confirmOnly: confirmOnly)
        try clearStatus()
        if unlink(activation.path) != 0 && errno != ENOENT { throw Failure("Cannot clear setup status.") }
        return RemovalPackage.stopped
    }

    func uninstall() throws -> String {
        _ = try prepareRemoval()
        let (code, _) = try command.run(["/usr/bin/tccutil", "reset", "ListenEvent", Layout.helper])
        let reminder = code == 0 ? "" : " Remove ChordRunnerHelper from Input Monitoring."
        return "Services stopped. Run Remove ChordRunner.pkg to remove the app. Your settings and script will be kept." + reminder
    }
}
