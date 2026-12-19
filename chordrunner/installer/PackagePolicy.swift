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

    func checkRemoval(owner: uid_t?, previous: Receipt?, existing: Receipt?, command: Command) throws {
        guard uid == owner, previous == expected, existing == expected else {
            throw Failure("Use the matching removal package from the original login account.")
        }
        for job in ["gui/\(uid)/\(Layout.agent)", "system/\(Layout.helper)"] {
            let (code, _) = try command.run(["/bin/launchctl", "print", job])
            switch code {
            case 113: continue // launchctl: Could not find specified service
            case 0: throw Failure("Unregister ChordRunner services before removal.")
            default: throw Failure("Cannot confirm that \(job) is unloaded (launchctl exit \(code)).")
            }
        }
    }
}
