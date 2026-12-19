import IOKit

// These messages cross the agent's status file and the bundled CLI. Keep the
// actual device error distinct from the helper's user-session privacy check.
enum KeyboardStatus {
    static let denied = "Keyboard access denied"
    static let unavailable = "Keyboard unavailable"

    static func failure(_ result: IOReturn) -> String {
        let code = "0x" + String(UInt32(bitPattern: result), radix: 16)
        switch result {
        case kIOReturnNotPermitted, kIOReturnNotPrivileged:
            return "\(denied) (\(code)). Check Input Monitoring for ChordRunnerHelper. If access is restricted or already enabled, contact your administrator."
        case kIOReturnExclusiveAccess:
            return "\(unavailable) (\(code)). Close other apps with exclusive keyboard access, then try again."
        default:
            return "\(unavailable) (\(code)). Check the USB keyboard connection and try again."
        }
    }

    static func isFailure(_ text: String) -> Bool {
        text.hasPrefix(denied) || text.hasPrefix(unavailable)
    }
}
