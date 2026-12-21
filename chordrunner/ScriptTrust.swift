import CryptoKit
import Darwin
import Foundation

enum ScriptTrust {
    private static let invalid = Failure("Expected an absolute path to an executable regular file.")
    private static let unsafe = Failure("The script, links and parent folders must be owned by you or root, with no group, other or ACL write access.")
    private static let unsupported = Failure("For locked use, choose a macOS system tool or a UTF-8 script up to 64 KiB starting with #!/bin/sh, #!/bin/bash or #!/bin/zsh without options.")
    private static let scriptLimit = 64 * 1024
    private static let slash = UInt8(ascii: "/")

    static func validate(_ path: String) throws {
        _ = try executable(path)
    }

    static func fingerprint(_ path: String) throws -> String {
        try snapshot(path).fingerprint
    }

    static func review(_ path: String) throws -> (fingerprint: String, preview: String?, systemPath: String?) {
        let result = try snapshot(path)
        let preview = result.launch.script.map { String(decoding: $0, as: UTF8.self) }
        return (result.fingerprint, preview, preview == nil ? result.launch.executable : nil)
    }

    static func prepare(_ path: String, approved: String?) throws -> ScriptLaunch {
        guard let approved else {
            return ScriptLaunch(executable: try executable(path).resolved, script: nil)
        }
        let result = try snapshot(path)
        guard result.fingerprint == approved else {
            throw Failure("Script has changed. Review and approve it again to run while locked.")
        }
        return result.launch
    }

    private struct Executable {
        let file: FileHandle
        let resolved: String
        let size: off_t
        let systemTool: Bool
    }

    private static func snapshot(_ path: String) throws -> (fingerprint: String, launch: ScriptLaunch) {
        let source = try executable(path)
        guard source.systemTool || source.size <= scriptLimit else { throw unsupported }
        var hash = SHA256()
        // Paths cannot contain NUL. Bind both spellings so neither a config edit
        // nor a symlink redirect inherits approval, even for identical content.
        hash.update(data: Data("\(path)\0\(source.resolved)\0".utf8))
        var script = Data()
        var total = 0
        while let chunk = try source.file.read(upToCount: scriptLimit), !chunk.isEmpty {
            total += chunk.count
            guard total <= source.size else { throw Failure("Script changed during review.") }
            hash.update(data: chunk)
            if !source.systemTool { script.append(chunk) }
        }
        guard total == source.size else { throw Failure("Script changed during review.") }
        let pin = hash.finalize().map { String(format: "%02x", $0) }.joined()
        if source.systemTool {
            return (pin, ScriptLaunch(executable: source.resolved, script: nil))
        }

        guard !script.contains(0), let text = String(data: script, encoding: .utf8),
              text.hasPrefix("#!") else { throw unsupported }
        let line = text.dropFirst(2).prefix { $0 != "\n" }
        let shell = line.trimmingCharacters(in: CharacterSet(charactersIn: " \t"))
        guard ["/bin/sh", "/bin/bash", "/bin/zsh"].contains(shell),
              try executable("/bin/sh").systemTool, try executable(shell).systemTool else { throw unsupported }
        return (pin, ScriptLaunch(executable: shell, script: script))
    }

    // Traverse from a checked directory descriptor. Resolving the whole path
    // up front would hide writable parents of a link pointing somewhere safe.
    private static func executable(_ path: String) throws -> Executable {
        guard path.utf8.first == slash, !path.utf8.contains(0), path.utf8.count < MAXPATHLEN else { throw invalid }
        let root = try openComponent(AT_FDCWD, "/").file
        var parent = root
        var pending = components(path)
        var links = 0
        while let name = pending.popLast() {
            let (file, info, mount) = try openComponent(parent.fileDescriptor, name)
            switch info.st_mode & S_IFMT {
            case S_IFDIR:
                parent = file
            case S_IFLNK:
                links += 1
                var bytes = [UInt8](repeating: 0, count: Int(MAXPATHLEN))
                let n = readlinkat(parent.fileDescriptor, name, &bytes, bytes.count)
                guard links <= 32, n > 0, n < bytes.count,
                      let target = String(bytes: bytes.prefix(n), encoding: .utf8) else { throw invalid }
                if target.utf8.first == slash { parent = root }
                pending += components(target)
            case S_IFREG:
                guard pending.isEmpty, info.st_mode & (S_ISUID | S_ISGID) == 0,
                      faccessat(parent.fileDescriptor, name, X_OK, 0) == 0 else { throw invalid }
                var buffer = [CChar](repeating: 0, count: Int(MAXPATHLEN))
                guard fcntl(file.fileDescriptor, F_GETPATH, &buffer) == 0,
                      let resolved = String(validatingUTF8: buffer),
                      mount & UInt32(MNT_NOEXEC) == 0 else {
                    throw invalid
                }
                let directory = (resolved as NSString).deletingLastPathComponent
                let flags = UInt32(MNT_ROOTFS | MNT_RDONLY)
                let system = info.st_uid == 0 && mount & flags == flags &&
                    (directory == "/bin" || directory == "/usr/bin")
                return Executable(file: file, resolved: resolved, size: info.st_size, systemTool: system)
            default:
                throw invalid
            }
        }
        throw invalid
    }

