import Foundation

@main
enum HyperBindingTests {
    static func main() throws {
        for console in [false, true] {
            for locked in [false, true] {
                for secure in [false, true] {
                    let session = HyperSession(onConsole: console, locked: locked, secureInput: secure)
                    precondition(session.remaps == (console && !locked && !secure))
                    precondition((session == .locked) == (console && locked))
                }
            }
        }
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let config = dir.appendingPathComponent("hyper.json")
        let report = dir.appendingPathComponent("hyper-status")
        let caps = HyperSettings(enabled: true, key: .caps)
        let right = HyperSettings(enabled: true, key: HyperKey.choices.last!)
        try caps.save(config)
        func status(_ text: String) throws {
            try Data("42\n\(text)\n".utf8).write(to: report, options: .atomic)
        }
        try status("Active: Caps Lock ⇪")
        var running = true
        var session = HyperSession.active
        let binding = HyperBinding(folder: dir, running: { $0 == 42 && running },
                                   session: { session })
        let before = mach_absolute_time()
        let settings = Settings(shortcut: "ctrl+opt+shift+cmd+k", script: "/usr/bin/true",
                                approvedFingerprint: try ScriptTrust.fingerprint("/usr/bin/true"))
        let file = dir.appendingPathComponent("config.json")
        try settings.save(file)
        let monitor = SessionMonitor(read: { session })
        let lock = dir.appendingPathComponent("lock")
        var denials = 0
        let ordinary = Runner(Settings(shortcut: settings.shortcut, script: settings.script),
                              lockFile: lock, monitor: monitor) { message in
            precondition(message.contains("blocked while locked"))
            denials += 1
        }
        ordinary.hyper = binding
        var step = 0
        var exits = 0
        let runner = Runner(settings, lockFile: lock, monitor: monitor) { message in
            precondition(message == "Listening. Last script exit 0")
            exits += 1
            if exits == 1 {
                precondition(step == 5 && session == .active)
                print("Unlocked Hyper + K ran /usr/bin/true, exit 0")
                // Respect the real runner’s one-second suppression window.
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.1) {
                    session = .locked
                    monitor.transition(.lock)
                    precondition(!binding.permits(mach_absolute_time())) // stale active report
                    try! status("Paused while locked: Caps Lock ⇪")
                }
                return
            }
            precondition(exits == 2 && step == 8 && session == .locked && denials == 1)
            print("Locked Hyper + K ran /usr/bin/true, exit 0")
            try? FileManager.default.removeItem(at: dir)
            print("Hyper source changes, Secure Input and stale session checks passed")
            exit(0)
        }
        runner.hyper = binding
        alarm(10)
        var shortcut = Shortcut(settings.shortcut)!
        var device = Shortcut.State()
        func pressHyperK() {
            precondition(device.update(shortcut, 0x39, down: true) == nil)
            precondition(device.update(shortcut, 14, down: true) == .hyper)
            runner.triggerHyper(at: mach_absolute_time())
            precondition(device.update(shortcut, 14, down: true) == nil)
            precondition(device.update(shortcut, 14, down: false) == nil)
            precondition(device.update(shortcut, 0x39, down: false) == nil)
        }

        func checkSelection(_ usage: UInt32) {
            step += 1
            let now = mach_absolute_time()
            precondition(!binding.permits(before))
            switch step {
            case 1:
                precondition(usage == 0x39 && binding.permits(now))
                session = .paused
                precondition(!binding.permits(now))
                session = .active
                running = false
                precondition(!binding.permits(now))
                running = true
                try! status(HyperSession.paused.status(for: .caps))
                precondition(!binding.permits(now))
            case 2:
                precondition(usage == 0 && !binding.permits(now))
                try! right.save(config)
                try! status("Active: Right Command ⌘")
            case 3:
                precondition(usage == 0xe7 && binding.permits(now))
                try! caps.save(config)
                precondition(!binding.permits(now)) // status still names the old key
                try! HyperSettings().save(config)
            case 4:
                precondition(usage == 0 && !binding.permits(now))
                try! caps.save(config)
                try! status("Active: Caps Lock ⇪")
            case 5:
                precondition(usage == 0x39 && binding.permits(now))
                pressHyperK()
            case 6:
                precondition(usage == 0x39 && binding.permits(now) && !session.remaps)
                session = .active
                precondition(!binding.permits(now)) // stale lock report
                try! status("Active: Caps Lock ⇪")
            case 7:
                precondition(usage == 0x39 && binding.permits(now))
                session = HyperSession(onConsole: true, locked: true, secureInput: true)
                try! status(session.status(for: .caps))
            case 8:
                precondition(usage == 0x39 && !session.remaps)
                running = false
                precondition(!binding.permits(now))
                running = true
                session = HyperSession(onConsole: false, locked: true, secureInput: true)
                precondition(!binding.permits(now))
                session = .locked
                precondition(binding.permits(now))
                ordinary.triggerHyper(at: mach_absolute_time())
                pressHyperK()
            default: fatalError("Unexpected source change")
            }
        }
        var pendingDisable: (() -> Void)?
        binding.watch { usage, acknowledge in
            let pending = mach_absolute_time()
            precondition(!binding.permits(pending))
            shortcut.selectHyper(usage)
            device.resetHyper()
            if step == 1 {
                // Change the binding again while the disable reply is in flight.
                pendingDisable = acknowledge
                checkSelection(usage)
                return
            }
            // The old reply must not arm the newly selected key.
            pendingDisable?()
            pendingDisable = nil
            DispatchQueue.main.async {
                precondition(!binding.permits(mach_absolute_time()))
                acknowledge()
                DispatchQueue.main.async {
                    precondition(!binding.permits(pending))
                    checkSelection(usage)
                }
            }
        }
        dispatchMain()
    }
}
