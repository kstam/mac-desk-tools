// The USB device stays present while the KVM moves the display and keyboard.
struct Connection {
    static let dockName = "Dell Pro Dock WD25"
    let docks: Int
    let ac: Bool

    init(usbNames: [String], ac: Bool) {
        docks = usbNames.filter { $0 == Self.dockName }.count
        self.ac = ac
    }

    var eligible: Bool { docks == 1 && ac }

    // Moving KVM peripherals can invalidate an in-progress USB enumeration.
    // Retry only an unreadable snapshot, never a confirmed detach.
    static func sample(_ read: () -> Connection?) -> Connection? {
        read() ?? read()
    }
}

enum SleepError: Error {
    case unreadableSetting, invalidMarker, writeFailed, readbackFailed, alreadyRunning
}

protocol SleepControl {
    func ownsOverride() throws -> Bool
    func claim() throws
    func clear() throws
    func disabled() throws -> Bool
    func setDisabled(_ value: Bool) throws
}

enum Protection: String {
    case idle, protected, external
}

// Only a transition from 0 to 1 can create a claim. A claim is also the
// recovery record for an interrupted write, including a lost acknowledgement.
func reconcile(_ control: SleepControl, connection: Connection?) throws -> Protection {
    let owned = try control.ownsOverride()
    let wanted = connection?.eligible == true
    if !owned && !wanted { return .idle }

    let disabled = try control.disabled()
    if !owned {
        if disabled { return .external }
        try control.claim()
    }
    if disabled != wanted {
        try control.setDisabled(wanted)
        guard try control.disabled() == wanted else { throw SleepError.readbackFailed }
    }
    if wanted { return .protected }
    try control.clear()
    return .idle
}
