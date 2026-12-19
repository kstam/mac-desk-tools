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

    func verify(_ command: Command, installed: Bool = false) throws {
        try checkFiles(installed: installed)
        try verifyJobs()
        try command("/usr/bin/codesign", "--verify", "--deep", "--strict", root)
    }

    @discardableResult
    func verifyApproved(_ command: Command, owner: uid_t) throws -> Receipt {
        try verify(command, installed: true)
        guard Owner.read() == owner else {
            throw Failure("Run the ChordRunner installer from the intended login account. An existing installation belongs to its original account.")
        }
        guard let receipt = try Receipt.read(), receipt == (try Receipt.forBundle(self)) else {
            throw Failure("This copy does not match the installation receipt. Check the ChordRunner installer with your administrator.")
        }
        return receipt
    }

    func verifyJobs() throws {
        let info = try plist("Contents/Info.plist")
        let daemon = try plist(Self.daemonJob)
        let login = try plist(Self.agentJob)
        guard info["CFBundleIdentifier"] as? String == "local.chordrunner.settings",
              daemon["Label"] as? String == Self.helper,
              daemon["BundleProgram"] as? String == Self.detector,
              daemon["Program"] == nil, daemon["ProgramArguments"] == nil,
              login["Label"] as? String == Self.agent,
              login["BundleProgram"] as? String == Self.runner,
              login["Program"] == nil, login["ProgramArguments"] == nil
        else { throw Failure("Unexpected ChordRunner app or service definition.") }
    }
}
