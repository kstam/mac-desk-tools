import AppKit
import Carbon.HIToolbox
import CoreGraphics
import IOKit.hidsystem

@main
enum HyperTests {
    // Exercise the production tap transformation without installing a tap
    // or posting anything to the user's session.
    static func testRecorderEvents() {
        let left = UInt64(NX_DEVICELCTLKEYMASK | NX_DEVICELALTKEYMASK | NX_DEVICELSHIFTKEYMASK | NX_DEVICELCMDKEYMASK)
        let full = HyperKey.flags.union(CGEventFlags(rawValue: left))
        let modifiers = [kVK_Control, kVK_Option, kVK_Shift, kVK_Command].map(CGKeyCode.init)
        func stream(_ code: Int, flags: CGEventFlags, down: Bool = true, repeated: Bool = false,
                    held: Bool = true, key: HyperKey = .caps) -> [NSEvent] {
            let input = CGEvent(keyboardEventSource: nil, virtualKey: CGKeyCode(code), keyDown: down)!
            input.flags = flags
            input.setIntegerValueField(.keyboardEventAutorepeat, value: repeated ? 1 : 0)
            var events = [CGEvent]()
            let forwarded = key.forwardChord(input, capsHeld: held, capsLocked: false) { events.append($0) }
            if !forwarded { events.append(input) }
            precondition(events.filter { $0 === input }.count == 1)
            return events.map { NSEvent(cgEvent: $0)! }
        }
        for code in [kVK_ANSI_A, kVK_ANSI_1] {
            let events = stream(code, flags: .maskAlphaShift)
            precondition(events.map(\.keyCode) == modifiers + [CGKeyCode(code)] + modifiers.reversed())
            var tracked = NSEvent.ModifierFlags()
            for event in events {
                if event.type == .flagsChanged {
                    tracked = event.modifierFlags
                } else {
                    precondition(event.type == .keyDown && event.keyCode == code)
                    precondition(event.modifierFlags == tracked && UInt64(tracked.rawValue) == full.rawValue)
                }
            }
            precondition(tracked.isEmpty)
            let release = stream(code, flags: [], down: false)
            precondition(release.count == 1 && release[0].type == .keyUp)
            precondition(UInt64(release[0].modifierFlags.rawValue) == full.rawValue)
            let repeated = stream(code, flags: [], repeated: true)
            precondition(repeated.count == 1 && repeated[0].isARepeat)
            precondition(UInt64(repeated[0].modifierFlags.rawValue) == full.rawValue)
        }
        let right = CGEventFlags(rawValue: UInt64(NX_DEVICERCMDKEYMASK)).union(.maskCommand)
        let mixed = stream(kVK_ANSI_A, flags: right, key: HyperKey.choices.last!)
        precondition(mixed.count == 7 && mixed.allSatisfy { $0.keyCode != kVK_Command })
        precondition(mixed.allSatisfy { UInt64($0.modifierFlags.rawValue) & right.rawValue == right.rawValue })
        precondition(UInt64(mixed.last!.modifierFlags.rawValue) == right.rawValue)
        let plain = stream(kVK_ANSI_A, flags: .maskAlphaShift, held: false)
        precondition(plain.count == 1 && plain.first!.modifierFlags == .capsLock)
        print("AppKit received balanced Hyper modifiers, one letter or digit, and intact physical modifiers")
    }

    static func testCapsRecovery() {
        var osLock = true
        var clears = 0
        func clear() -> Bool { clears += 1; osLock = false; return true }
        var state = CapsState(locked: true)
        // A native off notification may precede HID or arrive without
        // a matching edge. The old implementation immediately wrote ON.
        osLock = false
        state.flagsChanged(Int64(kVK_CapsLock))
        state.flagsChanged(255)
        precondition(state.release(1, now: 0, removed: false, read: { fatalError() }, clear: clear))
        precondition(!osLock && clears == 0)

        for native in [false, true, false] {
            state.press.down(1, now: 0)
            osLock = native
            state.flagsChanged(Int64(kVK_CapsLock))
            state.flagsChanged(255)
            precondition(state.release(1, now: 100_000_000, removed: false, read: { osLock }, clear: clear))
            state.flagsChanged(Int64(kVK_CapsLock))
            precondition(state.locked == native && osLock == native && clears == 0)
        }

        // If macOS ignored a very short solo press, never synthesize ON.
        state.press.down(1, now: 0)
        precondition(state.release(1, now: 10_000_000, removed: false, read: { osLock }, clear: clear))
        precondition(!state.locked && clears == 0)
        for scenario in ["chord", "hold", "modifier", "removed"] {
            state.press.down(1, now: 0)
            osLock = true
            if scenario == "chord" { state.press.chord() }
            if scenario == "modifier" { state.flagsChanged(Int64(kVK_Shift)) }
            let duration: UInt64 = scenario == "hold" ? 400_000_000 : 100_000_000
            let previous = clears
            precondition(state.release(1, now: duration, removed: scenario == "removed", read: { osLock }, clear: clear))
            precondition(!state.locked && !osLock && clears == previous + 1)
        }
        // Neither a stale ON snapshot nor a chord can undo native OFF.
        state = CapsState(locked: true)
        state.press.down(1, now: 0)
        state.press.chord()
        precondition(state.release(1, now: 50, removed: false, read: { false }, clear: { fatalError() }))
        precondition(!state.locked)

        // A refused clear or an unconfirmed state must stop remapping.
        state.press.down(1, now: 0)
        precondition(!state.release(1, now: 0, removed: true, read: { true }, clear: { false }))
        state.press.down(1, now: 0)
        precondition(!state.release(1, now: 0, removed: true, read: { true }, clear: { true }))
        state.press.down(1, now: 0)
        precondition(!state.release(1, now: 0, removed: false, read: { nil }, clear: { fatalError() }))
        print("Caps Lock native taps, unpaired flags, stale state, Hyper release and failed correction checks passed")
    }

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

