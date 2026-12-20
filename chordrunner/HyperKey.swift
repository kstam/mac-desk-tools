import Foundation
import CoreGraphics
import IOKit.hidsystem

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

    init(_ id: String, _ title: String, _ side: Int32 = 0) {
        self.id = id
        self.title = title
        self.side = UInt64(side)
    }

    static let caps = HyperKey("caps-lock", "Caps Lock ⇪")
    static let choices = [
        caps,
        HyperKey("left-control", "Left Control ⌃", NX_DEVICELCTLKEYMASK),
        HyperKey("left-shift", "Left Shift ⇧", NX_DEVICELSHIFTKEYMASK),
        HyperKey("left-option", "Left Option ⌥", NX_DEVICELALTKEYMASK),
        HyperKey("left-command", "Left Command ⌘", NX_DEVICELCMDKEYMASK),
        HyperKey("right-control", "Right Control ⌃", NX_DEVICERCTLKEYMASK),
        HyperKey("right-shift", "Right Shift ⇧", NX_DEVICERSHIFTKEYMASK),
        HyperKey("right-option", "Right Option ⌥", NX_DEVICERALTKEYMASK),
        HyperKey("right-command", "Right Command ⌘", NX_DEVICERCMDKEYMASK)
    ]

    static let flags: CGEventFlags = [.maskControl, .maskAlternate, .maskCommand, .maskShift]

    func apply(to flags: CGEventFlags, capsHeld: Bool, capsLocked: Bool) -> CGEventFlags {
        if self != .caps { return flags.rawValue & side != 0 ? flags.union(Self.flags) : flags }
        guard capsHeld else { return flags }
        // Quartz can deliver the native latch before the HID correction.
        // Preserve the lock state from before the press on the chord itself.
        let original = capsLocked ? flags.union(.maskAlphaShift) : flags.subtracting(.maskAlphaShift)
        return original.union(Self.flags)
    }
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

// Caps Lock reports a latched flag in Quartz. Use its physical HID edges for
// hold and release, including taps shorter than the keyboard's lock delay.
struct CapsPress {
    private var devices = Set<UInt64>()
    private var since: UInt64 = 0
    private var used = false
    var held: Bool { !devices.isEmpty }

    mutating func down(_ device: UInt64, now: UInt64) {
        if !held { since = now; used = false }
        if devices.insert(device).inserted && devices.count > 1 { used = true }
    }

    mutating func chord() { if held { used = true } }

    mutating func up(_ device: UInt64, now: UInt64) -> Bool {
        guard devices.remove(device) != nil, !held else { return false }
        return !used && now >= since && now - since <= 300_000_000
    }
}
