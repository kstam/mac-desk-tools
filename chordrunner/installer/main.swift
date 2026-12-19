import Foundation

// Only macOS Installer runs these operations. No invocation of user code or
// reading of user configuration in the privileged process.
let app = Layout.installed
let pendingPath = Receipt.path + ".pending"
let command = Command()

func protectedRecord(_ path: String) throws -> String? {
    guard Layout(root: path).exists else { return nil }
    guard let value = Owner.protectedText(path) else { throw Failure("Invalid protected record at \(path)") }
    return value
}

func publish(_ value: String, to path: String) throws {
    // All destinations are fixed files inside the root-only writable /var/db.
    try value.write(toFile: path, atomically: true, encoding: .utf8)
    guard chmod(path, 0o644) == 0, Owner.protectedText(path) == value else {
        throw Failure("Cannot verify the installed record at \(path)")
    }
}

func remove(_ path: String) throws {
    if unlink(path) != 0 && errno != ENOENT { throw Failure("Cannot remove \(path)") }
}

func installedReceipt() throws -> Receipt? {
    guard app.exists else { return nil }
    try app.verify(command, installed: true)
    return try Receipt.forBundle(app)
}

func run() throws {
    let args = CommandLine.arguments
    if args.count == 3, args[1] == "receipt", geteuid() != 0 {
        let source = Layout(root: args[2])
        try source.verify(command)
        print(try Receipt.forBundle(source).text, terminator: "")
        return
    }
    let preflight = args.count == 2 && args[1] == "preflight" && geteuid() != 0
    guard preflight || (args.count == 3 && args[2] == "/" && geteuid() == 0) else {
        throw Failure("Run the package using macOS Installer on the startup volume.")
    }
    var console = stat()
    guard stat("/dev/console", &console) == 0, console.st_uid >= 501, console.st_uid < uid_t.max else {
        throw Failure("Sign in to the login account that will use ChordRunner.")
    }
    let uid = console.st_uid
    let resources = URL(fileURLWithPath: args[0]).deletingLastPathComponent()
    let raw = try String(contentsOf: resources.appendingPathComponent("receipt"), encoding: .utf8)
    guard let expected = Receipt.parse(raw) else { throw Failure("Invalid package receipt.") }
    if preflight {
        // The local build runs this read-only check as the login user.
        // An interrupted delivery needs the original install package.
        guard !Layout(root: pendingPath).exists else {
            throw Failure("An installation is pending. Check the original package before proceeding.")
        }
        if !app.exists && !Layout(root: Owner.path).exists && !Layout(root: Receipt.path).exists { return }
        let previous = try app.verifyApproved(command, owner: uid)
        try expected.checkUpgrade(from: previous)
        print("The installed ChordRunner receipt is compatible with this package.")
        return
    }
    let policy = PackagePolicy(uid: uid, expected: expected)
    let owner = Owner.read()
    if owner == nil && Layout(root: Owner.path).exists { throw Failure("Invalid owner record.") }
    let previous = try Receipt.read()
    let staged = try protectedRecord(pendingPath)
    let existing = try installedReceipt()
    switch args[1] {
    case "preinstall":
        guard !Layout(root: "/Library/LaunchDaemons/\(Layout.helper).plist").exists else {
            throw Failure("Remove the old standalone helper first.")
        }
        try policy.checkInstall(owner: owner, previous: previous, existing: existing, staged: staged)
        try publish(policy.pending, to: pendingPath)
    case "postinstall":
        guard let existing else { throw Failure("The installer did not deliver ChordRunner.") }
        try policy.checkDelivery(staged: staged, delivered: existing)
        try policy.checkInstall(owner: owner, previous: previous, existing: existing, staged: staged)
        try RemovalPackage.installed.store(from: resources.appendingPathComponent(RemovalPackage.name), for: expected)
        if owner == nil { try publish("\(uid)\n", to: Owner.path) }
        try publish(expected.text, to: Receipt.path)
        try remove(pendingPath)
    case "remove":
        try policy.prepareRemoval(owner: owner, previous: previous, existing: existing, command: command)
        func verifyRemoval() throws {
            guard stat("/dev/console", &console) == 0, console.st_uid == uid else {
                throw Failure("The active login changed during removal.")
            }
            try policy.checkRemoval(owner: Owner.read(), previous: Receipt.read(),
                                    existing: installedReceipt(), command: command)
        }
        try verifyRemoval()
        do {
            try policy.resetInputMonitoring(command: command)
        } catch {
            fputs("ChordRunner: \(error) Remove ChordRunnerHelper from Input Monitoring in System Settings.\n", stderr)
        }
        // Do not delete anything if the session, bundle, records or jobs changed.
        try verifyRemoval()
        try RemovalPackage.installed.discard()
        // Limit deletion to the verified package manifest. Never recurse into
        // unexpected files or home directories.
        for name in Layout.files { try remove(app.path(name)) }
        for name in Layout.directories.reversed().map({ app.path($0) }) + [app.root] {
            try remove(name + "/.DS_Store")
            guard rmdir(name) == 0 else { throw Failure("Cannot remove \(name)") }
        }
        for path in [pendingPath, Receipt.path, Owner.path] { try remove(path) }
    default:
        throw Failure("Invalid package operation.")
    }
}

do { try run() }
catch { fputs("ChordRunner Installer: \(error)\n", stderr); exit(1) }
