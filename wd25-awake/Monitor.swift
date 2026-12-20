import Foundation
import IOKit
import IOKit.ps

func connection() -> Connection? {
    guard let snapshot = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
          let source = IOPSGetProvidingPowerSourceType(snapshot)?.takeUnretainedValue() else { return nil }
    var iterator: io_iterator_t = 0
    guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("IOUSBHostDevice"),
                                       &iterator) == KERN_SUCCESS else { return nil }
    defer { IOObjectRelease(iterator) }
    var names: [String] = []
    while case let device = IOIteratorNext(iterator), device != 0 {
        defer { IOObjectRelease(device) }
        var name = [CChar](repeating: 0, count: 128)
        guard IORegistryEntryGetName(device, &name) == KERN_SUCCESS else { return nil }
        names.append(String(cString: name))
    }
    guard IOIteratorIsValid(iterator) != 0 else { return nil }
    return Connection(usbNames: names, ac: source as String == kIOPMACPowerKey)
}

// Consume both matching iterators to arm notifications. Every event takes
// a fresh snapshot, so batched events and a missed detach converge identically.
private func drain(_ iterator: io_iterator_t) {
    while case let item = IOIteratorNext(iterator), item != 0 { IOObjectRelease(item) }
}

final class Monitor {
    let port = IONotificationPortCreate(kIOMainPortDefault)
    var iterators: [io_iterator_t] = []
    var previous = ""

    func update() {
        let state: String
        do {
            let current = Connection.sample(connection)
            let result = try reconcile(SystemControl(), connection: current)
            state = current == nil ? "Cannot read dock or power status. Protection off." : result.rawValue
        } catch {
            state = "Reconciliation failed: \(error)"
        }
        if state != previous {
            NSLog("WD25 Awake: %@", state)
            previous = state
        }
    }

    func start() {
        let context = Unmanaged.passUnretained(self).toOpaque()
        if let port {
            IONotificationPortSetDispatchQueue(port, .main)
            for event in [kIOFirstMatchNotification, kIOTerminatedNotification] {
                var iterator: io_iterator_t = 0
                let result = IOServiceAddMatchingNotification(port, event, IOServiceMatching("IOUSBHostDevice"),
                    { context, iterator in
                        drain(iterator)
                        Unmanaged<Monitor>.fromOpaque(context!).takeUnretainedValue().update()
                    }, context, &iterator)
                if result == KERN_SUCCESS {
                    iterators.append(iterator)
                    drain(iterator)
                }
            }
        }
        let source = IOPSNotificationCreateRunLoopSource({ context in
            Unmanaged<Monitor>.fromOpaque(context!).takeUnretainedValue().update()
        }, context)?.takeRetainedValue()
        if let source { CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes) }
        if source == nil || iterators.count != 2 {
            NSLog("WD25 Awake: notification registration incomplete, using periodic checks")
        }
        // Also recover from missed events, power transitions and failed restores.
        Timer.scheduledTimer(withTimeInterval: 10, repeats: true) { [self] _ in update() }.tolerance = 1
        update()
    }
}
