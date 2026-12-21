import Foundation

guard getuid() != 0, geteuid() != 0 else { exit(1) }

func writeReport(_ text: String, binding: String? = nil) {
    let header = String(getpid()) + (binding.map { " " + $0 } ?? "")
    try? Data("\(header)\n\(text)\n".utf8).write(to: Settings.folder.appendingPathComponent("status"), options: .atomic)
}

let args = Array(CommandLine.arguments.dropFirst())
do {
    if args.first == "configure" {
        guard args.count >= 3 else { throw Failure("Expected \(Settings.usage)") }
        let permission = try Settings.Permission(Array(args.dropFirst(3)), script: args[2])
        // Serialize saves with recording and launch, including revocation.
        // Reject a delayed match that predates this new binding.
        let lock = try RecordingLock.begin()
        try Settings.configure(args[1], args[2], permission, at: Settings.file)
        try RecordingLock.finish(lock)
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
    guard args.isEmpty else { throw Failure("Expected no arguments or \(Settings.usage)") }
    let settings = try Settings.read(Settings.file)
    guard let build = ProcessInfo.processInfo.environment["CHORDRUNNER_SERVICE_CDHASH"] else {
        throw Failure("Missing login agent build. Open ChordRunner in Applications.")
    }
    let binding = try ListenerReport.identity(settings, build: build)
    let report = { (text: String) in writeReport(text, binding: binding) }
    let connection = NSXPCConnection(machServiceName: service, options: .privileged)
    connection.setCodeSigningRequirement(peer)
    let monitor = SessionMonitor()
    monitor.watch {}
    // Quartz can lag workspace notifications. Establish the new cutoff
    // even while idle, before the user's next press.
    Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { _ in _ = monitor.current() }
    let runner = Runner(settings, monitor: monitor, report: report)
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
                }, session: monitor.current)
                runner.hyper = binding
                binding.watch { detector.selectHyper($0, reply: $1) }
            }
            report("Listening")
        }
    }
    // Workspace and distributed session notifications need a main run loop.
    let port = NSMachPort()
    RunLoop.main.add(port, forMode: .default)
    withExtendedLifetime(connection) { CFRunLoopRun() }
} catch {
    if args.isEmpty { writeReport(String(describing: error)) }
    fputs("\(error)\n", stderr)
    exit(1)
}
