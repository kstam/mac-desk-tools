import Foundation
import CryptoKit

private func quote(_ text: String) -> String {
    "'" + text.replacingOccurrences(of: "'", with: "'\\''") + "'"
}

extension Layout {
    // The manifest fixes every destination. Quote the external source paths.
    // Read the source as the login user. Refuse a change during authorization.
    func stageCommands(reader: String) throws -> String {
        var lines = ["/bin/mkdir -p " + Self.directories.joined(separator: " ")]
        for name in Self.files {
            let data = try Data(contentsOf: URL(fileURLWithPath: path(name)))
            let hash = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
            let mode = Self.executables.contains(name) ? "755" : "644"
            lines.append("""
            \(reader) /bin/cat \(quote(path(name))) > \(name)
            /bin/chmod \(mode) \(name)
            actual=$(/usr/bin/shasum -a 256 \(name))
            test "${actual%% *}" = \(hash)
            """)
        }
        lines.append("/usr/bin/codesign --verify --deep --strict .")
        return lines.joined(separator: "\n")
    }

    // A Finder copy can belong to the login user. Walk physically, never
    // following links in a replaced bundle, and delete only manifest entries.
    static var cleanFinderCopy: String {
        let names = files + directories + (directories + ["."]).map { $0 == "." ? ".DS_Store" : $0 + "/.DS_Store" }
        let allowed = names.map { "-path './" + $0 + "'" }.joined(separator: " -o ")
        return "/usr/bin/find -x . -depth \\( \(allowed) \\) -delete"
    }

    static var cleanup: String {
        let metadata = (directories + ["."]).map { $0 + "/.DS_Store" }
        return """
        /bin/rm -f \((files + metadata).joined(separator: " "))
        /bin/rmdir \(directories.reversed().joined(separator: " "))
        """
    }
}

extension Management {
    private var asUser: String { "/bin/launchctl asuser \(uid) /usr/bin/sudo -n -H -u '#\(uid)'" }

    func admin(_ script: String, prompt: String) throws {
        // Neither the prompt nor the shell program is AppleScript source.
        try command("/usr/bin/osascript", "-e", """
        on run argv
            do shell script (item 1 of argv) with administrator privileges with prompt (item 2 of argv)
        end run
        """, "set -eu\numask 022\n" + script, prompt)
    }

    private var unregister: String {
        let control = quote(installed.path(Layout.control))
        return """
        cd \(quote(installed.root))
        test ! -L \(quote(installed.root))
        test "$(/usr/bin/stat -f %u .)" = 0
        \(Layout.directories.map { "test ! -L " + $0 }.joined(separator: "\n"))
        /usr/bin/codesign --verify --deep --strict .
        \(asUser) \(control) --service agent unregister
        \(asUser) \(control) --service helper unregister
        """
    }

    func installScript(_ source: Layout, receipt: Receipt, updating: Bool,
                       createOwner: Bool, finder: Bool = false) throws -> String {
        let stageCommands = try source.stageCommands(reader: asUser)
        guard try Receipt.forBundle(source) == receipt else {
            throw Failure("The app changed during setup. Check the signed copy and try again.")
        }
        let record = Receipt.path
        let stage = (installed.root as NSString).deletingLastPathComponent + "/.chordrunner-" + UUID().uuidString
        let owner = Owner.path
        let dest = quote(installed.root)
        let writeOwner = """
        test ! -L \(owner) && test ! -e \(owner) || exit 1
        (set -C; /usr/bin/printf '%s\\n' \(uid) > \(owner))
        created=1
        """
        let replace = """
        \(finder ? "" : unregister)
        cd "$stage"
        /bin/mv \(dest) "$stage/outgoing"
        """
        // Verify the new app and stage its receipt before stopping services.
        // Keep the outgoing directory until both renames have succeeded.
        return """
        stage=\(quote(stage))
        /bin/mkdir -m 700 "$stage"
        created=0
        committed=0
        cleanup() {
            set +e
            if test "$committed" = 0; then
                if test -d "$stage/outgoing" && test ! -e \(dest); then
                    /bin/mv "$stage/outgoing" \(dest)
                fi
                if test "$created" = 1; then /bin/rm -f \(owner); fi
            fi
            for dir in "$stage/ChordRunner.app" "$stage/outgoing"; do
                if test "$committed" = 0 && test "$dir" = "$stage/outgoing"; then continue; fi
                if test -d "$dir" && test ! -L "$dir"; then
                    (cd "$dir" || exit 1
                    \(finder ? Layout.cleanFinderCopy : Layout.cleanup)
                    )
                    /bin/rmdir "$dir"
                fi
            done
            /bin/rm -f "$stage/receipt"
            /bin/rmdir "$stage"
        }
        trap cleanup EXIT
        /bin/mkdir "$stage/ChordRunner.app"
        cd "$stage/ChordRunner.app"
        \(stageCommands)
        cd "$stage"
        test ! -L \(record)
        test ! -d \(record)
        /usr/bin/printf '%s\\n' '\(receipt.build) \(receipt.signer) \(receipt.payload)' > "$stage/receipt"
        /bin/chmod 644 "$stage/receipt"
        \(createOwner ? writeOwner : "test \"$(/bin/cat \(owner))\" = \(uid)")
        \(updating ? replace : "")
        test ! -e \(dest)
        test ! -L \(dest)
        /bin/mv "$stage/ChordRunner.app" \(dest)
        if ! /bin/mv -f "$stage/receipt" \(record)
        then
            /bin/mv \(dest) "$stage/ChordRunner.app"
            exit 1
        fi
        committed=1
        """
    }

