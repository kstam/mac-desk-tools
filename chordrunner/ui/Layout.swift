import Foundation
import Security

struct Layout {
    static let installed = Layout(root: "/Applications/ChordRunner.app")
    static let helper = "local.chordrunner.helper"
    static let hyper = "local.chordrunner.hyper"
    static let hyperApp = "Contents/Helpers/ChordRunnerHyperKey.app"
    static let hyperBinary = "\(hyperApp)/Contents/MacOS/ChordRunnerHyperKey"
    static let hyperJob = "Contents/Library/LaunchAgents/\(hyper).plist"
    static let agent = "local.chordrunner.login-agent"
    static let control = "Contents/MacOS/ChordRunner"
    static let runner = "Contents/Helpers/ChordRunnerAgent"
    static let app = "Contents/Helpers/ChordRunnerHelper.app"
    static let detector = "\(app)/Contents/MacOS/ChordRunnerHelper"
    static let daemonJob = "Contents/Library/LaunchDaemons/\(helper).plist"
    static let agentJob = "Contents/Library/LaunchAgents/\(agent).plist"
    static let executables = [control, runner, detector, "Contents/Resources/chordrunner"]
    // The installer must still verify existing, pre-Hyper Key receipts.
    static let legacyFiles = executables + [daemonJob, agentJob] + ["", "\(app)/"].flatMap { prefix in
        ["Info.plist", "_CodeSignature/CodeResources", "Resources/ChordRunner.icns"]
            .map { prefix + "Contents/" + $0 }
    }
    static let files = legacyFiles + [hyperBinary, hyperJob, "\(hyperApp)/Contents/Info.plist",
        "\(hyperApp)/Contents/_CodeSignature/CodeResources", "\(hyperApp)/Contents/Resources/ChordRunner.icns"]
    static let directories = directories(for: files)
    static func directories(for files: [String]) -> [String] {
        var result = Set<String>()
        for file in files {
            var path = file as NSString
            while !path.deletingLastPathComponent.isEmpty {
                path = path.deletingLastPathComponent as NSString
                result.insert(path as String)
            }
        }
        return result.sorted()
    }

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
        let files = Layout(root: path(Self.hyperJob)).exists ? Self.files : Self.legacyFiles
        let directories = Self.directories(for: files)
        let expected = Set(files + directories)
        for name in [""] + directories + files {
            let file = name.isEmpty ? root : path(name)
            let directory = name.isEmpty || directories.contains(name)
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
        guard let version = info["CFBundleVersion"] as? String, let build = Int(version),
              (build >= 19) == Layout(root: path(Self.hyperJob)).exists else {
            throw Failure("Unexpected Hyper Key service layout.")
        }
        if build >= 19 {
            let hyper = try plist(Self.hyperJob)
            guard hyper["Label"] as? String == Self.hyper,
                  hyper["BundleProgram"] as? String == Self.hyperBinary,
                  hyper["LimitLoadToSessionType"] as? String == "Aqua",
                  hyper["Program"] == nil, hyper["ProgramArguments"] == nil else {
                throw Failure("Unexpected Hyper Key service definition.")
            }
        }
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
