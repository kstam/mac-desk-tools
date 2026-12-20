import AppKit
import CoreGraphics
import IOKit.hidsystem

@main
enum HyperTests {
    static func testEventAccess() {
        var post = kIOHIDAccessTypeUnknown
        var input = kIOHIDAccessTypeDenied
        var requests = [HyperPermission]()
        let access = EventAccess(check: { type in
            if type == kIOHIDRequestTypePostEvent { return post }
            precondition(type == kIOHIDRequestTypeListenEvent)
            return input
        }, askPost: {
            requests.append(.postEvent)
            return true  // A successful request is not a grant.
        }, askInput: { type in
            precondition(type == kIOHIDRequestTypeListenEvent)
            requests.append(.input)
            return false
        })
        let settings = HyperSettings(enabled: true, key: .caps)
        var setup = HyperAccess(settings, interactive: true)
        // Keep the same agent alive through a decision more than a minute later.
        for _ in 0..<35 { precondition(setup.waiting(check: access.granted) == .postEvent) }
        precondition(requests == [.postEvent])
        post = kIOHIDAccessTypeGranted
        for _ in 0..<3 { precondition(setup.waiting(check: access.granted) == .input) }
        precondition(requests == [.postEvent, .input])
        input = kIOHIDAccessTypeGranted
        precondition(setup.waiting(check: access.granted) == nil)
        var alreadyApproved = HyperAccess(settings, interactive: true)
        precondition(alreadyApproved.waiting(check: access.granted) == nil)
        post = kIOHIDAccessTypeDenied
        precondition(!access.granted(.postEvent) && access.granted(.input))
        post = kIOHIDAccessTypeUnknown
        precondition(!access.granted(.postEvent))
        precondition(requests == [.postEvent, .input])
        print("Hyper Key delayed grants, distinct HID permissions and revocation checks passed")
    }

    static func testAccess() {
        var requests = [HyperPermission]()
        var grants = Set<HyperPermission>()
        func check(_ permission: HyperPermission, _ request: Bool) -> Bool {
            if request { requests.append(permission) }
            return grants.contains(permission)
        }
        let enabled = HyperSettings(enabled: true, key: .caps)
        var off = HyperAccess(HyperSettings(), interactive: true)
        precondition(off.waiting(check: check) == nil && requests.isEmpty)
        var login = HyperAccess(enabled, interactive: false)
        precondition(login.waiting(check: check) == .postEvent && requests.isEmpty)
        var caps = HyperAccess(enabled, interactive: true)
        for _ in 0..<5 { precondition(caps.waiting(check: check) == .postEvent) }
        precondition(requests == [.postEvent])
        grants.insert(.postEvent)
        for _ in 0..<5 { precondition(caps.waiting(check: check) == .input) }
        precondition(requests == [.postEvent, .input])
        precondition(login.waiting(check: check) == .input)
        grants.insert(.input)
        precondition(caps.waiting(check: check) == nil && login.waiting(check: check) == nil)
        precondition(requests == [.postEvent, .input])
        grants.remove(.input)
        for key in HyperKey.choices where key != .caps {
            requests.removeAll()
            var modifier = HyperAccess(HyperSettings(enabled: true, key: key), interactive: true)
            precondition(modifier.waiting(check: check) == nil && requests == [.postEvent])
        }
        print("Hyper Key automatic activation, missing grants and silent login checks passed")
    }

    static func testGuide() {
        let current = OperatingSystemVersion(majorVersion: 27, minorVersion: 3, patchVersion: 0)
        let waiting = HyperPermission.postEvent.waiting
        let first = HyperGuide(status: waiting, version: current)!
        precondition(first.permission == .postEvent && first.usesOverride)
        precondition(first.pane == "System & App Protection Override")
        precondition(first.settingsURL.absoluteString.hasSuffix("Privacy_Accessibility"))
        let second = HyperGuide(status: HyperPermission.input.waiting, version: current)!
        precondition(second.permission == .input && !second.usesOverride)
        precondition(second.pane == "Input Monitoring" && second.settingsURL.absoluteString.hasSuffix("Privacy_ListenEvent"))
        for (major, minor, title) in [(26, 6, "Accessibility"), (27, 2, "Device Control and Data Access")] {
            let version = OperatingSystemVersion(majorVersion: major, minorVersion: minor, patchVersion: 0)
            let older = HyperGuide(status: waiting, version: version)!
            precondition(!older.usesOverride && older.pane == title)
        }
        for status in ["Off", "Waiting for Hyper Key to start…", "Active: Caps Lock ⇪",
                       "Paused during lock or Secure Input", "Stopped. Retry Hyper Key."] {
            precondition(HyperGuide(status: status) == nil)
        }
        print("Hyper Key setup steps, settings links and completion checks passed")
    }

