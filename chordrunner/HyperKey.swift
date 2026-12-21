import AppKit
import Carbon.HIToolbox
import CoreGraphics
import IOKit.hidsystem

// Only .active may modify events. At the lock screen the USB helper can
// still recognize the saved physical script shortcut, even with secure input.
enum HyperSession {
    case active, locked, paused, inactive

    init(onConsole: Bool, locked: Bool, secureInput: Bool) {
        if !onConsole { self = .inactive }
        else if locked { self = .locked }
        else { self = secureInput ? .paused : .active }
    }

    static func current() -> Self {
        guard let session = CGSessionCopyCurrentDictionary() as? [String: Any],
              session[kCGSessionUserIDKey] as? uid_t == getuid(),
              session[kCGSessionOnConsoleKey] as? Bool == true else { return .inactive }
        // The lock key can be absent in an unlocked session.
        let lock = session["CGSSessionScreenIsLocked"]
        guard lock == nil || lock is Bool else { return .inactive }
        return Self(onConsole: true, locked: lock as? Bool == true, secureInput: IsSecureEventInputEnabled())
    }

    var remaps: Bool { self == .active }

    func status(for key: HyperKey) -> String {
        switch self {
        case .active: return "Active: \(key.title)"
        case .locked: return "Paused while locked: \(key.title)"
        case .paused: return "Paused during Secure Input"
        case .inactive: return "Paused while this session is inactive"
        }
    }
}

// Main run loop only. Notifications close the gate even if Quartz has
// not caught up yet. An unlock or activation alone cannot grant access.
final class SessionMonitor: NSObject {
    enum Transition { case lock, unlock, resign, activate, sleep, wake }

    private let read: () -> HyperSession
    private let clock: () -> UInt64
    private var expectedLock: Bool?
    private var disagreement: (state: HyperSession, first: UInt64, last: UInt64)?
    private var away = false
    private var sleeping = false
    private var previous: HyperSession?
    private(set) var since: UInt64
    private var hyperSince: UInt64 = 0
    static let second: UInt64 = {
        var time = mach_timebase_info_data_t()
        guard mach_timebase_info(&time) == KERN_SUCCESS, time.numer > 0 else { return 0 }
        return 1_000_000_000 * UInt64(time.denom) / UInt64(time.numer)
    }()
    private var changed: (() -> Void)?

    init(clock: @escaping () -> UInt64 = mach_absolute_time, read: @escaping () -> HyperSession = HyperSession.current) {
        self.clock = clock
        since = clock()
        self.read = read
    }

    // A delayed notification can outlive its matching transition. Require
    // consistent on-console observations across two one-second poll intervals.
    // A timer gap, Secure Input or any new transition invalidates the samples.
    private func reconciled(_ snapshot: HyperSession) -> Bool {
        guard let expectedLock, expectedLock != (snapshot == .locked) else { return true }
        guard snapshot != .paused, Self.second > 0 else {
            disagreement = nil
            return false
        }
        let now = clock()
        guard let prior = disagreement, prior.state == snapshot,
              now - prior.last < 2 * Self.second else {
            disagreement = (snapshot, now, now)
            return false
        }
        disagreement = (snapshot, prior.first, now)
        return now - prior.first >= 2 * Self.second
    }

    func current() -> HyperSession {
        let snapshot = read()
        // Never promote Secure Input to a confirmed lock on notification
        // alone. Reconcile both lock and unlock with an on-console sample.
        let state: HyperSession
        if away || sleeping || snapshot == .inactive {
            disagreement = nil
            state = .inactive
        } else if reconciled(snapshot) {
            disagreement = nil
            expectedLock = nil
            state = snapshot
        } else {
            state = .inactive
        }
        // Include transitions seen only by polling. Secure Input alone
        // must not disrupt a physical shortcut in the active session.
        if let previous, previous != state {
            hyperSince = clock()
            if previous == .inactive || previous == .locked || state == .inactive || state == .locked {
                since = hyperSince
            }
        }
        previous = state
        return state
    }

    func fresh(_ timestamp: UInt64, hyper: Bool, now: UInt64 = mach_absolute_time()) -> Bool {
        timestamp > since && (!hyper || timestamp > hyperSince) && timestamp <= now && now - timestamp < Self.second
    }

    func transition(_ event: Transition) {
        since = clock()
        disagreement = nil
        switch event {
        case .lock: expectedLock = true
        case .unlock: expectedLock = false
        case .resign: away = true
        case .activate: away = false
        case .sleep: sleeping = true
        case .wake: sleeping = false
        }
        _ = current()
        changed?()
    }

