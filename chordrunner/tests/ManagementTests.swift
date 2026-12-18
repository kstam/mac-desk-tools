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
        try testFirstLaunch(source)
        try testLifecycle(root)
        try testActivation(root)
        try testTransaction(root, source)
        try testBundle(root, source)
        print("Owner, service lifecycle, staged installation and upgrade checks passed")
    }

    static func testFirstLaunch(_ app: Layout) throws {
        let value = try Receipt.forBundle(app)
        let old = Receipt(build: value.build - 1, signer: value.signer, payload: value.payload)
        let different = Receipt(build: old.build, signer: String(repeating: "0", count: 64), payload: old.payload)
        let changed = Receipt(build: value.build, signer: value.signer, payload: String(repeating: "a", count: 64))
        precondition(Receipt.parse(value.text) == value)
        for bad in ["", "1 a b\n", value.text + "x", value.text + value.text] {
            precondition(Receipt.parse(bad) == nil)
        }
        for uid: uid_t in [501, 502, 1234567] {
            func plan(_ owner: uid_t?, _ receipt: Receipt?, _ protected: Bool) throws -> String {
                try Management.launchPlan(owner: owner, uid: uid, previous: receipt,
                                          current: value, protected: protected)
            }
            let first = try plan(nil, nil, false)
            let migration = try plan(uid, nil, false)
            let replace = try plan(uid, old, false)
            let recopy = try plan(uid, value, false)
            let normal = try plan(uid, value, true)
            precondition(first == "install" && migration == "update" && replace == "update")
            precondition(recopy == "update" && normal == "ready")
            rejects("account") { _ = try plan(uid + 1, nil, true) }
            rejects("missing") { _ = try plan(nil, old, false) }
            rejects("identity") { _ = try plan(uid, different, false) }
            rejects("different contents") { _ = try plan(uid, changed, false) }
            rejects("older") { try old.checkUpgrade(from: value) }
        }
        rejects("changed during setup") {
            _ = try Management().installScript(app, receipt: changed, updating: true, createOwner: false)
        }
    }

    static func testActivation(_ folder: URL) throws {
        for (status, running, succeeds, registrations) in [
            ("unregistered", false, true, 2), ("unregistered", true, false, 1),
            ("enabled", true, true, 1), ("approval", false, false, 1), ("missing", false, false, 1)
        ] {
            var control = Management(folder: folder, pause: {})
            var attempts = 0
            control.command = Command { args in
                if args[1] == "print" { return (running ? 0 : 1, "") }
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
        var control = Management(folder: folder, pause: {})
        var registered = [String]()
        control.command = Command { args in
            if args[1] == "print" { return (1, "") }
            registered.append(args[2])
            return (0, args[2] == "agent" ? "approval" : "enabled")
        }
        try control.finishSetup(resume: false)
        precondition(registered == ["helper"])
        registered.removeAll()
        rejects("Login Items") { try control.finishSetup(resume: true) }
        precondition(registered == ["helper", "agent"])
    }

    static func testLifecycle(_ folder: URL) throws {
        var calls = [[String]]()
        var states = ["helper": "enabled", "agent": "enabled"]
        var loaded = false
        var pid = true
        var ready = true
        var control = Management(folder: folder)
        let status = control.statusFile
        let write = { try! "Listening\n".write(to: status, atomically: true, encoding: .utf8) }
        control.pause = { if ready { write() } }
        control.command = Command { args in
            calls.append(args)
            if args[0] == "/usr/bin/osascript" { throw Failure("cancelled") }
            if args[1] == "--service" { return (0, states[args[2]]!) }
            if args[1] == "print" {
                if !loaded { return (1, "") }
                return (0, pid ? "job\n\tpid = 123\n}" : "\tstate = spawn scheduled\n\tlast exit code = 78")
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
        rejects("cancelled") { _ = try control.uninstall() }
        precondition(calls.count == 1 && FileManager.default.fileExists(atPath: status.path))
        let removal = calls[0][3]
        try Command()("/bin/sh", "-n", "-c", removal)
        var rest = removal[...]
        for step in ["agent unregister", "helper unregister", "tccutil", "/bin/rm -f", Owner.path] {
            rest = rest[rest.range(of: step)!.upperBound...]
        }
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
        for existing in [true, false] {
            loaded = existing
            calls.removeAll()
            control.pause = { loaded = true; write() }
            let result = try control.configure("cmd+ctrl+j", "/usr/bin/true")
            precondition(result.hasPrefix("Listening"))
            precondition(calls.contains { $0.contains("kickstart") } == existing)
        }
        control.pause = { if ready { write() } }
        ready = false
        rejects("did not report") { _ = try control.startAgent() }
        ready = true
        pid = false
        rejects("exited") { _ = try control.startAgent() }
        rejects("Stopped") { _ = try control.status() }
    }

    // Exercise the actual shell transaction in a disposable folder. Replace
    // only the root checks, service calls and system owner path.
    static func testTransaction(_ folder: URL, _ source: Layout) throws {
        let run = Command()
        let dest = Layout(root: folder.appendingPathComponent("Test.app").path)
        let manager = Management(uid: 502, installed: dest)
        let owner = folder.appendingPathComponent("owner")
        let user = "/bin/launchctl asuser 502 /usr/bin/sudo -n -H -u '#502'"
        let receipt = folder.appendingPathComponent("receipt")
        let expected = try Receipt.forBundle(source)
        func simulate(_ update: Bool, finder: Bool = false, fail: String? = nil) throws {
            var script = try manager.installScript(finder ? dest : source, receipt: expected,
                                                   updating: update, createOwner: !update, finder: finder)
                .replacingOccurrences(of: Receipt.path, with: "\"\(receipt.path)\"")
                .replacingOccurrences(of: Owner.path, with: "\"\(owner.path)\"")
                .replacingOccurrences(of: user + " /bin/cat", with: "/bin/cat")
                .replacingOccurrences(of: "test \"$(/usr/bin/stat -f %u .)\" = 0", with: "test -d .")
            script = script.components(separatedBy: "\n").map {
                $0.hasPrefix(user) && $0.contains("--service") ? ":" : $0
            }.joined(separator: "\n")
            for forbidden in ["/Applications/", Receipt.path, Owner.path, "--service", "sudo", "launchctl", "tccutil"] {
                precondition(!script.contains(forbidden))
            }
            if let fail { script = script.replacingOccurrences(of: fail, with: "/usr/bin/false #") }
            try run("/bin/sh", "-eu", "-c", script)
        }
        rejects { try simulate(false, fail: "/usr/bin/codesign") }
        precondition(!dest.exists && !FileManager.default.fileExists(atPath: owner.path))
        let publish = "/bin/mv -f \"$stage/receipt\""
        rejects { try simulate(false, fail: publish) }
        precondition(!dest.exists && !FileManager.default.fileExists(atPath: owner.path))
        precondition(!FileManager.default.fileExists(atPath: receipt.path))
        try simulate(false)
        let value = try String(contentsOf: owner, encoding: .utf8)
        precondition(value == "502\n")
        try dest.verify(run)
        let marker = dest.path(".DS_Store")
        try Data().write(to: URL(fileURLWithPath: marker))
        rejects { try simulate(true, fail: "/bin/mv \"$stage/ChordRunner.app\"") }
        precondition(FileManager.default.fileExists(atPath: marker))
        try "previous\n".write(to: receipt, atomically: true, encoding: .utf8)
        for finder in [false, true] {
            rejects { try simulate(true, finder: finder, fail: publish) }
            let record = try String(contentsOf: receipt, encoding: .utf8)
            let remaining = try FileManager.default.contentsOfDirectory(atPath: folder.path)
            precondition(record == "previous\n" && FileManager.default.fileExists(atPath: marker))
            precondition(!remaining.contains { $0.hasPrefix(".chordrunner-") })
            try dest.verify(run)
        }
        try simulate(true)
        precondition(!FileManager.default.fileExists(atPath: marker))
        try dest.verify(run)
        try simulate(true, finder: true)
        let text = try String(contentsOf: receipt, encoding: .utf8)
        let approved = try Receipt.forBundle(dest)
        precondition(Receipt.parse(text) == approved)
        try run("/usr/bin/diff", "-qr", source.root, dest.root)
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
        try fm.createDirectory(at: copy, withIntermediateDirectories: false)
        let stage = try source.stageCommands(reader: "")
        let cd = "cd \"$1\"\n"
        rejects { try run("/bin/sh", "-eu", "-c", cd + stage.replacingOccurrences(of: "/usr/bin/shasum", with: "/usr/bin/false"), "test", copy.path) }
        try run("/bin/sh", "-eu", "-c", cd + stage, "test", copy.path)
        try target.verify(run)
        try target.requireSameSigner(as: source)
        let receipt = try Receipt.forBundle(source)
        for uid: uid_t in [501, 502, 1234567] {
            precondition(Owner.parse("\(uid)\n") == uid)
            let legacy = try target.verifyJobs(owner: uid, migrating: false) { uid }
            precondition(!legacy)
            rejects("account") { _ = try target.verifyJobs(owner: uid, migrating: false) { uid + 1 } }
            rejects("account") { _ = try target.verifyJobs(owner: uid, migrating: false) { nil } }
            let control = Management(uid: uid, installed: target)
            for (update, create) in [(false, true), (true, true), (true, false)] {
                let script = try control.installScript(source, receipt: receipt, updating: update, createOwner: create)
                try run("/bin/sh", "-n", "-c", script)
                precondition(!script.contains("tccutil") && !script.contains("swiftc"))
                precondition(script.contains("agent unregister") == update)
                precondition(script.contains("printf '%s\\n' \(uid) >") == create)
                if update {
                    precondition(script.range(of: "codesign")!.upperBound < script.range(of: "agent unregister")!.lowerBound)
                }
            }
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
            rejects { _ = try target.verifyJobs(owner: nil, migrating: false) }
        }
        try edit(["ProgramArguments": ["ChordRunnerHelper", "501"]])
        let legacy = try target.verifyJobs(owner: 501, migrating: true)
        precondition(legacy)
        rejects { _ = try target.verifyJobs(owner: 502, migrating: true) }
        rejects { _ = try target.verifyJobs(owner: 501, migrating: false) }
        rejects { _ = try target.verifyJobs(owner: nil, migrating: false) }
        try fm.removeItem(at: jobURL)
        try fm.createSymbolicLink(atPath: jobURL.path, withDestinationPath: source.path(Layout.daemonJob))
        rejects { try target.checkFiles(installed: false) }
        try fm.removeItem(at: jobURL)
        try edit([:])
        let helper = copy.appendingPathComponent(Layout.app)
        let moved = folder.appendingPathComponent("moved")
        try fm.moveItem(at: helper, to: moved)
        try fm.createSymbolicLink(at: helper, withDestinationURL: moved)
        rejects { try target.checkFiles(installed: false) }
    }
}