    private static func components(_ path: String) -> [String] {
        var names = path.utf8.split(separator: slash).reversed().map { String(decoding: $0, as: UTF8.self) }
        if path.utf8.last == slash { names.insert(".", at: 0) }
        return names
    }

    static func trustedOwner(_ owner: uid_t, mountFlags: UInt32) -> Bool {
        mountFlags & UInt32(MNT_IGNORE_OWNERSHIP) == 0 && (owner == getuid() || owner == 0)
    }

    private static func openComponent(_ parent: Int32, _ name: String) throws -> (file: FileHandle, info: stat, mount: UInt32) {
        var entry = stat()
        guard fstatat(parent, name, &entry, AT_SYMLINK_NOFOLLOW) == 0,
              [S_IFDIR, S_IFREG, S_IFLNK].contains(entry.st_mode & S_IFMT) else { throw invalid }
        let fd = openat(parent, name, O_SYMLINK | O_CLOEXEC | O_NONBLOCK | O_NOCTTY)
        guard fd >= 0 else { throw invalid }
        let file = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
        var info = stat(), fs = statfs()
        guard fstat(fd, &info) == 0, info.st_dev == entry.st_dev, info.st_ino == entry.st_ino,
              info.st_nlink > 0, fstatfs(fd, &fs) == 0, trustedOwner(info.st_uid, mountFlags: fs.f_flags),
              info.st_mode & 0o022 == 0, safeACL(fd) else { throw unsafe }
        return (file, info, fs.f_flags)
    }

    // Darwin reports ENOENT when there is no extended ACL. Allow deny entries
    // (including the default home directory's deny-delete) and read-only grants.
    private static func safeACL(_ fd: Int32) -> Bool {
        guard let acl = acl_get_fd(fd) else { return errno == ENOENT }
        defer { acl_free(UnsafeMutableRawPointer(acl)) }
        var entry: acl_entry_t?
        var key = ACL_FIRST_ENTRY
        while acl_get_entry(acl, key.rawValue, &entry) == 0 {
            key = ACL_NEXT_ENTRY
            var tag = ACL_UNDEFINED_TAG
            guard acl_get_tag_type(entry, &tag) == 0 else { return false }
            if tag == ACL_EXTENDED_DENY { continue }
            var permissions: acl_permset_t?
            guard tag == ACL_EXTENDED_ALLOW, acl_get_permset(entry, &permissions) == 0 else { return false }
            for permission in [ACL_WRITE_DATA, ACL_APPEND_DATA, ACL_DELETE, ACL_DELETE_CHILD,
                               ACL_WRITE_ATTRIBUTES, ACL_WRITE_EXTATTRIBUTES, ACL_WRITE_SECURITY, ACL_CHANGE_OWNER] {
                guard acl_get_perm_np(permissions, permission) == 0 else { return false }
            }
        }
        return errno == EINVAL // end of Darwin ACL
    }
}

struct ScriptLaunch {
    fileprivate let executable: String
    fileprivate let script: Data?

    func start(_ process: Process) throws {
        guard let script else {
            process.executableURL = URL(fileURLWithPath: executable)
            try process.run()
            return
        }
        // Fill an anonymous pipe before launch. Refuse a short write instead of
        // blocking the agent or letting the child see a partial script.
        let pipe = Pipe()
        let writer = pipe.fileHandleForWriting
        let fd = writer.fileDescriptor
        guard fcntl(fd, F_SETFL, O_NONBLOCK) == 0,
              script.withUnsafeBytes({ write(fd, $0.baseAddress, $0.count) }) == script.count else {
            throw Failure("Could not prepare the approved script.")
        }
        try writer.close()
        // Process passes only the standard descriptors. Move the read end to
        // fd 3 and restore null stdin. Neither path nor script enters shell code.
        process.standardInput = pipe.fileHandleForReading
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        process.arguments = ["-c", #"exec "$1" /dev/fd/3 3<&0 </dev/null"#, "ChordRunner", executable]
        try process.run()
    }
}
