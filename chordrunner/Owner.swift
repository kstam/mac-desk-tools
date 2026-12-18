import Foundation

// The installer creates this record outside the signed app, in a root-only
// writable directory. Never infer ownership from the first XPC connection.
enum Owner {
    static let path = "/private/var/db/local.chordrunner.owner"

    static func read(_ file: String = path) -> uid_t? {
        guard let text = protectedText(file) else { return nil }
        return parse(text)
    }

    static func protectedText(_ file: String) -> String? {
        let fd = open(file, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
        guard fd >= 0 else { return nil }
        defer { close(fd) }
        var info = stat()
        guard fstat(fd, &info) == 0, info.st_mode & S_IFMT == S_IFREG,
              info.st_uid == 0, info.st_mode & 0o022 == 0, info.st_nlink == 1,
              (4...256).contains(info.st_size) else { return nil }
        var bytes = [UInt8](repeating: 0, count: Int(info.st_size))
        guard Darwin.read(fd, &bytes, bytes.count) == info.st_size else { return nil }
        return String(bytes: bytes, encoding: .utf8)
    }

    static func parse(_ text: String) -> uid_t? {
        guard text.hasSuffix("\n"), let uid = uid_t(text.dropLast()),
              uid >= 501, uid != uid_t.max, text == "\(uid)\n" else { return nil }
        return uid
    }
}
