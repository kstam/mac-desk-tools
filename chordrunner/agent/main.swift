import Foundation

guard getuid() != 0, geteuid() != 0 else { exit(1) }

func report(_ text: String) {
    try? Data("\(getpid())\n\(text)\n".utf8).write(to: Settings.folder.appendingPathComponent("status"), options: .atomic)
}

let args = Array(CommandLine.arguments.dropFirst())
do {
    if args.count == 3 && args[0] == "configure" {
        try Settings(shortcut: args[1], script: args[2]).save(Settings.file)
        exit(0)
    }
    // ServiceManagement can supply a relative argv[0]. Look up the running
    // binary itself, independent of launchd's arguments and working directory.
    var path = [CChar](repeating: 0, count: 4 * Int(MAXPATHLEN))
    guard proc_pidpath(getpid(), &path, UInt32(path.count)) > 0 else {
        throw Failure("Cannot locate ChordRunnerAgent")
    }
    let root = URL(fileURLWithPath: String(cString: path)).deletingLastPathComponent()
    let app = root.appendingPathComponent("ChordRunnerHelper.app")
    let peer = try requirement(for: app)
    if args == ["verify-peer"] { exit(0) }
    guard args.isEmpty else { throw Failure("Expected no arguments or configure SHORTCUT SCRIPT") }
    let settings = try Settings.read(Settings.file)
    let connection = NSXPCConnection(machServiceName: service, options: .privileged)
    connection.setCodeSigningRequirement(peer)
    let runner = Runner(settings, report: report)
    connection.exportedObject = runner
    connection.exportedInterface = NSXPCInterface(with: Receiver.self)
    connection.remoteObjectInterface = NSXPCInterface(with: Detector.self)
    connection.interruptionHandler = { report("Detector disconnected"); exit(1) }
    connection.invalidationHandler = { report("Detector unavailable"); exit(1) }
    report("Connecting")
    connection.resume()
    let detector = connection.remoteObjectProxy as! Detector
    detector.listen(settings.shortcut) { result in
        guard result == 0 else {
            // A privacy denial will not improve by repeatedly exiting and
            // letting launchd restart us. Wait for an explicit setup retry.
            let message = KeyboardStatus.failure(result)
            report(message)
            if message.hasPrefix(KeyboardStatus.denied) { return }
            exit(1)
        }
        DispatchQueue.main.async {
            if Shortcut(settings.shortcut)?.supportsHyper == true {
                let binary = root.appendingPathComponent("ChordRunnerHyperKey.app/Contents/MacOS/ChordRunnerHyperKey")
                let binding = HyperBinding(folder: Settings.folder, running: { pid in
                    var buffer = [CChar](repeating: 0, count: 4 * Int(MAXPATHLEN))
                    return proc_pidpath(pid, &buffer, UInt32(buffer.count)) > 0 && String(cString: buffer) == binary.path
                })
                runner.hyper = binding
                binding.watch { detector.selectHyper($0, reply: $1) }
            }
            report("Listening")
        }
    }
    withExtendedLifetime(connection) { dispatchMain() }
} catch {
    if args.isEmpty { report(String(describing: error)) }
    fputs("\(error)\n", stderr)
    exit(1)
}
