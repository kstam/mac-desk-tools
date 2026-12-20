import Foundation
import IOKit.hid
import SystemConfiguration

// Main run loop only. No input reports, event injection or keyboard seizure.
final class Keyboard {
    private var shortcut: Shortcut
    let owner: uid_t
    let matched: (Shortcut.Match, UInt64) -> Void
    let manager = IOHIDManagerCreate(kCFAllocatorDefault, 0)
    var states: [ObjectIdentifier: Shortcut.State] = [:]

    init(_ shortcut: Shortcut, owner: uid_t, matched: @escaping (Shortcut.Match, UInt64) -> Void) {
        self.shortcut = shortcut
        self.owner = owner
        self.matched = matched
    }

    func start() -> IOReturn {
        let match: [String: Any] = [kIOHIDVendorIDKey: 1452, kIOHIDProductIDKey: 615,
            kIOHIDTransportKey: "USB", kIOHIDPrimaryUsagePageKey: 1, kIOHIDPrimaryUsageKey: 6]
        IOHIDManagerSetDeviceMatching(manager, match as CFDictionary)
        applyFilters()
        let context = Unmanaged.passUnretained(self).toOpaque()
        IOHIDManagerRegisterDeviceMatchingCallback(manager, { ptr, result, _, device in
            guard result == kIOReturnSuccess, let ptr else { return }
            let keyboard = Unmanaged<Keyboard>.fromOpaque(ptr).takeUnretainedValue()
            keyboard.states[ObjectIdentifier(device)] = Shortcut.State()
        }, context)
        IOHIDManagerRegisterDeviceRemovalCallback(manager, { ptr, _, _, device in
            guard let ptr else { return }
            let keyboard = Unmanaged<Keyboard>.fromOpaque(ptr).takeUnretainedValue()
            keyboard.states.removeValue(forKey: ObjectIdentifier(device))
        }, context)
        IOHIDManagerRegisterInputValueCallback(manager, { ptr, result, _, value in
            guard result == kIOReturnSuccess, let ptr else { return }
            Unmanaged<Keyboard>.fromOpaque(ptr).takeUnretainedValue().handle(value)
        }, context)
        IOHIDManagerScheduleWithRunLoop(manager, CFRunLoopGetMain(), CFRunLoopMode.defaultMode.rawValue)
        return IOHIDManagerOpen(manager, 0)
    }

    private func applyFilters() {
        let filters = shortcut.usages.map {
            [kIOHIDElementUsagePageKey: UInt32(7), kIOHIDElementUsageKey: $0]
        }
        IOHIDManagerSetInputValueMatchingMultiple(manager, filters as CFArray)
    }

    func selectHyper(_ usage: UInt32) {
        let old = shortcut.usages
        shortcut.selectHyper(usage)
        for id in states.keys { states[id]?.resetHyper() }
        if old != shortcut.usages { applyFilters() }
    }

    private func handle(_ value: IOHIDValue) {
        let element = IOHIDValueGetElement(value)
        guard IOHIDElementGetUsagePage(element) == 7 else { return }
        let device = ObjectIdentifier(IOHIDElementGetDevice(element))
        guard let match = states[device]?.update(shortcut, IOHIDElementGetUsage(element),
                                                 down: IOHIDValueGetIntegerValue(value) != 0) else { return }
        var uid: uid_t = 0
        guard SCDynamicStoreCopyConsoleUser(nil, &uid, nil) != nil, uid == owner else { return }
        matched(match, IOHIDValueGetTimeStamp(value))
    }

    func stop() {
        IOHIDManagerUnscheduleFromRunLoop(manager, CFRunLoopGetMain(), CFRunLoopMode.defaultMode.rawValue)
        IOHIDManagerClose(manager, 0)
        states.removeAll()
    }
}
