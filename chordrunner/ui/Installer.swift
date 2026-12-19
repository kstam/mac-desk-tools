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
        _ = try Settings.read(folder.appendingPathComponent("config.json"))
        try stopServices()
        try clearStatus()
        try registerHelper(nextAction: "Save")
        return try startAgent()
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

    func uninstall(forInstaller: Bool = false) throws -> String {
        try stopServices()
        try clearStatus()
        if unlink(activation.path) != 0 && errno != ENOENT { throw Failure("Cannot clear setup status.") }
        let (code, _) = try command.run(["/usr/bin/tccutil", "reset", "ListenEvent", Layout.helper])
        if forInstaller { return (code == 0 ? RemovalResult.stopped : .resetFailed).rawValue }
        let reminder = code == 0 ? "" : " Remove ChordRunnerHelper from Input Monitoring."
        return "Services stopped. Run Remove ChordRunner.pkg to remove the app. Your settings and script will be kept." + reminder
    }
}
