import Foundation
import Carbon.HIToolbox
import CoreGraphics
import IOKit.hidsystem

// Only .active may modify events. At the lock screen the USB helper can
// still recognize the saved physical script shortcut, even with secure input.
enum HyperSession {
    case active, locked, paused

    init(onConsole: Bool, locked: Bool, secureInput: Bool) {
        if !onConsole { self = .paused }
        else if locked { self = .locked }
        else { self = secureInput ? .paused : .active }
    }

    static func current(lockNotified: Bool = false) -> Self {
        let session = CGSessionCopyCurrentDictionary() as? [String: Any]
        return Self(onConsole: session?[kCGSessionOnConsoleKey] as? Bool == true,
                    locked: lockNotified || session?["CGSSessionScreenIsLocked"] as? Bool == true,
                    secureInput: IsSecureEventInputEnabled())
    }

    var remaps: Bool { self == .active }

    func status(for key: HyperKey) -> String {
        switch self {
        case .active: return "Active: \(key.title)"
        case .locked: return "Paused while locked: \(key.title)"
        case .paused: return "Paused during Secure Input or while this session is inactive"
        }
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