    // Freeze the first decision for the life of each test process. The parent
    // changes the grant on disk while the same setup loop stays alive.
    static func simulatedAccess(_ dir: URL) throws -> EventAccess {
        let state = try String(contentsOf: dir.appendingPathComponent("grant"), encoding: .utf8)
        return EventAccess(check: { type in
            let granted = state == "both" || (type == kIOHIDRequestTypePostEvent && state == "post")
            return granted ? kIOHIDAccessTypeGranted : kIOHIDAccessTypeUnknown
        }, askPost: {
            try! Data().write(to: dir.appendingPathComponent("asked-post"), options: .withoutOverwriting)
            return false
        }, askInput: { _ in
            try! Data().write(to: dir.appendingPathComponent("asked-input"), options: .withoutOverwriting)
            return false
        })
    }

    static func testSetup(_ dir: URL) throws {
        let executable = dir.appendingPathComponent("probe")
        try FileManager.default.copyItem(at: Bundle.main.executableURL!, to: executable)
        let file = dir.appendingPathComponent("grant")
        let settings = HyperSettings(enabled: true, key: .caps)
        for together in [true, false] {
            try Data("none".utf8).write(to: file)
            let cached = try simulatedAccess(dir)
            let parent = getpid()
            var messages: [String] = []
            var activations = 0
            let setup = HyperSetup(settings: settings, interactive: true, executable: executable,
                                   center: NotificationCenter(), report: { message in
                messages.append(message)
                let next = together || message == HyperPermission.input.waiting ? "both" : "post"
                try! Data(next.utf8).write(to: file)
            }, activate: {
                precondition(getpid() == parent)
                activations += 1
            })
            setup.start()
            let deadline = Date().addingTimeInterval(12)
            while activations == 0 && Date() < deadline {
                RunLoop.main.run(until: Date().addingTimeInterval(0.05))
            }
            let expected = together ? [HyperPermission.postEvent.waiting]
                : [HyperPermission.postEvent.waiting, HyperPermission.input.waiting]
            precondition(messages == expected && activations == 1)
            precondition(!cached.granted(.postEvent)) // The old in-process loop would still be waiting.
            try FileManager.default.removeItem(at: dir.appendingPathComponent("asked-post"))
            let input = dir.appendingPathComponent("asked-input")
            if together { precondition(!FileManager.default.fileExists(atPath: input.path)) }
            else { try FileManager.default.removeItem(at: input) }
        }
        // A silent login or upgrade stays idle until the user leaves
        // Settings or returns to ChordRunner. Neither event arms a prompt.
        try Data("none".utf8).write(to: file)
        var messages = [String]()
        var activations = 0
        let silent = HyperSetup(settings: settings, interactive: false, executable: executable,
                                center: NotificationCenter(), report: { messages.append($0) },
                                activate: { activations += 1 })
        func waitFor(_ condition: () -> Bool) {
            let deadline = Date().addingTimeInterval(5)
            while !condition() && Date() < deadline {
                RunLoop.main.run(until: Date().addingTimeInterval(0.05))
            }
            precondition(condition())
        }
        silent.start()
        waitFor { messages == [HyperPermission.postEvent.waiting] }
        try Data("post".utf8).write(to: file)
        silent.workspaceChanged(NSWorkspace.didActivateApplicationNotification, bundleID: "other.app")
        RunLoop.main.run(until: Date().addingTimeInterval(0.6))
        precondition(messages.count == 1 && activations == 0)
        silent.workspaceChanged(NSWorkspace.didDeactivateApplicationNotification, bundleID: "com.apple.systempreferences")
        waitFor { messages == [HyperPermission.postEvent.waiting, HyperPermission.input.waiting] }
        try Data("both".utf8).write(to: file)
        silent.workspaceChanged(NSWorkspace.didActivateApplicationNotification, bundleID: "local.chordrunner.settings")
        waitFor { activations == 1 }
        silent.workspaceChanged(NSWorkspace.didTerminateApplicationNotification, bundleID: "com.apple.systempreferences")
        RunLoop.main.run(until: Date().addingTimeInterval(0.6))
        precondition(activations == 1 && messages.count == 2)
        for name in ["asked-post", "asked-input"] {
            precondition(!FileManager.default.fileExists(atPath: dir.appendingPathComponent(name).path))
        }
        print("Hyper Key silent startup, Settings return and completed setup checks passed")

        // A generic success exit, a failed launch or an invalid command cannot grant access.
        for path in ["/usr/bin/true", "/usr/bin/false", dir.appendingPathComponent("missing").path] {
            do {
                _ = try SetupProbe(executable: URL(fileURLWithPath: path)).check(.postEvent, request: false)
                preconditionFailure("Unexpected probe result")
            } catch {}
        }
        precondition(SetupProbe.run(["--check", "invalid"]) == 64)
        print("Hyper Key fresh process checks, combined and separate approvals, and probe failures passed")
    }