    func watch(_ changed: @escaping () -> Void) {
        self.changed = changed
        let distributed = DistributedNotificationCenter.default()
        for (name, event) in [("com.apple.screenIsLocked", Transition.lock), ("com.apple.screenIsUnlocked", .unlock)] {
            _ = distributed.addObserver(forName: Notification.Name(name), object: nil, queue: .main) { [weak self] _ in
                self?.transition(event)
            }
        }
        let workspace = NSWorkspace.shared.notificationCenter
        for (name, event) in [(NSWorkspace.sessionDidResignActiveNotification, Transition.resign),
                              (NSWorkspace.sessionDidBecomeActiveNotification, .activate),
                              (NSWorkspace.willSleepNotification, .sleep), (NSWorkspace.didWakeNotification, .wake)] {
            _ = workspace.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                self?.transition(event)
            }
        }
        _ = current()
    }
}

enum HyperPermission: String, CaseIterable {
    case postEvent = "post-event"
    case input

    var title: String {
        if self == .input { return "Input Monitoring" }
        if #available(macOS 27.3, *) { return "System & App Protection Override" }
        return "Accessibility"
    }

    var waiting: String { "Waiting for " + title }
}

// One explicit activation can request each missing grant once. Login, crash
// recovery and status checks never arm a request. No file grants access.
struct HyperAccess {
    private let required: [HyperPermission]
    private var remaining: Set<HyperPermission>

    init(_ settings: HyperSettings, interactive: Bool) {
        required = !settings.enabled ? [] : (settings.key == .caps ? [.postEvent, .input] : [.postEvent])
        remaining = interactive ? Set(required) : []
    }

    mutating func waiting(check: (HyperPermission, Bool) throws -> Bool) rethrows -> HyperPermission? {
        for permission in required {
            let mayRequest = remaining.remove(permission) != nil
            if try !check(permission, mayRequest) { return permission }
        }
        return nil
    }

    static func requestFile(_ folder: URL) -> URL { folder.appendingPathComponent("hyper-request") }

    static func arm(_ folder: URL, now: Date = Date()) throws {
        try String(now.timeIntervalSince1970).write(to: requestFile(folder), atomically: true, encoding: .utf8)
    }

    static func consume(_ folder: URL, now: Date = Date()) -> Bool {
        let file = requestFile(folder)
        guard let raw = try? String(contentsOf: file, encoding: .utf8),
              unlink(file.path) == 0, let time = Double(raw) else { return false }
        return (0...60).contains(now.timeIntervalSince1970 - time)
    }
}

// Quartz side masks distinguish the two physical keys for each modifier.
struct HyperKey: Equatable, Hashable, Identifiable {
    let id: String
    let title: String
    let side: UInt64
    let usage: UInt32

    init(_ id: String, _ title: String, _ usage: UInt32, _ side: Int32 = 0) {
        self.id = id
        self.title = title
        self.side = UInt64(side)
        self.usage = usage
    }

    static let caps = HyperKey("caps-lock", "Caps Lock ⇪", Shortcut.capsLock)
    static let choices = [
        caps,
        HyperKey("left-control", "Left Control ⌃", 0xe0, NX_DEVICELCTLKEYMASK),
        HyperKey("left-shift", "Left Shift ⇧", 0xe1, NX_DEVICELSHIFTKEYMASK),
        HyperKey("left-option", "Left Option ⌥", 0xe2, NX_DEVICELALTKEYMASK),
        HyperKey("left-command", "Left Command ⌘", 0xe3, NX_DEVICELCMDKEYMASK),
        HyperKey("right-control", "Right Control ⌃", 0xe4, NX_DEVICERCTLKEYMASK),
        HyperKey("right-shift", "Right Shift ⇧", 0xe5, NX_DEVICERSHIFTKEYMASK),
        HyperKey("right-option", "Right Option ⌥", 0xe6, NX_DEVICERALTKEYMASK),
        HyperKey("right-command", "Right Command ⌘", 0xe7, NX_DEVICERCMDKEYMASK)
    ]

    static let flags: CGEventFlags = [.maskControl, .maskAlternate, .maskCommand, .maskShift]
}

// This file is independent of the script listener's config.json.
struct HyperSettings: Equatable {
    var enabled = false
    var key = HyperKey.caps

    static func read(_ file: URL) throws -> Self {
        let data: Data
        do { data = try Data(contentsOf: file) }
        catch CocoaError.fileReadNoSuchFile { return Self() }
        let values = try JSONDecoder().decode([String].self, from: data)
        guard values.count == 2, ["on", "off"].contains(values[0]),
              let key = HyperKey.choices.first(where: { $0.id == values[1] }) else {
            throw Failure("Invalid Hyper Key settings.")
        }
        return Self(enabled: values[0] == "on", key: key)
    }

    func save(_ file: URL) throws {
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(),
            withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        try JSONEncoder().encode([enabled ? "on" : "off", key.id]).write(to: file, options: .atomic)
    }
}
