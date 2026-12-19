import CryptoKit
import Foundation

enum RemovalResult: String {
    case stopped = "services-stopped"
    case resetFailed = "services-stopped-reset-failed"
}

// Keep the matching package outside the signed app. Its scripts contain the
// receipt of the finished app, so it cannot be a resource inside that app.
struct RemovalPackage {
    static let installed = RemovalPackage(directory: URL(fileURLWithPath: "/private/var/db/local.chordrunner"))
    static let name = "Remove ChordRunner.pkg"
    let directory: URL
    var url: URL { directory.appendingPathComponent(Self.name) }

    private var checksum: URL { directory.appendingPathComponent("removal.sha256") }
    private static let invalid = Failure("Cannot verify the local removal package. Use Remove ChordRunner.pkg from the original installer.")

    // Bind the saved bytes to the receipt independently of the package's own
    // checks, so a stale copy is rejected before opening macOS Installer.
    private func digest(_ package: Data, for receipt: Receipt) -> Data {
        var hash = SHA256()
        hash.update(data: Data(receipt.text.utf8))
        hash.update(data: package)
        return Data(hash.finalize())
    }

    private func check(_ item: URL, directory: Bool, owner: uid_t) throws {
        var info = stat()
        guard lstat(item.path, &info) == 0,
              info.st_mode & S_IFMT == (directory ? S_IFDIR : S_IFREG),
              info.st_uid == owner, info.st_mode & 0o022 == 0,
              directory || (info.st_nlink == 1 && info.st_size > 0) else {
            throw Self.invalid
        }
    }

    func verify(for receipt: Receipt, owner: uid_t = 0) throws {
        try check(directory, directory: true, owner: owner)
        try check(url, directory: false, owner: owner)
        try check(checksum, directory: false, owner: owner)
        guard let data = try? Data(contentsOf: url),
              let saved = try? Data(contentsOf: checksum),
              digest(data, for: receipt) == saved else { throw Self.invalid }
    }

    func store(from source: URL, for receipt: Receipt) throws {
        if mkdir(directory.path, 0o755) == 0 {
            guard chmod(directory.path, 0o755) == 0 else { throw Failure("Cannot publish the removal package folder.") }
        } else if errno != EEXIST {
            throw Failure("Cannot create the removal package folder.")
        }
        try check(directory, directory: true, owner: geteuid())
        let data = try Data(contentsOf: source)
        guard !data.isEmpty else { throw Failure("Empty removal package.") }
        try data.write(to: url, options: .atomic)
        try digest(data, for: receipt).write(to: checksum, options: .atomic)
        guard chmod(url.path, 0o644) == 0, chmod(checksum.path, 0o644) == 0 else {
            throw Failure("Cannot publish the removal package.")
        }
        try verify(for: receipt, owner: geteuid())
    }

    func discard() throws {
        var info = stat()
        if lstat(directory.path, &info) != 0 && errno == ENOENT { return }
        try check(directory, directory: true, owner: geteuid())
        for item in [url, checksum] {
            if unlink(item.path) != 0 && errno != ENOENT { throw Failure("Cannot remove the local removal package.") }
        }
        // Never recurse into the directory or remove unrelated files.
        if rmdir(directory.path) != 0 && errno != ENOTEMPTY { throw Failure("Cannot remove the removal package folder.") }
    }
}
