import AppKit
import Carbon.HIToolbox
import CoreGraphics

// User-session only. No XPC connection to the script runner or root detector.
guard getuid() >= 501, geteuid() == getuid(), Owner.read() == getuid() else { exit(1) }

guard ProcessInfo.processInfo.environment["CHORDRUNNER_SERVICE_CDHASH"] != nil else { exit(1) }
if CommandLine.arguments.count > 1 {
    exit(SetupProbe.run(Array(CommandLine.arguments.dropFirst())))
}

let folder = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".config/chordrunner")
func report(_ message: String) {
    try? "\(getpid())\n\(message)\n".write(to: folder.appendingPathComponent("hyper-status"),
                                     atomically: true, encoding: .utf8)
}

final class Remapper {
    let key: HyperKey
    var tap: CFMachPort?
    var caps: CapsLock?
    var paused = true
    var locked = false
    var unavailable = false
    private var checkingAccess = false

    init(_ key: HyperKey) { self.key = key }

    func active() -> Bool {
        !unavailable && !locked && !IsSecureEventInputEnabled()
    }

    func start() throws {
        guard EventAccess().granted(.postEvent) else {
            throw Failure("Allow \(HyperPermission.postEvent.title) for ChordRunner Hyper Key, then retry.")
        }
        var pendingSensor: CapsLock?
        if key == .caps {
            let sensor = CapsLock(active: { [weak self] in self?.paused == false && self?.active() == true }, failed: { [weak self] in
                self?.unavailable = true
                report("Cannot restore Caps Lock. Check keyboard permissions and retry.")
            })
            try sensor.start()
            pendingSensor = sensor
        }
        let events: [CGEventType] = [.keyDown, .keyUp, .flagsChanged]
        let mask = events.reduce(CGEventMask(0)) { $0 | (1 << $1.rawValue) }
        guard let port = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap,
            options: .defaultTap, eventsOfInterest: mask, callback: { _, type, event, context in
                if let context {
                    Unmanaged<Remapper>.fromOpaque(context).takeUnretainedValue().handle(type, event)
                }
                return Unmanaged.passUnretained(event)
            }, userInfo: Unmanaged.passUnretained(self).toOpaque()),
            let source = CFMachPortCreateRunLoopSource(nil, port, 0) else {
            throw Failure("Cannot remap keys. Check \(HyperPermission.postEvent.title) for ChordRunner Hyper Key and retry.")
        }
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: port, enable: true)
        guard CGEvent.tapIsEnabled(tap: port) else {
            CFMachPortInvalidate(port)
            throw Failure("macOS did not enable the keyboard filter. Check Hyper Key access and retry.")
        }
        tap = port
        caps = pendingSensor
        let center = DistributedNotificationCenter.default()
        for (name, state) in [("com.apple.screenIsLocked", true), ("com.apple.screenIsUnlocked", false)] {
            center.addObserver(forName: Notification.Name(name), object: nil, queue: .main) { [weak self] _ in
                self?.locked = state
                self?.refresh()
            }
        }
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didWakeNotification,
            object: nil, queue: .main) { [weak self] _ in
                self?.caps?.reset()
                self?.refresh()
            }
        Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in self?.refresh() }
        refresh(initial: true)
    }

    // HID permission checks can block while Settings updates a grant. Keep
    // them off the event tap's run loop and allow only one check in flight.
    private func checkForRevocation() {
        guard !checkingAccess else { return }
        checkingAccess = true
        let settings = HyperSettings(enabled: true, key: key)
        DispatchQueue.global(qos: .utility).async { [weak self] in
            var access = HyperAccess(settings, interactive: false)
            let missing = access.waiting(check: EventAccess().granted)
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                checkingAccess = false
                guard let missing, !unavailable else { return }
                unavailable = true
                if let tap { CFMachPortInvalidate(tap) }
                tap = nil
                caps = nil
                report("Allow \(missing.title) for ChordRunnerHyperKey, then retry.")
            }
        }
    }

    func refresh(initial: Bool = false) {
        guard !unavailable else { return }
        checkForRevocation()
        let session = CGSessionCopyCurrentDictionary() as? [String: Any]
        let onConsole = session?[kCGSessionOnConsoleKey] as? Bool == true
        let screenLocked = session?["CGSSessionScreenIsLocked"] as? Bool == true
        let suspend = !active() || !onConsole || screenLocked
        if initial || suspend != paused {
            paused = suspend
            caps?.reset()
            report(paused ? "Paused during lock or Secure Input" : "Active: \(key.title)")
        }
    }

    func handle(_ type: CGEventType, _ event: CGEvent) {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            caps?.reset()
            if type == .tapDisabledByTimeout, let tap { CGEvent.tapEnable(tap: tap, enable: true) }
            else { unavailable = true; report("Keyboard filter stopped. Retry Hyper Key.") }
            return
        }
        guard !paused, active() else { return }
        if type == .flagsChanged {
            if event.getIntegerValueField(.keyboardEventKeycode) == kVK_CapsLock {
                caps?.syncLock()
            } else { caps?.chord() }
            return
        }
        if type == .keyDown { caps?.chord() }
        let flags = key.apply(to: event.flags, capsHeld: caps?.press.held == true,
                              capsLocked: caps?.locked == true)
        if flags != event.flags { event.flags = flags }
    }
}

do {
    let settings = try HyperSettings.read(folder.appendingPathComponent("hyper.json"))
    guard settings.enabled else { throw Failure("Off") }
    let remapper = Remapper(settings.key)
    guard let executable = Bundle.main.executableURL else { throw Failure("Cannot locate Hyper Key.") }
    let setup = HyperSetup(settings: settings, interactive: HyperAccess.consume(folder), executable: executable,
                           center: NSWorkspace.shared.notificationCenter, report: report, activate: remapper.start)
    let port = NSMachPort()
    RunLoop.main.add(port, forMode: .default)
    setup.start()
    withExtendedLifetime((remapper, setup)) { CFRunLoopRun() }
} catch {
    report(String(describing: error))
    // Wait for an explicit retry instead of entering a launchd crash loop.
    let port = NSMachPort()
    RunLoop.main.add(port, forMode: .default)
    RunLoop.main.run()
}
