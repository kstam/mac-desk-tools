import Foundation
import Security

struct Layout {
    static let installed = Layout(root: "/Applications/ChordRunner.app")
    static let helper = "local.chordrunner.helper"
    static let agent = "local.chordrunner.login-agent"
    static let control = "Contents/MacOS/ChordRunner"
    static let runner = "Contents/Helpers/ChordRunnerAgent"
    static let app = "Contents/Helpers/ChordRunnerHelper.app"
    static let detector = "\(app)/Contents/MacOS/ChordRunnerHelper"
    static let daemonJob = "Contents/Library/LaunchDaemons/\(helper).plist"
    static let agentJob = "Contents/Library/LaunchAgents/\(agent).plist"
    static let executables = [control, runner, detector, "Contents/Resources/chordrunner"]
    static let files = executables + [daemonJob, agentJob] + ["", "\(app)/"].flatMap { prefix in
        ["Info.plist", "_CodeSignature/CodeResources", "Resources/ChordRunner.icns"]
            .map { prefix + "Contents/" + $0 }
    }
    static let directories: [String] = {
        var result = Set<String>()
        for file in files {
            var path = file as NSString
            while !path.deletingLastPathComponent.isEmpty {
                path = path.deletingLastPathComponent as NSString
                result.insert(path as String)
            }
        }
        return result.sorted()
    }()

    let root: String
    func path(_ name: String) -> String { root + "/" + name }
    var exists: Bool {
        var info = stat()
        return lstat(root, &info) == 0 || errno != ENOENT
    }

    func plist(_ name: String) throws -> [String: Any] {
        let data = try Data(contentsOf: URL(fileURLWithPath: path(name)))
        guard let dict = try PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any]
        else { throw Failure("Invalid plist at \(name)") }
        return dict
    }

    func checkFiles(installed: Bool) throws {
        let expected = Set(Self.files + Self.directories)
        for name in [""] + Self.directories + Self.files {
            let file = name.isEmpty ? root : path(name)
            let directory = name.isEmpty || Self.directories.contains(name)
            var info = stat()
            guard lstat(file, &info) == 0, info.st_mode & S_IFMT == (directory ? S_IFDIR : S_IFREG),
                  !installed || (info.st_uid == 0 && info.st_mode & 0o022 == 0) else {
                throw Failure("Unexpected installation path or permissions at \(file)")
            }
            if directory {
                for child in try FileManager.default.contentsOfDirectory(atPath: file) {
                    if child == ".DS_Store" {
                        var metadata = stat()
                        if lstat(file + "/" + child, &metadata) == 0,
                           metadata.st_mode & S_IFMT == S_IFREG { continue }
                    }
                    guard expected.contains(name.isEmpty ? child : "\(name)/\(child)") else {
                        throw Failure("Unexpected file at \(file)/\(child). Move it aside first.")
                    }
                }
            }
        }
    }

    // Build 6 stored the login UID in the signed daemon definition. Accept
    // this only for the outgoing installation during an explicit upgrade.
    @discardableResult
    func verify(_ command: Command, owner: uid_t? = nil, migrating: Bool = false) throws -> Bool {
        try checkFiles(installed: owner != nil)
        let legacy = try verifyJobs(owner: owner, migrating: migrating)
        try command("/usr/bin/codesign", "--verify", "--deep", "--strict", root)
        return legacy
    }

    func verifyApproved(_ command: Command, owner: uid_t) throws {
        try verify(command, owner: owner)
        guard let receipt = try Receipt.read(), receipt == (try Receipt.forBundle(self)) else {
            throw Failure("Open ChordRunner from Applications to finish setup before registering services.")
        }
    }

    func verifyJobs(owner: uid_t?, migrating: Bool, readOwner: () -> uid_t? = { Owner.read() }) throws -> Bool {
        let info = try plist("Contents/Info.plist")
        let daemon = try plist(Self.daemonJob)
        let login = try plist(Self.agentJob)
        guard info["CFBundleIdentifier"] as? String == "local.chordrunner.settings",
              daemon["Label"] as? String == Self.helper,
              daemon["BundleProgram"] as? String == Self.detector,
              daemon["Program"] == nil,
              login["Label"] as? String == Self.agent,
              login["BundleProgram"] as? String == Self.runner,
              login["Program"] == nil, login["ProgramArguments"] == nil
        else { throw Failure("Unexpected ChordRunner app or service definition.") }

        let legacy = daemon["ProgramArguments"] != nil
        if legacy {
            guard migrating, let owner,
                  daemon["ProgramArguments"] as? [String] == ["ChordRunnerHelper", String(owner)]
            else { throw Failure("Unexpected helper arguments or a different installation account.") }
        } else if let owner, readOwner() != owner {
            throw Failure("Missing or invalid ChordRunner owner record, or a different installation account.")
        }
        return legacy
    }

    // Check every new executable against the corresponding installed signature.
    // This also prevents an accidental switch back to ad hoc signing.
    func requireSameSigner(as previous: Layout) throws {
        func code(_ path: String) throws -> SecStaticCode {
            var result: SecStaticCode?
            guard SecStaticCodeCreateWithPath(URL(fileURLWithPath: path) as CFURL, [], &result) == errSecSuccess,
                  let result else { throw Failure("Cannot read signature at \(path)") }
            return result
        }
        for name in [Self.control, Self.runner, Self.detector] {
            var requirement: SecRequirement?
            guard SecCodeCopyDesignatedRequirement(try code(previous.path(name)), [], &requirement) == errSecSuccess,
                  let requirement,
                  SecStaticCodeCheckValidity(try code(path(name)), [], requirement) == errSecSuccess else {
                throw Failure("The signing identity changed for \(name). The existing installation was left untouched.")
            }
        }
    }
}
