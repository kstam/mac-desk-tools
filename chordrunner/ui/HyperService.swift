import Foundation

extension Management {
    private var hyperJob: String { "gui/\(uid)/\(Layout.hyper)" }
    private var hyperFile: URL { folder.appendingPathComponent("hyper.json") }
    private var hyperReport: URL { folder.appendingPathComponent("hyper-status") }

    func stopHyper(confirmOnly: Bool = false) throws {
        if !confirmOnly { _ = try service("hyper", "unregister") }
        for _ in 0..<40 {
            let state = try service("hyper", "status")
            if ["unregistered", "missing"].contains(state), try command.job(hyperJob) == nil {
                for file in [hyperReport, HyperAccess.requestFile(folder)] {
                    if unlink(file.path) != 0 && errno != ENOENT {
                        throw Failure("Cannot clear Hyper Key status.")
                    }
                }
                return
            }
            pause()
        }
        throw Failure("Hyper Key is still stopping. Try again before removing ChordRunner.")
    }

    private func startHyper() throws {
        try HyperAccess.arm(folder)
        do { try enable("hyper") } catch {
            _ = unlink(HyperAccess.requestFile(folder).path)
            throw error
        }
    }

    // A previous registration can still have a live PID and a plausible report.
    // Only act on an unambiguous, known old job, never on a missing field.
    private func obsoleteHyperHash(_ job: String) throws -> String? {
        let marker = "\t\tCHORDRUNNER_SERVICE_CDHASH => "
        let hashes = job.split(separator: "\n").filter { $0.hasPrefix(marker) }.map { String($0.dropFirst(marker.count)) }
        guard hashes.count == 1, let hash = hashes.first,
              hash.count == 40, hash.allSatisfy({ $0.isHexDigit }),
              let env = try installed.plist(Layout.hyperJob)["EnvironmentVariables"] as? [String: String],
              let expected = env["CHORDRUNNER_SERVICE_CDHASH"], hash != expected else { return nil }
        return hash
    }

    // Called once at app launch, independently of script setup and status.
    private func upgradeHyper() throws -> String {
        let settings = try HyperSettings.read(hyperFile)
        guard settings.enabled, try service("hyper", "status") == "enabled",
              let job = try command.job(hyperJob), let old = try obsoleteHyperHash(job),
              try HyperSettings.read(hyperFile) == settings,
              try service("hyper", "status") == "enabled",
              let current = try command.job(hyperJob), try obsoleteHyperHash(current) == old else {
            return "unchanged"
        }
        try stopHyper()
        guard try HyperSettings.read(hyperFile) == settings else {
            throw Failure("Hyper Key settings changed during the upgrade.")
        }
        // An upgrade is not an explicit request to grant new access.
        try enable("hyper")
        return "updated"
    }

    // No setup or repair of the USB detector or script agent here.
    func hyperCommand(_ args: [String]) throws -> String {
        if args == ["upgrade"] { return try upgradeHyper() }
        if args == ["off"] {
            try stopHyper()
            var settings = (try? HyperSettings.read(hyperFile)) ?? HyperSettings()
            settings.enabled = false
            try settings.save(hyperFile)
            return "Off"
        }
        if args.isEmpty || args == ["status"] {
            let settings = try HyperSettings.read(hyperFile)
            let state = try service("hyper", "status")
            if state == "approval" { return "Allow ChordRunner in Login Items & Extensions." }
            let job = try command.job(hyperJob)
            if !settings.enabled && job == nil { return "Off" }
            guard state == "enabled", let job else { return "Stopped. Retry Hyper Key." }
            let snapshot = ListenerJobs(agent: job, helper: nil)
            if snapshot.failure != nil { return "macOS could not launch Hyper Key. Retry Hyper Key." }
            if try obsoleteHyperHash(job) != nil {
                return "An older Hyper Key job is loaded. Click Retry Hyper Key to update it."
            }
            let pid = snapshot.agentPID
            guard let report = ListenerReport(hyperReport), report.pid == pid else {
                return "Waiting for Hyper Key to start…"
            }
            return report.text.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        guard args.count == 2, args.first == "on",
              let key = HyperKey.choices.first(where: { $0.id == args[1] }) else {
            throw Failure("Expected hyper-key status, off, or on KEY. Choose " +
                HyperKey.choices.map(\.id).joined(separator: ", "))
        }
        let state = try service("hyper", "status")
        if state == "approval" { throw Failure("Allow ChordRunner in Login Items & Extensions, then retry.") }
        if state == "enabled" { try stopHyper() }
        try HyperSettings(enabled: true, key: key).save(hyperFile)
        try startHyper()
        return try hyperCommand(["status"])
    }
}
