import Foundation
import IOKit

private func systemError() -> Error {
    POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
}

// The containing directory must be root-owned and inaccessible for user writes.
// A zero-byte file is the entire record. There is no partially written payload.
struct Marker {
    let path: String
    let owner: uid_t

    func exists() throws -> Bool {
        var info = stat()
        if lstat(path, &info) != 0 {
            if errno == ENOENT { return false }
            throw systemError()
        }
        guard info.st_mode & S_IFMT == S_IFREG, info.st_uid == owner,
              info.st_nlink == 1, info.st_size == 0, info.st_mode & 0o077 == 0 else {
            throw SleepError.invalidMarker
        }
        return true
    }

    func create() throws {
        let fd = open(path, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC, 0o600)
        guard fd >= 0 else { throw systemError() }
        defer { close(fd) }
        guard fsync(fd) == 0 else {
            let error = systemError()
            unlink(path)
            throw error
        }
    }

    func remove() throws {
        guard try exists() else { return }
        if unlink(path) != 0 { throw systemError() }
    }
}

struct SystemControl: SleepControl {
    static let marker = Marker(path: "/private/var/db/local.wd25.awake.owned", owner: 0)
    func ownsOverride() throws -> Bool { try Self.marker.exists() }
    func claim() throws { try Self.marker.create() }
    func clear() throws { try Self.marker.remove() }

    func disabled() throws -> Bool {
        let root = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOPMrootDomain"))
        guard root != 0 else { throw SleepError.unreadableSetting }
        defer { IOObjectRelease(root) }
        guard let value = IORegistryEntryCreateCFProperty(root, "SleepDisabled" as CFString,
                                                         kCFAllocatorDefault, 0)?.takeRetainedValue() as? Bool
        else { throw SleepError.unreadableSetting }
        return value
    }

    func setDisabled(_ value: Bool) throws {
        try Self.runPMSet(value, executable: URL(fileURLWithPath: "/usr/bin/pmset"))
    }

    static func runPMSet(_ value: Bool, executable: URL, timeout: TimeInterval = 5) throws {
        let task = Process()
        task.executableURL = executable
        task.arguments = ["-a", "disablesleep", value ? "1" : "0"]
        task.environment = [:]
        task.standardInput = FileHandle.nullDevice
        let done = DispatchSemaphore(value: 0)
        task.terminationHandler = { _ in done.signal() }
        try task.run()
        if done.wait(timeout: .now() + timeout) == .timedOut {
            if task.isRunning { kill(task.processIdentifier, SIGKILL) }
            done.wait()
            throw SleepError.writeFailed
        }
        guard task.terminationReason == .exit, task.terminationStatus == 0 else {
            throw SleepError.writeFailed
        }
    }
}