    private func checkStandaloneJobs() throws {
        let oldJobs = ["/Library/LaunchDaemons/\(Layout.helper).plist",
                       NSHomeDirectory() + "/Library/LaunchAgents/local.chordrunner.agent.plist"]
        guard !oldJobs.contains(where: { Layout(root: $0).exists }) else {
            throw Failure("Remove the old standalone ChordRunner services first.")
        }
    }

    func install(_ source: Layout, updating: Bool) throws -> String {
        guard source.root != installed.root else { throw Failure("Open the new package to install or update.") }
        try source.verify(command)
        try checkStandaloneJobs()
        let current = try Receipt.forBundle(source)
        if let previous = try Receipt.read() {
            guard updating else { throw Failure("A previous ChordRunner installation record exists.") }
            try current.checkUpgrade(from: previous)
        }
        var createOwner = true
        var resume = false
        if updating {
            createOwner = try installed.verify(command, owner: uid, migrating: true)
            try source.requireSameSigner(as: installed)
            let old = try installed.plist("Contents/Info.plist")
            guard let oldVersion = old["CFBundleVersion"] as? String, let oldNumber = Int(oldVersion),
                  current.build > oldNumber else { throw Failure("The same or a newer ChordRunner build is installed.") }
            resume = try service("agent", "status") == "enabled"
        } else if try installed.exists || loaded(agentJob) || loaded(helperJob) {
            throw Failure("Existing installation found. Use a signed update.")
        }
        if createOwner && Layout(root: Owner.path).exists {
            throw Failure("An owner record already exists. Check the previous installation.")
        }
        let script = try installScript(source, receipt: current, updating: updating, createOwner: createOwner)
        try admin(script, prompt: updating ? "Update ChordRunner and restart its services." :
                    "Install ChordRunner for this login account with its keyboard helper and login agent.")
        try installed.verifyApproved(command, owner: uid)
        return try activate(updating: updating, resume: resume)
    }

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

    func activate(updating: Bool, resume: Bool) throws -> String {
        if updating {
            try waitForRemoval()
        } else {
            try command("/usr/bin/open", installed.path(Layout.app))
        }
        try enable("helper")
        if resume { return try startAgent() }
        return "Open ChordRunner in Applications to configure your shortcut and script."
    }

    func uninstall() throws -> String {
        let script = """
        \(unregister)
        \(asUser) /usr/bin/tccutil reset ListenEvent \(Layout.helper) || echo 'Remove ChordRunnerHelper from Input Monitoring.'
        \(Layout.cleanup)
        /bin/rmdir \(quote(installed.root))
        /bin/rm -f \(Owner.path) \(Receipt.path)
        """
        try admin(script, prompt: "Remove ChordRunner and its services. Keep your settings and script.")
        try clearStatus()
        return "Removed ChordRunner."
    }
}

extension Management {
    // Only a fully installed copy with this exact receipt may skip setup.
    static func launchPlan(owner: uid_t?, uid: uid_t, previous: Receipt?,
                           current: Receipt, protected: Bool) throws -> String {
        guard let owner else {
            guard previous == nil else { throw Failure("The ChordRunner owner record is missing.") }
            return "install"
        }
        guard owner == uid else { throw Failure("ChordRunner belongs to another login account.") }
        if let previous { try current.checkUpgrade(from: previous) }
        return protected && previous == current ? "ready" : "update"
    }

    func prepare(allowSetup: Bool) throws -> String {
        try installed.verify(command)
        let owner = Owner.read()
        if owner == nil && Layout(root: Owner.path).exists {
            throw Failure("Invalid ChordRunner owner record. Setup stopped.")
        }
        let previous = try Receipt.read()
        let current = try Receipt.forBundle(installed)
        let protected = (try? installed.checkFiles(installed: true)) != nil
        let plan = try Self.launchPlan(owner: owner, uid: uid, previous: previous,
                                       current: current, protected: protected)
        if plan == "ready" {
            if try service("helper", "status") != "enabled" {
                guard allowSetup else { return "permissions" }
                try finishSetup(resume: false)
            }
            return "ready"
        }
        guard allowSetup else { return plan }
        let update = plan == "update"
        try checkStandaloneJobs()
        var resume = false
        if update {
            let agent = try service("agent", "status")
            guard agent != "approval", try service("helper", "status") != "approval" else {
                throw Failure("Allow ChordRunner in Login Items & Extensions before continuing.")
            }
            resume = agent == "enabled"
        } else {
            guard try !loaded(agentJob), try !loaded(helperJob) else {
                throw Failure("Remove the previous standalone ChordRunner services before setup.")
            }
        }
        // The admin prompt precedes service changes. Rebuild the exact manifest
        // in a private directory instead of chowning a writable tree in place.
        let script = try installScript(installed, receipt: current, updating: true, createOwner: !update, finder: true)
        try admin(script, prompt: update ? "Finish updating ChordRunner and refresh its keyboard helper." :
                    "Set up ChordRunner for this login account and protect its keyboard helper.")
        try installed.verifyApproved(command, owner: uid)
        if update {
            for kind in ["agent", "helper"] { _ = try service(kind, "unregister") }
            try waitForRemoval()
        } else {
            try command("/usr/bin/open", installed.path(Layout.app))
        }
        return resume ? "resume" : "activate"
    }
}