    static func testSession() {
        var snapshot = HyperSession.active
        let monitor = SessionMonitor(read: { snapshot })
        precondition(monitor.current().remaps)
        let queued = mach_absolute_time()
        snapshot = .paused
        precondition(monitor.current() == .paused)
        snapshot = .active
        precondition(monitor.current().remaps)
        precondition(monitor.fresh(queued, hyper: false) && !monitor.fresh(queued, hyper: true))
        precondition(!monitor.fresh(queued, hyper: false, now: queued + SessionMonitor.second))
        precondition(!monitor.fresh(queued, hyper: false, now: queued - 1))
        monitor.transition(.lock)
        precondition(monitor.since >= queued && monitor.current() == .inactive)
        snapshot = .paused
        precondition(monitor.current() == .inactive)
        snapshot = .locked
        precondition(monitor.current() == .locked)
        monitor.transition(.unlock)
        precondition(monitor.current() == .inactive)
        snapshot = .active
        precondition(monitor.current().remaps)
        monitor.transition(.resign)
        precondition(monitor.current() == .inactive)
        monitor.transition(.sleep)
        monitor.transition(.activate)
        precondition(monitor.current() == .inactive)
        snapshot = .paused
        monitor.transition(.wake)
        precondition(monitor.current() == .paused)
        monitor.transition(.resign)
        snapshot = .inactive
        monitor.transition(.activate)
        monitor.transition(.lock)
        precondition(monitor.current() == .inactive)
        snapshot = .locked
        precondition(monitor.current() == .locked)
        monitor.transition(.unlock)
        let before = mach_absolute_time()
        snapshot = .active
        precondition(monitor.current().remaps && monitor.since >= before)

        // A late lock after unlock, with the paired notification lost.
        var now: UInt64 = 1
        let polling = SessionMonitor(clock: { now }, read: { snapshot })
        func poll(_ expected: HyperSession, after seconds: UInt64 = 1) {
            now += seconds * SessionMonitor.second
            precondition(polling.current() == expected)
        }
        polling.transition(.lock)
        poll(.inactive)
        poll(.inactive, after: 4) // no single late sample can reopen the gate
        poll(.inactive)
        poll(.active)
        precondition(!polling.fresh(now - 1, hyper: false, now: now))
        precondition(polling.fresh(now + 1, hyper: true, now: now + 1))
        polling.transition(.lock)
        poll(.inactive)
        snapshot = .paused
        for _ in 0..<4 { poll(.inactive) }
        snapshot = .active
        poll(.inactive)
        poll(.inactive)
        polling.transition(.resign)
        for _ in 0..<4 { poll(.inactive) }
        polling.transition(.activate)
        poll(.inactive)
        poll(.active)
        snapshot = .locked
        polling.transition(.unlock)
        poll(.inactive)
        poll(.locked)
        precondition(!polling.fresh(now - 1, hyper: true, now: now))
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
                       HyperSession.locked.status(for: .caps), HyperSession.paused.status(for: .caps),
                       "Stopped. Retry Hyper Key."] {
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
        testSession()
        testCapsRecovery()
        testRecorderEvents()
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
                if key == source {
                    precondition(output.contains(required) && output.contains(input))
                    for i in 1...4 {
                        let pair = all[i].side | all[i + 4].side
                        let expected = source.side == all[i + 4].side ? source.side : all[i].side
                        precondition(output.rawValue & pair == expected)
                    }
                } else { precondition(output == input) }
            }
            precondition(key.apply(to: [], capsHeld: false, capsLocked: false).isEmpty)
        }
        let key = HyperKey.caps
        let left = all[1...4].reduce(required) { $0.union(CGEventFlags(rawValue: $1.side)) }
        precondition(key.apply(to: .maskAlphaShift, capsHeld: true, capsLocked: false) == left)
        precondition(key.apply(to: [], capsHeld: true, capsLocked: true) == left.union(.maskAlphaShift))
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
