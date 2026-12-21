import Darwin
import Foundation

@main
enum ScriptTrustTests {
    static let files = FileManager.default
    static let folder = files.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    static let script = folder.appendingPathComponent("a script; exit 9")

    static func rejected<T>(_ operation: @autoclosure () throws -> T, line: UInt = #line) {
        do {
            _ = try operation()
            preconditionFailure("Unsafe script accepted at line \(line)")
        } catch is Failure {} catch { preconditionFailure("Unexpected error at line \(line): \(error)") }
    }

    static func write(_ text: String, to target: URL = script) throws {
        try Data(text.utf8).write(to: target, options: .atomic)
        precondition(chmod(target.path, 0o700) == 0)
    }

    static func run(_ launch: ScriptLaunch, exit: Int32) throws {
        let process = Process()
        process.environment = ["HOME": folder.path, "ZDOTDIR": folder.path, "PATH": "/usr/bin:/bin"]
        process.currentDirectoryURL = folder
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        let finished = DispatchSemaphore(value: 0)
        process.terminationHandler = { _ in finished.signal() }
        try launch.start(process)
        precondition(finished.wait(timeout: .now() + 5) == .success)
        precondition(process.terminationReason == .exit && process.terminationStatus == exit)
    }

    static func setACL(_ acl: String?, on url: URL) throws {
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/bin/chmod")
        task.arguments = acl.map { ["+a", $0, url.path] } ?? ["-N", url.path]
        try task.run()
        task.waitUntilExit()
        precondition(task.terminationStatus == 0)
    }

