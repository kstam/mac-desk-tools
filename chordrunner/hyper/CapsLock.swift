import Foundation
import IOKit.hid
import IOKit.hidsystem

// No keyboard is seized and no UserKeyMapping table is changed. Only observe
// the physical Caps Lock element and correct the native latch after each use.
final class CapsLock {
    private let manager = IOHIDManagerCreate(kCFAllocatorDefault, 0)
    private var system: io_connect_t = 0
    private(set) var locked = false
    private let selector = Int32(kIOHIDCapsLockState)
    private(set) var press = CapsPress()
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
              IOHIDGetModifierLockState(system, selector, &locked) == KERN_SUCCESS else {
            throw Failure("Cannot access the Caps Lock state.")
        }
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

    func chord() { press.chord() }

    private func edge(_ device: IOHIDDevice, down: Bool, removed: Bool = false) {
        guard active() else { press = CapsPress(); return }
        let id = UInt64(UInt(bitPattern: ObjectIdentifier(device)))
        let now = DispatchTime.now().uptimeNanoseconds
        if down { press.down(id, now: now); return }
        guard press.held else { return }
        let tap = press.up(id, now: now)
        guard !press.held else { return }
        if tap && !removed { locked.toggle() }
        syncLock()
    }

    func reset() {
        press = CapsPress()
        _ = IOHIDGetModifierLockState(system, selector, &locked)
    }

    func syncLock() {
        var actual = false
        guard IOHIDGetModifierLockState(system, selector, &actual) == KERN_SUCCESS,
              actual == locked || IOHIDSetModifierLockState(system, selector, locked) == KERN_SUCCESS
        else { failed(); return }
    }

    deinit {
        IOHIDManagerUnscheduleFromRunLoop(manager, CFRunLoopGetMain(), CFRunLoopMode.commonModes.rawValue)
        IOHIDManagerClose(manager, 0)
        if system != 0 { IOServiceClose(system) }
    }
}
