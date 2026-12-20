import Carbon.HIToolbox
import CoreGraphics
import IOKit.hidsystem

private struct Modifier {
    let code: CGKeyCode
    let flag: CGEventFlags
    let left: CGEventFlags
    let sides: CGEventFlags

    init(_ code: Int, _ flag: CGEventFlags, _ left: Int32, _ right: Int32) {
        self.code = CGKeyCode(code)
        self.flag = flag
        self.left = CGEventFlags(rawValue: UInt64(left))
        sides = CGEventFlags(rawValue: UInt64(left | right))
    }

    static let all = [
        Modifier(kVK_Control, .maskControl, NX_DEVICELCTLKEYMASK, NX_DEVICERCTLKEYMASK),
        Modifier(kVK_Option, .maskAlternate, NX_DEVICELALTKEYMASK, NX_DEVICERALTKEYMASK),
        Modifier(kVK_Shift, .maskShift, NX_DEVICELSHIFTKEYMASK, NX_DEVICERSHIFTKEYMASK),
        Modifier(kVK_Command, .maskCommand, NX_DEVICELCMDKEYMASK, NX_DEVICERCMDKEYMASK)
    ]

    func change(down: Bool, flags: CGEventFlags, timestamp: CGEventTimestamp) -> CGEvent? {
        guard let event = CGEvent(keyboardEventSource: nil, virtualKey: code, keyDown: down) else { return nil }
        event.type = .flagsChanged
        event.flags = flags
        event.timestamp = timestamp
        return event
    }
}

extension HyperKey {
    private func chordBase(_ flags: CGEventFlags, capsHeld: Bool, capsLocked: Bool) -> CGEventFlags? {
        if self != .caps { return flags.rawValue & side != 0 ? flags : nil }
        guard capsHeld else { return nil }
        // Quartz can deliver the native latch before the HID correction.
        // Preserve the lock state from before the press on the chord itself.
        return capsLocked ? flags.union(.maskAlphaShift) : flags.subtracting(.maskAlphaShift)
    }

    // Some recorders track flagsChanged, others read the device-specific
    // bits on the key itself. Keep both representations consistent.
    func apply(to flags: CGEventFlags, capsHeld: Bool, capsLocked: Bool) -> CGEventFlags {
        guard let base = chordBase(flags, capsHeld: capsHeld, capsLocked: capsLocked) else { return flags }
        return Self.chordFlags(base)
    }

    private static func chordFlags(_ base: CGEventFlags) -> CGEventFlags {
        var result = base.union(Self.flags)
        for modifier in Modifier.all where base.intersection(modifier.sides).isEmpty {
            result.formUnion(modifier.left)
        }
        return result
    }

    // True means the original has already been forwarded via the tap proxy.
    // Balance every synthetic press within this callback so a disconnect,
    // lock or disabled tap cannot strand a modifier. Never replay the letter.
    func forwardChord(_ event: CGEvent, capsHeld: Bool, capsLocked: Bool, post: (CGEvent) -> Void) -> Bool {
        guard event.type == .keyDown || event.type == .keyUp,
              let base = chordBase(event.flags, capsHeld: capsHeld, capsLocked: capsLocked) else { return false }
        event.flags = Self.chordFlags(base)
        guard event.type == .keyDown, event.getIntegerValueField(.keyboardEventAutorepeat) == 0 else { return false }

        var flags = base
        var changes: [(down: CGEvent, up: CGEvent)] = []
        for modifier in Modifier.all where base.intersection(modifier.sides).isEmpty && !base.contains(modifier.flag) {
            let previous = flags
            flags.formUnion([modifier.flag, modifier.left])
            guard let down = modifier.change(down: true, flags: flags, timestamp: event.timestamp),
                  let up = modifier.change(down: false, flags: previous, timestamp: event.timestamp) else { return false }
            changes.append((down, up))
        }
        guard !changes.isEmpty else { return false }
        for change in changes { post(change.down) }
        post(event)
        for change in changes.reversed() { post(change.up) }
        return true
    }
}
