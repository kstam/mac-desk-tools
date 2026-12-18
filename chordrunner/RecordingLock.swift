import Foundation

// The editor holds an exclusive lock while recording. The agent holds a
// shared lock through Process.run(), so the two cannot overlap. A match
// delivered late over XPC must also postdate the end of recording.
enum RecordingLock {
    static let file = Settings.folder.appendingPathComponent("recording.lock")

    // HID timestamps and mach_absolute_time() share a clock that resets at boot.
    private static let boot: String? = {
        var bytes = [CChar](repeating: 0, count: 37)
        var size = bytes.count
        guard sysctlbyname("kern.bootsessionuuid", &bytes, &size, nil, 0) == 0 else { return nil }
        return String(cString: bytes)
    }()

    private static func acquire(_ url: URL, _ mode: Int32) throws -> FileHandle? {
        let fd = open(url.path, O_RDWR | O_CREAT | O_CLOEXEC | O_NOFOLLOW | O_NONBLOCK, 0o600)
        guard fd >= 0 else { throw Failure("Cannot open recording lock") }
        let handle = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
        var info = stat()
        guard fstat(fd, &info) == 0, info.st_mode & S_IFMT == S_IFREG,
              info.st_uid == getuid(), info.st_nlink == 1, boot != nil else {
            throw Failure("Invalid recording lock or unavailable boot identifier")
        }
        if flock(fd, mode | LOCK_NB) == 0 { return handle }
        if errno == EWOULDBLOCK { return nil }
        throw Failure("Cannot acquire recording lock")
    }

    static func begin(at url: URL = file) throws -> FileHandle {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(),
            withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        guard let handle = try acquire(url, LOCK_EX) else { throw Failure("Shortcut busy. Try again.") }
        return handle
    }

    static func finish(_ handle: FileHandle) throws {
        defer { try? handle.close() }
        guard let boot else { throw Failure("Unavailable boot identifier") }
        let stamp = Data("\(boot) \(mach_absolute_time())".utf8)
        try handle.write(contentsOf: stamp)
        try handle.truncate(atOffset: UInt64(stamp.count))
    }

    static func permit(_ timestamp: UInt64, at url: URL = file) throws -> FileHandle? {
        guard let handle = try acquire(url, LOCK_SH) else { return nil }
        guard let data = try handle.read(upToCount: 128), !data.isEmpty else { return handle }
        let fields = String(decoding: data, as: UTF8.self).split(separator: " ")
        guard fields.count == 2, let end = UInt64(fields[1]), let boot else {
            throw Failure("Cannot read recording lock")
        }
        return fields[0] == boot && timestamp <= end ? nil : handle
    }
}
