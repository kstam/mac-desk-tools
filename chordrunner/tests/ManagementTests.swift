import Foundation

@main
enum ManagementTests {
    static func rejects(_ message: String = "", _ body: () throws -> Void) {
        do { try body(); fatalError("Unexpected success: \(message)") }
        catch { precondition(String(describing: error).contains(message) || message.isEmpty, "\(error)") }
    }

    static func main() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("ChordRunner test's \(UUID())")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: root) }
        let source = Layout(root: URL(fileURLWithPath: CommandLine.arguments[1]).path)
        try source.verify(Command())
        try testPackagePolicy(source)
        try testRemovalPackage(root, receipt: Receipt.forBundle(source))
        try testHyper(root, source)
        try testLockedAccess(root, source)
        try testLifecycle(root, source)
        try testLaunchRepair(root, source)
        try testRegistrationRefresh(root, source)
        try testActivation(root)
        try testInputAccess(root)
        try testRefresh(root, source)
        try testBundle(root, source)
        print("Owner, service lifecycle, package policy and upgrade checks passed")
    }

    static func testPackagePolicy(_ app: Layout) throws {
        let value = try Receipt.forBundle(app)
        let old = Receipt(build: value.build - 1, signer: value.signer, payload: value.payload)
        let different = Receipt(build: old.build, signer: String(repeating: "0", count: 64), payload: old.payload)
        let changed = Receipt(build: value.build, signer: value.signer, payload: String(repeating: "a", count: 64))
        precondition(Receipt.parse(value.text) == value)
        for bad in ["", "1 a b\n", value.text + "x", value.text + value.text] {
            precondition(Receipt.parse(bad) == nil)
        }
        for uid: uid_t in [501, 502, 1234567] {
            let policy = PackagePolicy(uid: uid, expected: value)
            func install(_ owner: uid_t?, _ record: Receipt?, _ existing: Receipt?, _ staged: String? = nil) throws {
                try policy.checkInstall(owner: owner, previous: record, existing: existing, staged: staged)
            }
            try install(nil, nil, nil)
            try install(uid, old, old)
            try install(uid, value, value)
            try install(uid, old, value, policy.pending)
            try install(nil, nil, value, policy.pending)
            try policy.checkDelivery(staged: policy.pending, delivered: value)
            let other = PackagePolicy(uid: uid + 1, expected: value)
            rejects("changed") { try policy.checkDelivery(staged: other.pending, delivered: value) }
            rejects("changed") { try policy.checkDelivery(staged: policy.pending, delivered: changed) }
            rejects("changed") { try policy.checkDelivery(staged: nil, delivered: value) }
            rejects("account") { try install(uid + 1, old, old) }
            rejects("missing") { try install(nil, old, old) }
            rejects("incomplete") { try install(uid, old, nil) }
            rejects("records") { try install(uid, old, value) }
            rejects("records") { try install(nil, nil, value) }
            rejects("identity") { try install(uid, different, different) }
            rejects("different contents") { try install(uid, changed, changed) }
            rejects("older") { try old.checkUpgrade(from: value) }
            func removal(_ agent: Int32, _ helper: Int32, _ hyper: Int32 = 113) throws {
                var jobs = ["gui/\(uid)/\(Layout.agent)", "system/\(Layout.helper)", "gui/\(uid)/\(Layout.hyper)"]
                let command = Command { args in
                    let job = jobs.removeFirst()
                    precondition(args == ["/bin/launchctl", "print", job])
                    return ([hyper, helper, agent][jobs.count], "")
                }
                try policy.checkRemoval(owner: uid, previous: value, existing: value, command: command)
                precondition(jobs.isEmpty)
            }
            try removal(113, 113)
            rejects("still running") { try removal(113, 113, 0) }
            rejects("still running") { try removal(0, 113) }
            rejects("still running") { try removal(113, 0) }
            rejects("Cannot confirm") { try removal(1, 113) }
            rejects("Cannot confirm") { try removal(113, 9) }
            // Exercise the exact session handoff with disposable replies only.
            let prefix = ["/bin/launchctl", "asuser", String(uid), "/usr/bin/sudo",
                          "-n", "-H", "-u", "#\(uid)", "--"]
            let cli = prefix + ["/Applications/ChordRunner.app/Contents/MacOS/ChordRunner", "--cli"]
            func prepare(_ initial: (Int32, String), confirm: (Int32, String)? = nil) throws {
                var calls = [cli + ["prepare-removal"]]
                if confirm != nil { calls.append(cli + ["confirm-removal"]) }
                let session = Command { args in
                    precondition(args == calls.removeFirst())
                    return args.last == "confirm-removal" ? confirm! : initial
                }
                defer { precondition(calls.isEmpty) }
                try policy.prepareRemoval(owner: uid, previous: value, existing: value, command: session)
            }
            try prepare((0, "services-stopped"))
            rejects("session unavailable") { try prepare((1, "session unavailable")) }
            rejects("did not confirm") { try prepare((0, "")) }
            rejects("did not confirm") { try prepare((0, "unexpected")) }
            rejects("denied") { try prepare((9, "denied")) }
            if uid == 501 {
                try prepare((9, ""), confirm: (0, "services-stopped"))
                try prepare((-SIGKILL, ""), confirm: (0, "services-stopped"))
                rejects("still running") { try prepare((9, ""), confirm: (1, "still running")) }
                rejects("did not confirm") { try prepare((9, ""), confirm: (0, "")) }
                rejects("signal 9") { try prepare((9, ""), confirm: (-SIGKILL, "")) }
            }
            func reset(_ code: Int32) throws {
                var expected = [["ListenEvent", Layout.helper], ["ListenEvent", Layout.hyper],
                                ["PostEvent", Layout.hyper], ["Accessibility", Layout.hyper]]
                defer { precondition(expected.isEmpty) }
                try policy.resetPermissions(command: Command { args in
                    precondition(args == prefix + ["/usr/bin/tccutil", "reset"] + expected.removeFirst())
                    return (code, "")
                })
            }
            try reset(0)
            rejects("exit 9") { try reset(9) }
            rejects("signal 9") { try reset(-SIGKILL) }
            let unused = Command { _ in fatalError("Check owner and receipt before querying services") }
            rejects("matching") { _ = try other.prepareRemoval(owner: uid, previous: value, existing: value, command: unused) }
            rejects("matching") { _ = try policy.prepareRemoval(owner: uid, previous: old, existing: value, command: unused) }
            rejects("matching") { _ = try policy.prepareRemoval(owner: uid, previous: value, existing: changed, command: unused) }
            rejects("matching") { try other.checkRemoval(owner: uid, previous: value, existing: value, command: unused) }
            rejects("matching") { try policy.checkRemoval(owner: uid, previous: value, existing: old, command: unused) }
        }
        for invalid: uid_t in [0, 500, .max] {
            let policy = PackagePolicy(uid: invalid, expected: value)
            rejects("matching") {
                _ = try policy.prepareRemoval(owner: invalid, previous: value, existing: value,
                                              command: Command { _ in fatalError("Invalid owner") })
            }
            rejects("Sign in") { try policy.checkInstall(owner: nil, previous: nil, existing: nil, staged: nil) }
        }
    }

    static func testRemovalPackage(_ folder: URL, receipt: Receipt) throws {
        let fm = FileManager.default
        let cache = RemovalPackage(directory: folder.appendingPathComponent("cache"))
        let source = folder.appendingPathComponent("original.pkg")
        try Data("first".utf8).write(to: source)
        try cache.store(from: source, for: receipt)
        rejects("verify") { try cache.verify(for: receipt) } // Test files belong to the login user.
        let other = Receipt(build: receipt.build - 1, signer: receipt.signer, payload: receipt.payload)
        rejects("verify") { try cache.verify(for: other, owner: getuid()) }
        try Data("corrupted".utf8).write(to: cache.url)
        rejects("verify") { try cache.verify(for: receipt, owner: getuid()) }
        let update = Data("replacement".utf8)
        try update.write(to: source)
        try cache.store(from: source, for: receipt)
        let copy = try Data(contentsOf: cache.url)
        precondition(copy == update)
        try fm.setAttributes([.posixPermissions: 0o666], ofItemAtPath: cache.url.path)
        rejects("verify") { try cache.verify(for: receipt, owner: getuid()) }
        try fm.removeItem(at: cache.url)
        try fm.createSymbolicLink(at: cache.url, withDestinationURL: source)
        rejects("verify") { try cache.verify(for: receipt, owner: getuid()) }
        let extra = cache.directory.appendingPathComponent("unrelated")
        try Data().write(to: extra)
        try cache.discard()
        precondition(fm.fileExists(atPath: source.path) && fm.fileExists(atPath: extra.path))
        try fm.removeItem(at: extra)
        try cache.discard()
        try cache.discard()
        precondition(!fm.fileExists(atPath: cache.directory.path))
        try fm.createSymbolicLink(at: cache.directory, withDestinationURL: folder)
        rejects("verify") { try cache.store(from: source, for: receipt) }
        rejects("verify") { try cache.discard() }
    }

    static func testInputAccess(_ folder: URL) throws {
        var control = Management(folder: folder, pause: {})
        for request in [false, true] {
            var reply: URL?
            control.command = Command { args in
                precondition(args.prefix(4) == ["/usr/bin/open", "-n", "-g", "--stdout"])
                precondition(args.suffix(3) == [Layout.installed.path(Layout.app), "--args",
                                               request ? "--request-input" : "--check-input"])
                reply = URL(fileURLWithPath: args[4])
                return (0, "")
            }
            control.pause = { try! Data("denied\n".utf8).write(to: reply!) }
            let result = try control.inputAccess(request: request)
            precondition(result == "denied" && !FileManager.default.fileExists(atPath: reply!.path))
        }
        control.pause = {}
        control.command = Command { _ in (0, "") }
        rejects("could not report") { _ = try control.inputAccess(request: false) }
        rejects { _ = try control.hyperCommand(["request-post-event"]) }
        control.command = Command { _ in fatalError("Malformed permission request") }
        rejects { _ = try control.hyperCommand(["request-input", "unexpected"]) }
    }

    static func testActivation(_ folder: URL) throws {
        for (status, running, succeeds, registrations) in [
            ("unregistered", false, true, 2), ("unregistered", true, false, 1),
            ("enabled", true, true, 1), ("approval", false, false, 1), ("missing", false, false, 1)
        ] {
            var control = Management(folder: folder, home: folder.path, pause: {})
            var attempts = 0
            control.command = Command { args in
                if args[1] == "print" { return (running ? 0 : 113, "") }
                precondition(args[2] == "helper")
                if args[3] == "status" { return (0, status) }
                precondition(args[3] == "register")
                attempts += 1
                return (0, attempts == 1 ? "settling" : "enabled")
            }
            if succeeds { try control.finishSetup(resume: false) }
            else { rejects("Login Items") { try control.finishSetup(resume: false) } }
            precondition(attempts == registrations)
        }
        let config = folder.appendingPathComponent("config.json")
        try Data().write(to: config)
        defer { try? FileManager.default.removeItem(at: config) }
        var control = Management(folder: folder, home: folder.path, pause: {})
        var registered = [String]()
        control.command = Command { args in
            if args[1] == "print" { return (113, "") }
            registered.append(args[2])
            return (0, args[2] == "agent" ? "approval" : "enabled")
        }
        try control.finishSetup(resume: false)
        precondition(registered == ["helper"])
        registered.removeAll()
        rejects("Login Items") { try control.finishSetup(resume: true) }
        precondition(registered == ["helper", "agent"])
    }

    static func testHyper(_ folder: URL, _ source: Layout) throws {
        let dir = folder.appendingPathComponent("hyper")
        let config = dir.appendingPathComponent("hyper.json")
        let report = dir.appendingPathComponent("hyper-status")
        var control = Management(folder: dir, installed: source)
        let env = try source.plist(Layout.hyperJob)["EnvironmentVariables"] as! [String: String]
        let expected = env["CHORDRUNNER_SERVICE_CDHASH"]!
        var hash = expected
        var replacement: String?
        var state = "unregistered"
        var approvalOnRegister = false
        var pid: Int?
        var changes = [String]()
        control.pause = {}
        control.command = Command { args in
            if args[1] == "print" {
                precondition(args.last == "gui/\(getuid())/\(Layout.hyper)")
                guard let pid else { return (113, "") }
                defer { if let replacement { hash = replacement } }
                return (0, "job\n\t\tCHORDRUNNER_SERVICE_CDHASH => \(hash)\n\tpid = \(pid)\n}")
            }
            precondition(args[1] == "--service" && args[2] == "hyper")
            if args[3] != "status" {
                changes.append(args[3])
                state = args[3] == "register" ? (approvalOnRegister ? "approval" : "enabled") : "unregistered"
                pid = state == "enabled" ? 123 : nil
            }
            return (0, state)
        }
        func result(_ args: String...) throws -> String { try control.hyperCommand(args) }
        let initial = try result("status")
        precondition(initial == "Off" && changes.isEmpty)
        rejects { _ = try result("on", "f1") }
        precondition(changes.isEmpty)
        _ = try result("on", "right-command")
        precondition(changes == ["register"])
        try "456\nActive: stale\n".write(to: report, atomically: true, encoding: .utf8)
        let stale = try result("status")
        precondition(stale.hasPrefix("Waiting"))
        try "123\nActive: Right Command\n".write(to: report, atomically: true, encoding: .utf8)
        let valid = try result("status")
        precondition(valid == "Active: Right Command" && changes.count == 1)
        hash = String(repeating: "0", count: 40)
        let oldJob = try result("status")
        precondition(oldJob.contains("older Hyper Key job") && changes == ["register"])
        let before = try Data(contentsOf: config)
        func upgrade(_ expectedResult: String) throws {
            let actual = try result("upgrade")
            precondition(actual == expectedResult)
        }
        replacement = expected
        try upgrade("unchanged") // The job changed while being checked.
        replacement = nil
        try upgrade("unchanged")
        hash = "not-a-cdhash"
        try upgrade("unchanged")
        hash = String(repeating: "0", count: 40)
        state = "approval"
        try upgrade("unchanged")
        rejects("Login Items") { _ = try result("on", "caps-lock") }
        rejects("still stopping") { try control.stopHyper(confirmOnly: true) }
        precondition(changes.count == 1)
        state = "enabled"
        try upgrade("updated")
        precondition(changes == ["register", "unregister", "register"])
        let after = try Data(contentsOf: config)
        precondition(before == after && !HyperAccess.consume(dir))
        hash = expected
        try upgrade("unchanged")
        changes.removeAll()
        _ = try result("on", "caps-lock")
        precondition(HyperAccess.consume(dir))
        let capsSettings = try Data(contentsOf: config)
        for status in [HyperPermission.postEvent.waiting, HyperPermission.input.waiting, "Active: Caps Lock"] {
            try "123\n\(status)\n".write(to: report, atomically: true, encoding: .utf8)
            let current = try result("status")
            precondition(current == status && !HyperAccess.consume(dir))
        }
        let unchanged = try Data(contentsOf: config)
        precondition(unchanged == capsSettings)
        _ = try result("off")
        let final = try HyperSettings.read(config)
        try upgrade("unchanged")
        precondition(changes == ["unregister", "register", "unregister"])
        precondition(!HyperAccess.consume(dir))
        precondition(!final.enabled && final.key == .caps)
        approvalOnRegister = true
        rejects("return to Hyper Key") { _ = try result("on", "caps-lock") }
        precondition(!HyperAccess.consume(dir))
        let pending = try result("status")
        precondition(pending.contains("Login Items") && !pending.contains("Save"))
        precondition(!FileManager.default.fileExists(atPath: dir.appendingPathComponent("config.json").path))
    }

    static func agentBuild(_ source: Layout) throws -> String {
        let env = try source.plist(Layout.agentJob)["EnvironmentVariables"] as! [String: String]
        return env["CHORDRUNNER_SERVICE_CDHASH"]!
    }

    static func listening(_ settings: Settings, _ build: String, pid: Int = 123,
                          message: String = "Listening") throws -> Data {
        let identity = try ListenerReport.identity(settings, build: build)
        return Data("\(pid) \(identity)\n\(message)\n".utf8)
    }

    static func testLockedAccess(_ root: URL, _ source: Layout) throws {
        let folder = root.appendingPathComponent("locked")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
        let config = folder.appendingPathComponent("config.json")
        let script = folder.appendingPathComponent("test")
        let shortcut = "ctrl+cmd+k"
        try Data("#!/bin/sh\nexit 0\n".utf8).write(to: script)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: script.path)
        let approved = try Settings.Permission(["--allow-locked"], script: script.path)
        var calls = [[String]]()
        var pid = 14
        var control = Management(folder: folder, installed: source)
        let status = control.statusFile
        let build = try agentBuild(source)
        var failRestart = false
        control.pause = { try! listening(Settings.read(config), build, pid: pid).write(to: status) }
        control.command = Command { args in
            calls.append(args)
            switch args[1] {
            case "configure":
                let permission = try Settings.Permission(Array(args.dropFirst(4)), script: args[3])
                try Settings.configure(args[2], args[3], permission, at: config)
            case "print": return (0, "job\n\tpid = \(pid)\n}")
            case "kickstart":
                if failRestart { return (1, "Restart failed") }
                pid += 1
            case "--service": return (0, "enabled")
            default: fatalError("Unexpected command")
            }
            return (0, "")
        }
        _ = try control.configure(shortcut, script.path, approved)
        let on = try control.status()
        precondition(on.contains("Listening\nAllow while Mac is locked: On"))
        let loaded = try Settings.read(config)
        // A failed restart leaves the old PID alive. Even a fresh exit from
        // that process cannot attest to a new approval or shortcut.
        failRestart = true
        rejects("Restart failed") { _ = try control.configure(shortcut, script.path, .disallow) }
        try listening(loaded, build, pid: pid, message: "Listening. Last script exit 0").write(to: status)
        rejects(ListenerReport.restart) { _ = try control.status() }
        let current = try Settings.read(config)
        try listening(current, "older-build", pid: pid).write(to: status)
        rejects(ListenerReport.restart) { _ = try control.status() }
        try Data("\(pid)\nListening\n".utf8).write(to: status)
        rejects(ListenerReport.restart) { _ = try control.status() }
        failRestart = false
        let reportCurrent = control.pause
        control.pause = { try! listening(loaded, build, pid: pid).write(to: status) }
        rejects(ListenerReport.restart) { _ = try control.startAgent() }
        control.pause = reportCurrent
        _ = try control.configure(shortcut, script.path, approved)
        try Settings.configure("ctrl+cmd+j", script.path, .preserve, at: config)
        rejects(ListenerReport.restart) { _ = try control.status() }
        try Settings.configure(shortcut, script.path, .preserve, at: config)
        try Data("#!/bin/sh\nexit 1\n".utf8).write(to: script)
        let blocked = try control.status()
        precondition(blocked.hasPrefix("Listening. Script approval required") && blocked.contains("--disallow-locked"))
        calls.removeAll()
        _ = try control.configure(shortcut, script.path, .disallow)
        let off = try control.status()
        precondition(off.contains("Allow while Mac is locked: Off") && calls.filter { $0[1] == "configure" }.count == 1)
        _ = try control.configure(shortcut, script.path, .allow(ScriptTrust.fingerprint(script.path)))
        try FileManager.default.removeItem(at: script)
        calls.removeAll()
        let reply = try control.configure(shortcut, script.path, .disallow)
        precondition(reply.hasPrefix("Locked use disabled") && calls.count == 1 && calls[0][1] == "configure")
        precondition(!FileManager.default.fileExists(atPath: status.path))
        let revoked = try JSONDecoder().decode(Settings.self, from: Data(contentsOf: config))
        precondition(revoked.approvedFingerprint == nil)
    }

    static func testLifecycle(_ folder: URL, _ source: Layout) throws {
        var calls = [[String]]()
        var states = ["helper": "enabled", "agent": "enabled"]
        var missing: Int32 = 113
        var resetCode: Int32 = 0
        var loaded = false
        var pid = true
        var agentPID = 123
        var ready = true
        var control = Management(folder: folder, installed: source)
        let status = control.statusFile
        let build = try agentBuild(source)
        let settings = Settings(shortcut: "cmd+ctrl+j", script: "/usr/bin/true")
        let write = { try! listening(settings, build, pid: agentPID).write(to: status) }
        control.pause = { if ready { write() } }
        control.command = Command { args in
            calls.append(args)
            if args[1] == "kickstart" { agentPID += 1 }
            if args[0] == "/usr/bin/tccutil" { return (resetCode, "") }
            if args[1] == "--service" && args[2] == "hyper" { return (0, "unregistered") }
            if args[1] == "--service" { return (0, states[args[2]]!) }
            if args[1] == "print" {
                if !loaded { return (missing, "") }
                return (0, pid ? "job\n\tpid = \(agentPID)\n}" : "\tstate = spawn scheduled\n\tlast exit code = 78")
            }
            return (0, "")
        }
        // launchctl can drop the job while ServiceManagement is still busy.
        var waits = 0
        control.pause = {
            waits += 1
            states["agent"] = "unregistered"
            if waits == 2 { states["helper"] = "unregistered" }
        }
        try control.waitForRemoval()
        precondition(waits == 2 && !calls.contains { $0.contains("register") })
        states["helper"] = "approval"
        rejects("Login Items") { try control.waitForRemoval() }
        states = ["helper": "enabled", "agent": "enabled"]
        control.pause = {}
        rejects("still stopping") { try control.waitForRemoval() }
        calls.removeAll()
        write()
        rejects("still stopping") { _ = try control.uninstall() }
        precondition(!calls.contains { $0.contains("reset") })
        precondition(FileManager.default.fileExists(atPath: status.path))
        states = ["helper": "unregistered", "agent": "unregistered"]
        missing = 1
        rejects("Cannot confirm") { _ = try control.prepareRemoval() }
        precondition(!calls.contains { $0.contains("reset") })
        precondition(FileManager.default.fileExists(atPath: status.path))
        missing = 113
        calls.removeAll()
        let message = try control.uninstall()
        precondition(message.contains("Remove ChordRunner.pkg"))
        precondition(calls[0].suffix(2) == ["agent", "unregister"])
        precondition(calls.contains { $0.suffix(2) == ["helper", "unregister"] })
        precondition(calls.last == ["/usr/bin/tccutil", "reset", "ListenEvent", Layout.helper])
        calls.removeAll()
        let reply = try control.prepareRemoval()
        precondition(reply == "services-stopped")
        precondition(calls[0].suffix(2) == ["agent", "unregister"])
        precondition(calls.contains { $0.suffix(2) == ["helper", "unregister"] })
        precondition(!calls.contains { $0.contains("reset") })
        // Reproduce an interruption after unregister. Only confirm the two
        // registrations and jobs, and finish clearing stale session state.
        calls.removeAll()
        write()
        let activated = folder.appendingPathComponent("activated")
        try Data().write(to: activated)
        loaded = true
        rejects("still stopping") { _ = try control.prepareRemoval(confirmOnly: true) }
        loaded = false
        missing = 1
        rejects("Cannot confirm") { _ = try control.prepareRemoval(confirmOnly: true) }
        missing = 113
        states["helper"] = "enabled"
        rejects("still stopping") { _ = try control.prepareRemoval(confirmOnly: true) }
        precondition(FileManager.default.fileExists(atPath: status.path))
        precondition(FileManager.default.fileExists(atPath: activated.path))
        states["helper"] = "unregistered"
        let confirmed = try control.prepareRemoval(confirmOnly: true)
        precondition(confirmed == "services-stopped")
        precondition(!FileManager.default.fileExists(atPath: status.path))
        precondition(!FileManager.default.fileExists(atPath: activated.path))
        precondition(!calls.contains { $0.contains("unregister") || $0.contains("reset") })
        resetCode = 1
        let failedReset = try control.uninstall()
        precondition(failedReset.contains("Input Monitoring"))
        write()
        for state in ["approval", "missing", "unregistered"] {
            calls.removeAll()
            states["helper"] = state
            rejects { _ = try control.configure("cmd+ctrl+j", "/usr/bin/true") }
            precondition(calls.count == 1 && calls[0].suffix(2) == ["helper", "register"])
            precondition(FileManager.default.fileExists(atPath: status.path))
        }
        states["helper"] = "enabled"
        states["agent"] = "approval"
        loaded = true
        calls.removeAll()
        rejects("Login Items") { _ = try control.configure("cmd+ctrl+j", "/usr/bin/true") }
        precondition(!FileManager.default.fileExists(atPath: status.path))
        precondition(!calls.contains { $0.contains("kickstart") })
        states["agent"] = "enabled"
        let config = folder.appendingPathComponent("config.json")
        try settings.save(config)
        defer { try? FileManager.default.removeItem(at: config) }
        for existing in [true, false] {
            loaded = existing
            calls.removeAll()
            control.pause = { loaded = true; write() }
            let result = try control.configure("cmd+ctrl+j", "/usr/bin/true")
            precondition(result.hasPrefix("Listening"))
            precondition(calls.contains { $0.contains("kickstart") } == existing)
        }
        // A late success from the outgoing agent must not satisfy a fresh test.
        let stale = "\(agentPID)\nListening. Last script exit 0\n"
        control.pause = { try! stale.write(to: status, atomically: true, encoding: .utf8) }
        rejects("did not report") { _ = try control.startAgent() }
        rejects("Stopped") { _ = try control.status() }
        control.pause = { if ready { write() } }
        ready = false
        rejects("did not report") { _ = try control.startAgent() }
        ready = true
        pid = false
        rejects("exited") { _ = try control.startAgent() }
        rejects("Stopped") { _ = try control.status() }
        try Data("\(agentPID)\n\(KeyboardStatus.denied)".utf8).write(to: status)
        rejects(KeyboardStatus.denied) { _ = try control.status() }
        states["agent"] = "approval"
        calls.removeAll()
        rejects("approval") { _ = try control.retryInput() }
        precondition(calls.allSatisfy { $0.last == "status" })
        states["agent"] = "enabled"
        pid = true
        let result = try control.retryInput()
        precondition(result.hasPrefix("Listening"))
        precondition(calls.filter { $0.contains("kickstart") }.count == 1)
        precondition(!calls.contains { $0.contains("configure") || $0.contains("register") })
    }

    static func testLaunchRepair(_ folder: URL, _ source: Layout) throws {
        let failed = """
        job = {
        \tstate = spawn scheduled
        \tlast exit code = 78: EX_CONFIG
        \t\tstate = active
        \tjob state = spawn failed
        }
        """
        let running = "job = {\n\tpid = 123\n\tlast exit code = 78: EX_CONFIG\n\tjob state = running\n}"
        let idle = "job = {\n\tstate = not running\n\tjob state = uninitialized\n}"
        let config = folder.appendingPathComponent("config.json")
        let settings = Settings(shortcut: "ctrl+opt+cmd+k", script: "/usr/bin/true")
        try settings.save(config)
        defer { try? FileManager.default.removeItem(at: config) }
        var control = Management(folder: folder, pause: {}, installed: source)
        let status = control.statusFile
        let build = try agentBuild(source)
        defer { try? FileManager.default.removeItem(at: status) }
        let agent = control.agentJob
        var jobs = ["agent": failed, "helper": idle]
        var states = ["agent": "enabled", "helper": "enabled"]
        var actions = [String]()
        var pending: String?
        var approve = true
        control.command = Command { args in
            if args[1] == "print" {
                guard let record = jobs[args[2] == agent ? "agent" : "helper"] else { return (113, "") }
                return (0, record)
            }
            precondition(args[1] == "--service")
            let kind = args[2], action = args[3]
            if action == "status" { return (0, states[kind]!) }
            // Services.swift returns immediately for an already removed job.
            if action == "unregister" && states[kind] == "unregistered" { return (0, "") }
            actions.append("\(kind) \(action)")
            if action == "unregister" {
                // A completed unregister may leave launchd holding the job.
                precondition(pending == nil)
                pending = kind
                states[kind] = "unregistered"
            } else if kind == "helper" {
                precondition(jobs.isEmpty && pending == nil)
                states[kind] = approve ? "enabled" : "approval"
                if approve { jobs[kind] = idle }
            } else {
                precondition(states["helper"] == "enabled" && jobs["helper"] == idle)
                states[kind] = "enabled"
                jobs = ["agent": running, "helper": running]
                try listening(settings, build).write(to: status)
            }
            return (0, states[kind]!)
        }
        try? FileManager.default.removeItem(at: status)
        rejects("login agent (launchd exit 78)") { _ = try control.status() }
        try "123\nListening. Last script exit 0\n".write(to: status, atomically: true, encoding: .utf8)
        rejects("login agent") { _ = try control.startAgent() }
        precondition(!FileManager.default.fileExists(atPath: status.path))
        jobs = ["agent": running, "helper": failed]
        try "123\nConnecting\n".write(to: status, atomically: true, encoding: .utf8)
        rejects("keyboard helper (launchd exit 78)") { _ = try control.status() }
        precondition(actions.isEmpty)
        // An agent that doesn't drain must not be allowed to reconnect
        // while the helper registration is being replaced.
        rejects("still stopping") { _ = try control.repair() }
        precondition(actions == ["agent unregister"])
        // Let the timed-out agent finally disappear. Its registration stays gone.
        pending = nil
        jobs["agent"] = nil
        precondition(states["agent"] == "unregistered")
        rejects("keyboard helper") { _ = try control.status() }
        control.pause = {
            if let kind = pending { jobs[kind] = nil; pending = nil }
        }
        let result = try control.repair()
        precondition(result == "Listening\n")
        let restored = try control.status()
        precondition(restored.hasPrefix("Listening\n"))
        precondition(actions == ["agent unregister", "helper unregister", "helper register", "agent register"])
        let saved = try Settings.read(config)
        precondition(saved == settings)
        actions.removeAll()
        _ = try control.repair()
        precondition(actions.isEmpty)
        jobs["helper"] = failed
        approve = false
        rejects("Login Items") { _ = try control.repair() }
        precondition(actions.last == "helper register" && states["agent"] == "unregistered")
        actions.removeAll()
        rejects("approval") { _ = try control.repair() }
        states["helper"] = "enabled"
        jobs["helper"] = idle
        rejects("unregistered") { _ = try control.repair() }
        jobs["helper"] = failed
        states["agent"] = "approval"
        rejects("approval") { _ = try control.repair() }
        precondition(actions.isEmpty)
    }

    static func testRegistrationRefresh(_ folder: URL, _ source: Layout) throws {
        let config = folder.appendingPathComponent("config.json")
        let settings = Settings(shortcut: "ctrl+opt+cmd+k", script: "/usr/bin/true")
        try settings.save(config)
        var control = Management(folder: folder, installed: source)
        let status = control.statusFile
        let build = try agentBuild(source)
        defer {
            try? FileManager.default.removeItem(at: status)
            try? FileManager.default.removeItem(at: config)
        }
        let agent = control.agentJob
        let id = UUID()
        func stale(_ runs: Int, _ uuid: UUID = id) -> String {
            let exit = runs > 1 ? "\tlast exit code = 78: EX_CONFIG\n" : ""
            return "job = {\n\tBTM uuid = \(uuid)\n\truns = \(runs)\n\(exit)\tjob state = spawn failed\n" +
                "\tproperties = partial import | resolve program | needs LWCR update | has LWCR\n}"
        }
        let running = "job = {\n\tpid = 123\n\tjob state = running\n}"
        let idle = "job = {\n\tjob state = uninitialized\n}"
        let nested = stale(2).replacingOccurrences(of: "\tproperties", with: "\t\tproperties")
        precondition(ListenerJobs(agent: nested, helper: idle).pendingUpdate == nil)
        precondition(ListenerJobs(agent: stale(2) + "\n\tpid = 123", helper: idle).pendingUpdate == nil)
        var jobs = ["helper": idle]
        var actions = [String]()
        var ticks = 0
        var launches = 0
        var persistent = false
        var approval = false
        var onStatus: () -> Void = {}
        control.command = Command { args in
            if args[1] == "print" {
                guard let job = jobs[args[2] == agent ? "agent" : "helper"] else { return (113, "") }
                return (0, job)
            }
            precondition(args[1] == "--service")
            let kind = args[2], action = args[3]
            if action == "status" {
                onStatus()
                if approval { return (0, "approval") }
                return (0, jobs[kind] == nil ? "unregistered" : "enabled")
            }
            actions.append("\(kind) \(action)")
            if action == "unregister" {
                precondition(ticks >= 40 && !approval)
                jobs[kind] = nil
            } else if kind == "helper" {
                precondition(jobs.isEmpty)
                jobs[kind] = idle
            } else {
                ticks = 0
                launches += 1
                if persistent || launches == 1 {
                    jobs["agent"] = stale(1)
                } else if launches == 2 {
                    jobs = ["agent": running, "helper": stale(1)]
                    try Data("123\nConnecting\n".utf8).write(to: status)
                } else {
                    jobs = ["agent": running, "helper": running]
                    try listening(settings, build).write(to: status)
                }
            }
            return (0, "enabled")
        }
        // Reproduce the two separate invalidations. The first failed spawn
        // has no exit code. BTM briefly needs approval on the second job.
        control.pause = {
            ticks += 1
            if ticks == 40 {
                let helper = launches == 2
                jobs[helper ? "helper" : "agent"] = stale(2)
                approval = helper
            }
            if ticks == 48 { approval = false }
        }
        let result = try control.startAgent()
        let cycle = ["agent unregister", "helper unregister", "helper register", "agent register"]
        precondition(result == "Listening\n" && actions == ["agent register"] + cycle + cycle)
        let saved = try Settings.read(config)
        precondition(saved == settings)

        // A repeat failure of the same service must not cause a repair loop.
        actions = []
        persistent = true
        jobs = ["helper": idle]
        rejects("login agent") { _ = try control.startAgent() }
        precondition(actions == ["agent register"] + cycle)
        actions = []
        jobs["agent"] = stale(2)
        control.pause = {}
        rejects("login agent") { _ = try control.status() }
        rejects("login agent") { _ = try control.startAgent(register: false) }
        approval = true
        rejects("Login Items") { _ = try control.startAgent() }
        approval = false
        onStatus = { jobs["agent"] = stale(2, UUID()) }
        rejects("login agent") { _ = try control.startAgent() }
        onStatus = {}
        jobs["agent"] = stale(1)
        rejects("login agent") { _ = try control.startAgent() }
        precondition(actions.isEmpty)

        // A transient failure clears itself while launchd is retrying.
        jobs = ["helper": idle]
        control.pause = {
            ticks += 1
            if ticks == 40 {
                jobs = ["agent": running, "helper": running]
                try! listening(settings, build).write(to: status)
            }
        }
        let automatic = try control.startAgent()
        precondition(automatic == "Listening\n" && actions == ["agent register"])
    }

    static func testRefresh(_ folder: URL, _ source: Layout) throws {
        let receipt = try Receipt.forBundle(source)
        var states = ["helper": "enabled", "agent": "enabled"]
        var changes = [String]()
        var lingering = false
        var control = Management(folder: folder, home: folder.path, pause: {})
        control.command = Command { args in
            if args[1] == "print" {
                if lingering && args[2].hasSuffix(Layout.helper) { return (0, "\tjob state = spawn failed") }
                return (113, "")
            }
            let kind = args[2], action = args[3]
            if action != "status" {
                changes.append(kind + " " + action)
                states[kind] = action == "register" ? "enabled" : "unregistered"
            }
            return (0, states[kind]!)
        }
        func expect(_ plan: String, setup: Bool = false) throws {
            let result = try control.prepareServices(receipt, allowSetup: setup)
            precondition(result == plan)
        }
        try expect("update")
        states["agent"] = "approval"
        try expect("permissions", setup: true)
        precondition(changes.isEmpty)
        states["agent"] = "enabled"
        try expect("ready", setup: true)
        precondition(changes == ["agent unregister", "helper unregister", "helper register"])
        changes.removeAll()
        try expect("ready")
        precondition(changes.isEmpty)
        states["helper"] = "unregistered"
        try expect("install")
        lingering = true
        rejects("still stopping") { try expect("ready", setup: true) }
        precondition(changes.isEmpty)
        lingering = false
        try expect("ready", setup: true)
        precondition(changes == ["helper register"])
    }

    static func testBundle(_ folder: URL, _ source: Layout) throws {
        let fm = FileManager.default
        let copy = folder.appendingPathComponent("ChordRunner.app")
        let target = Layout(root: copy.path)
        let run = Command()
        for text in ["0\n", "500\n", "0501\n", "501", "+501\n", "501\n502\n", "4294967295\n", "99999999999\n"] {
            precondition(Owner.parse(text) == nil)
        }
        let ownerFile = folder.appendingPathComponent("owner")
        try "501\n".write(to: ownerFile, atomically: true, encoding: .utf8)
        precondition(Owner.read(ownerFile.path) == nil) // Not owned by root.
        try fm.copyItem(at: URL(fileURLWithPath: source.root), to: copy)
        try target.verify(run)
        rejects("permissions") { try target.checkFiles(installed: true) }
        for uid: uid_t in [501, 502, 1234567] {
            precondition(Owner.parse("\(uid)\n") == uid)
        }
        let metadata = copy.appendingPathComponent(".DS_Store")
        try Data().write(to: metadata)
        try target.checkFiles(installed: false)
        let extra = copy.appendingPathComponent("unexpected")
        try Data().write(to: extra)
        rejects("Unexpected file") { try target.checkFiles(installed: false) }
        try fm.removeItem(at: extra)
        let jobURL = copy.appendingPathComponent(Layout.daemonJob)
        let job = try target.plist(Layout.daemonJob)
        func edit(_ change: [String: Any]) throws {
            let value = job.merging(change) { _, new in new }
            try PropertyListSerialization.data(fromPropertyList: value, format: .xml, options: 0).write(to: jobURL)
        }
        for change in [["Label": "other"], ["Program": "/other"], ["BundleProgram": "Contents/other"]] {
            try edit(change)
            rejects { _ = try target.verifyJobs() }
        }
        try edit(["ProgramArguments": ["ChordRunnerHelper", "501"]])
        rejects { try target.verifyJobs() }
        try fm.removeItem(at: jobURL)
        try fm.createSymbolicLink(atPath: jobURL.path, withDestinationPath: source.path(Layout.daemonJob))
        rejects { try target.checkFiles(installed: false) }
        try fm.removeItem(at: jobURL)
        try edit([:])
        // Previous installations have only the script services. The same
        // layout must fail validation with the new build number.
        try fm.removeItem(at: copy.appendingPathComponent(Layout.hyperJob))
        rejects { try target.checkFiles(installed: false) }
        try fm.removeItem(at: copy.appendingPathComponent(Layout.hyperApp))
        rejects("Hyper Key") { try target.verifyJobs() }
        var info = try target.plist("Contents/Info.plist")
        info["CFBundleVersion"] = "18"
        try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0)
            .write(to: copy.appendingPathComponent("Contents/Info.plist"))
        try target.checkFiles(installed: false)
        try target.verifyJobs()
        let helper = copy.appendingPathComponent(Layout.app)
        let moved = folder.appendingPathComponent("moved")
        try fm.moveItem(at: helper, to: moved)
        try fm.createSymbolicLink(at: helper, withDestinationURL: moved)
        rejects { try target.checkFiles(installed: false) }
    }
}
