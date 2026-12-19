import Foundation

// The package embeds the expected receipt at build time. Recheck the console
// login and the delivered app before publishing any authorization records.
struct PackagePolicy {
    let uid: uid_t
    let expected: Receipt

    var pending: String { "\(uid) \(expected.text)" }

    func checkInstall(owner: uid_t?, previous: Receipt?, existing: Receipt?, staged: String?) throws {
        guard uid >= 501, uid < uid_t.max else { throw Failure("Sign in to a local user account first.") }
        if let owner {
            guard owner == uid else { throw Failure("ChordRunner belongs to another login account.") }
        } else if previous != nil {
            throw Failure("The owner record is missing.")
        }
        if let previous { try expected.checkUpgrade(from: previous) }
        if let existing {
            // Retry the same package after an interrupted postinstall.
            if staged == pending && existing == expected { return }
            guard owner != nil, existing == previous else {
                throw Failure("The existing app does not match its records. Review it before installing.")
            }
        } else if owner != nil || previous != nil {
            throw Failure("The previous installation is incomplete. Check its protected records.")
        }
    }

    func checkDelivery(staged: String?, delivered: Receipt) throws {
        guard staged == pending, delivered == expected else {
            throw Failure("The active login or installed app changed during installation.")
        }
    }

    func checkRemovalIdentity(owner: uid_t?, previous: Receipt?, existing: Receipt?) throws {
        guard uid >= 501, uid < uid_t.max, uid == owner, previous == expected, existing == expected else {
            throw Failure("Use the matching removal package from the original login account.")
        }
    }

    // asuser selects the login bootstrap. sudo drops root credentials.
    private var loginCommand: [String] {
        ["/bin/launchctl", "asuser", String(uid), "/usr/bin/sudo", "-n", "-H", "-u", "#\(uid)", "--"]
    }

    func prepareRemoval(owner: uid_t?, previous: Receipt?, existing: Receipt?,
                        command: Command) throws {
        try checkRemovalIdentity(owner: owner, previous: previous, existing: existing)
        let cli = loginCommand + [Layout.installed.path(Layout.control), "--cli"]
        var (code, reply) = try command.run(cli + ["prepare-removal"])
        // Build 15 lost the login session's reply with status 9 after both jobs
        // disappeared. Require a fresh, positive confirmation in that session.
        if reply.isEmpty && (code == 9 || code == -SIGKILL) {
            fputs("ChordRunner: prepare-removal returned no reply (\(Command.reason(code))). Checking services again.\n", stderr)
            (code, reply) = try command.run(cli + ["confirm-removal"])
        }
        guard code == 0, reply == RemovalPackage.stopped else {
            throw Failure("The login session did not confirm service removal (\(Command.reason(code))). \(reply)")
        }
    }

    // Keep permission cleanup outside the app's service confirmation process.
    func resetInputMonitoring(command: Command) throws {
        let (code, _) = try command.run(loginCommand + ["/usr/bin/tccutil", "reset", "ListenEvent", Layout.helper])
        guard code == 0 else { throw Failure("Input Monitoring reset failed (\(Command.reason(code))).") }
    }

    func checkRemoval(owner: uid_t?, previous: Receipt?, existing: Receipt?, command: Command) throws {
        try checkRemovalIdentity(owner: owner, previous: previous, existing: existing)
        for job in ["gui/\(uid)/\(Layout.agent)", "system/\(Layout.helper)"] {
            if try command.job(job) != nil {
                throw Failure("ChordRunner services are still running. Quit ChordRunner and retry removal.")
            }
        }
    }
}
