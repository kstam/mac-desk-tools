import Foundation

// Service registration stays in the installing user’s session. Only macOS
// Installer manages the protected application and records.
extension Management {
    func waitForRemoval() throws {
        // A disappeared PID alone says nothing about the background item.
        // Require both ServiceManagement and launchd to finish the transition.
        for _ in 0..<40 {
            if try !loaded(agentJob) && !loaded(helperJob) {
                let states = try ["helper", "agent"].map { try service($0, "status") }
                if states.allSatisfy({ $0 == "unregistered" || $0 == "missing" }) { return }
                if states.contains("approval") {
                    throw Failure("Allow ChordRunner in Login Items & Extensions before continuing.")
                }
            }
            pause()
        }
        throw Failure("Previous jobs are still stopping. Reopen ChordRunner in Applications to continue.")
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
            for kind in ["agent", "helper"] { _ = try service(kind, "unregister") }
            try waitForRemoval()
        }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true,
                                                attributes: [.posixPermissions: 0o700])
        try receipt.text.write(to: activation, atomically: true, encoding: .utf8)
        try finishSetup(resume: update && agent == "enabled")
        return "ready"
    }

    func uninstall(forInstaller: Bool = false) throws -> String {
        for kind in ["agent", "helper"] { _ = try service(kind, "unregister") }
        try waitForRemoval()
        try clearStatus()
        if unlink(activation.path) != 0 && errno != ENOENT { throw Failure("Cannot clear setup status.") }
        let (code, _) = try command.run(["/usr/bin/tccutil", "reset", "ListenEvent", Layout.helper])
        if forInstaller { return (code == 0 ? RemovalResult.stopped : .resetFailed).rawValue }
        let reminder = code == 0 ? "" : " Remove ChordRunnerHelper from Input Monitoring."
        return "Services stopped. Run Remove ChordRunner.pkg to remove the app. Your settings and script will be kept." + reminder
    }
}