    static func main() throws {
        if CommandLine.arguments.count > 1 {
            let access = try simulatedAccess(Bundle.main.executableURL!.deletingLastPathComponent())
            exit(SetupProbe.run(Array(CommandLine.arguments.dropFirst()), access: access))
        }
        testGuide()
        testEventAccess()
        testAccess()
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let file = dir.appendingPathComponent("hyper.json")
        let initial = try HyperSettings.read(file)
        precondition(!initial.enabled && initial.key == .caps)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: false)
        try testSetup(dir)
        let now = Date()
        try HyperAccess.arm(dir, now: now)
        precondition(!HyperAccess.consume(dir, now: now.addingTimeInterval(61)))
        try HyperAccess.arm(dir, now: now)
        precondition(!HyperAccess.consume(dir, now: now.addingTimeInterval(-1)))
        let all = HyperKey.choices
        precondition(all.count == 9 && Set(all.map(\.id)).count == 9 && Set(all.map(\.side)).count == 9)
        let required: CGEventFlags = [.maskControl, .maskAlternate, .maskCommand, .maskShift]
        for key in all {
            let value = HyperSettings(enabled: true, key: key)
            try value.save(file)
            let saved = try HyperSettings.read(file)
            precondition(saved == value)
            for source in all {
                let input = CGEventFlags(rawValue: source.side).union(.maskNumericPad)
                let output = key.apply(to: input, capsHeld: source == .caps, capsLocked: false)
                precondition(output == (key == source ? input.union(required) : input))
            }
            precondition(key.apply(to: [], capsHeld: false, capsLocked: false).isEmpty)
        }
        let key = HyperKey.caps
        precondition(key.apply(to: .maskAlphaShift, capsHeld: true, capsLocked: false) == required)
        precondition(key.apply(to: [], capsHeld: true, capsLocked: true) == required.union(.maskAlphaShift))
        precondition(key.apply(to: .maskAlphaShift, capsHeld: false, capsLocked: false) == .maskAlphaShift)
        try Data(#"["on","f1"]"#.utf8).write(to: file)
        precondition((try? HyperSettings.read(file)) == nil)
        var caps = CapsPress()
        caps.down(1, now: 0)
        caps.down(1, now: 20)
        precondition(caps.held && caps.up(1, now: 100_000_000))
        precondition(!caps.up(1, now: 101_000_000) && !caps.held)
        caps.down(1, now: 0)
        caps.chord()
        precondition(!caps.up(1, now: 50_000_000))
        caps.down(1, now: 0)
        precondition(!caps.up(1, now: 400_000_000))
        caps.down(1, now: 0)
        caps.down(2, now: 10)
        precondition(!caps.up(1, now: 20) && caps.held)
        precondition(!caps.up(2, now: 30) && !caps.held)
        print("Hyper Key choices, exact sides, Quick Press and multi-keyboard checks passed")
    }
}