    static func main() throws {
        precondition(!ScriptTrust.trustedOwner(getuid(), mountFlags: UInt32(MNT_IGNORE_OWNERSHIP)))
        precondition(!ScriptTrust.trustedOwner(0, mountFlags: UInt32(MNT_IGNORE_OWNERSHIP | MNT_RDONLY)))
        precondition(!ScriptTrust.trustedOwner(.max, mountFlags: 0))
        try files.createDirectory(at: folder, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        defer { try? files.removeItem(at: folder) }
        let path = script.path
        let original = """
        #!/bin/zsh
        [[ $# == 0 && $0 == /dev/fd/3 ]] || exit 11
        if read line; then
            exit 12
        fi
        [[ $(/usr/bin/id -u) == \(getuid()) ]] || exit 13
        exit 0

        """
        let other = "#!/bin/sh\nexit 7\n"
        try write(original)
        let review = try ScriptTrust.review(path)
        precondition(review.preview == original && review.systemPath == nil)
        let pin = review.fingerprint
        precondition(pin.utf8.count == 64 && pin.allSatisfy { $0.isHexDigit && !$0.isUppercase })
        precondition((try? ScriptTrust.fingerprint(path)) == pin)
        rejected(try ScriptTrust.prepare(path, approved: ""))
        rejected(try ScriptTrust.prepare(path, approved: String(repeating: "0", count: 64)))

        // A rename and an in-place rewrite after checking cannot change the
        // script fed to the interpreter. Future launches need fresh approval.
        let approved = try ScriptTrust.prepare(path, approved: pin)
        try write(other)
        rejected(try ScriptTrust.prepare(path, approved: pin))
        try run(approved, exit: 0)
        try run(ScriptTrust.prepare(path, approved: nil), exit: 7)
        let next = try ScriptTrust.prepare(path, approved: ScriptTrust.fingerprint(path))
        try Data(original.utf8).write(to: script)
        try run(next, exit: 7)

        let tool = try ScriptTrust.review("/usr/bin/true")
        precondition(tool.systemPath == "/usr/bin/true" && tool.preview == nil)
        try run(ScriptTrust.prepare("/usr/bin/true", approved: tool.fingerprint), exit: 0)
        let binary = folder.appendingPathComponent("local-tool")
        try files.copyItem(at: URL(fileURLWithPath: "/usr/bin/true"), to: binary)
        try run(ScriptTrust.prepare(binary.path, approved: nil), exit: 0)
        rejected(try ScriptTrust.review(binary.path))

        let fifo = folder.appendingPathComponent("fifo").path
        precondition(mkfifo(fifo, 0o700) == 0)
        for bad in ["", "relative", path + "\0", path + "/", folder.path, fifo,
                    "/tmp/../../usr/bin/true", "/private/tmp/../../usr/bin/true"] {
            rejected(try ScriptTrust.validate(bad))
        }
        for mode: mode_t in [0o600, 0o720, 0o702, 0o4700, 0o2700] {
            precondition(chmod(path, mode) == 0)
            rejected(try ScriptTrust.prepare(path, approved: nil))
            rejected(try ScriptTrust.prepare(path, approved: pin))
        }
        precondition(chmod(path, 0o700) == 0)
        try setACL("everyone deny delete", on: script)
        try ScriptTrust.validate(path)
        try setACL("everyone allow write", on: script)
        rejected(try ScriptTrust.validate(path))
        try setACL(nil, on: script)
        try setACL("everyone allow delete_child", on: folder)
        rejected(try ScriptTrust.prepare(path, approved: pin))
        try setACL(nil, on: folder)
        try ScriptTrust.validate(path)

        // Even a safe relative symlink cannot inherit another path's approval.
        let link = folder.appendingPathComponent("link")
        let copy = folder.appendingPathComponent("copy")
        try write(original, to: copy)
        precondition(symlink(script.lastPathComponent, link.path) == 0)
        let linked = try ScriptTrust.review(link.path)
        precondition(linked.fingerprint != pin && linked.preview == original)
        rejected(try ScriptTrust.prepare(link.path, approved: pin))
        try files.removeItem(at: link)
        precondition(symlink(copy.path, link.path) == 0)
        rejected(try ScriptTrust.prepare(link.path, approved: linked.fingerprint))
        try files.removeItem(at: link)
        precondition(symlink("/usr/bin/true", link.path) == 0)
        let redirected = try ScriptTrust.review(link.path)
        precondition(redirected.systemPath == "/usr/bin/true" && redirected.fingerprint != tool.fingerprint)
        precondition(chmod(folder.path, 0o770) == 0)
        rejected(try ScriptTrust.validate(link.path))
        rejected(try ScriptTrust.prepare(path, approved: pin))
        precondition(chmod(folder.path, 0o700) == 0)
        try files.removeItem(at: link)
        precondition(symlink(link.path, link.path) == 0)
        rejected(try ScriptTrust.validate(link.path))

        // Both ends are safe, but the intermediate link can be redirected.
        let shared = folder.appendingPathComponent("shared")
        try files.createDirectory(at: shared, withIntermediateDirectories: false)
        let hop = shared.appendingPathComponent("hop")
        precondition(symlink("/usr/bin/true", hop.path) == 0)
        try files.removeItem(at: link)
        precondition(symlink(hop.path, link.path) == 0)
        try ScriptTrust.validate(link.path)
        precondition(chmod(shared.path, 0o1777) == 0)
        rejected(try ScriptTrust.validate(link.path))

        // The last line must be delivered even at the full 64 KiB boundary.
        let head = "#!/bin/bash\n#"
        let tail = "\nexit 17\n"
        let limit = head + String(repeating: "x", count: 65536 - head.count - tail.count) + tail
        try write(limit)
        try run(ScriptTrust.prepare(path, approved: ScriptTrust.fingerprint(path)), exit: 17)
        for text in [limit + "\n", "#!/bin/zsh -f\nexit 1\n", "#!/usr/bin/env zsh\nexit 1\n",
                     "#!/bin/sh\nexit 1\0\n", "no interpreter"] {
            try write(text)
            try ScriptTrust.validate(path)
            rejected(try ScriptTrust.review(path))
        }
        print("Script validation, approval and checked launch tests passed")
    }
}
