import Foundation
import Carbon.HIToolbox
import IOKit.hid
import IOKit.hidsystem

// No keyboard is seized and no UserKeyMapping table is changed. Only observe
// the physical Caps Lock element and correct the native latch after each use.
final class CapsLock {
    private let manager = IOHIDManagerCreate(kCFAllocatorDefault, 0)
    private var system: io_connect_t = 0
    private(set) var state = CapsState()
    private let selector = Int32(kIOHIDCapsLockState)
    let active: () -> Bool
    let failed: () -> Void

    init(active: @escaping () -> Bool, failed: @escaping () -> Void) {
        self.active = active
        self.failed = failed
    }

    var hasAccess: Bool { EventAccess().granted(.input) }

    func start() throws {
        guard hasAccess else { throw Failure("Allow Input Monitoring for ChordRunnerHyperKey, then retry.") }
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOHIDSystem"))
        guard service != 0 else { throw Failure("Cannot locate the keyboard system.") }
        defer { IOObjectRelease(service) }
        guard IOServiceOpen(service, mach_task_self_, UInt32(kIOHIDParamConnectType), &system) == KERN_SUCCESS,
              let initial = readLock() else {
            throw Failure("Cannot access the Caps Lock state.")
        }
        state = CapsState(locked: initial)
        let keyboards = [kIOHIDDeviceUsagePageKey: 1, kIOHIDDeviceUsageKey: 6]
        IOHIDManagerSetDeviceMatching(manager, keyboards as CFDictionary)
        let caps = [kIOHIDElementUsagePageKey: 7, kIOHIDElementUsageKey: 0x39]
        IOHIDManagerSetInputValueMatching(manager, caps as CFDictionary)
        let context = Unmanaged.passUnretained(self).toOpaque()
        IOHIDManagerRegisterInputValueCallback(manager, { ptr, result, _, value in
            guard let ptr, result == kIOReturnSuccess else { return }
            let element = IOHIDValueGetElement(value)
            guard IOHIDElementGetUsagePage(element) == 7, IOHIDElementGetUsage(element) == 0x39 else { return }
            let device = IOHIDElementGetDevice(element)
            let object = Unmanaged<CapsLock>.fromOpaque(ptr).takeUnretainedValue()
            object.edge(device, down: IOHIDValueGetIntegerValue(value) != 0)
        }, context)
        IOHIDManagerRegisterDeviceRemovalCallback(manager, { ptr, _, _, device in
            guard let ptr else { return }
            Unmanaged<CapsLock>.fromOpaque(ptr).takeUnretainedValue().edge(device, down: false, removed: true)
        }, context)
        IOHIDManagerScheduleWithRunLoop(manager, CFRunLoopGetMain(), CFRunLoopMode.commonModes.rawValue)
        guard IOHIDManagerOpen(manager, 0) == kIOReturnSuccess else {
            throw Failure("Allow Input Monitoring for ChordRunnerHyperKey, then retry.")
        }
    }

    func chord() { state.press.chord() }
    func flagsChanged(_ code: Int64) { state.flagsChanged(code) }

    private func readLock() -> Bool? {
        var actual = false
        guard IOHIDGetModifierLockState(system, selector, &actual) == KERN_SUCCESS else { return nil }
        return actual
    }

    private func clearLock() -> Bool {
        IOHIDSetModifierLockState(system, selector, false) == KERN_SUCCESS
    }

    private func edge(_ device: IOHIDDevice, down: Bool, removed: Bool = false) {
        guard active() else { state.press = CapsPress(); return }
        let id = UInt64(UInt(bitPattern: ObjectIdentifier(device)))
        let now = DispatchTime.now().uptimeNanoseconds
        if down { state.press.down(id, now: now); return }
        if !state.release(id, now: now, removed: removed, read: readLock, clear: clearLock) {
            failed()
        }
    }

    func reset() {
        guard let actual = readLock() else { failed(); return }
        state = CapsState(locked: actual)
    }

    deinit {
        IOHIDManagerUnscheduleFromRunLoop(manager, CFRunLoopGetMain(), CFRunLoopMode.commonModes.rawValue)
        IOHIDManagerClose(manager, 0)
        if system != 0 { IOServiceClose(system) }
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

// Only a physical release can request a correction. Quartz can deliver
// delayed Caps Lock changes, including notifications from our own writes.
struct CapsState {
    var locked = false
    var press = CapsPress()

    mutating func flagsChanged(_ code: Int64) {
        switch Int(code) {
        case kVK_Command, kVK_RightCommand, kVK_Control, kVK_RightControl,
             kVK_Shift, kVK_RightShift, kVK_Option, kVK_RightOption, kVK_Function:
            press.chord()
        default: break
        }
    }

    mutating func release(_ device: UInt64, now: UInt64, removed: Bool,
                          read: () -> Bool?, clear: () -> Bool) -> Bool {
        guard press.held else { return true }
        let tap = press.up(device, now: now) && !removed
        guard !press.held else { return true }
        guard let actual = read() else { return false }

        // Let macOS handle solo taps, including its short-press delay.
        // Only undo a new latch from a hold, chord or device removal.
        // Never re-enable Caps Lock from a cached state.
        if actual && !locked && !tap {
            guard clear(), read() == false else { return false }
            locked = false
        } else {
            locked = actual
        }
        return true
    }
}
