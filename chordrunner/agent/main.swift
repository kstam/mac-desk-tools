import Foundation

guard getuid() != 0, geteuid() != 0 else { exit(1) }

func report(_ text: String) {
    try? Data((text + "\n").utf8).write(to: Settings.folder.appendingPathComponent("status"), options: .atomic)
}

let args = Array(CommandLine.arguments.dropFirst())
do {
    if args.count == 3 && args[0] == "configure" {
        try Settings(shortcut: args[1], script: args[2]).save(Settings.file)
        exit(0)
    }
    let settings = try Settings.read(Settings.file)
    guard args == ["run"] else { throw Failure("Expected run or configure SHORTCUT SCRIPT") }
    let root = URL(fileURLWithPath: CommandLine.arguments[0]).deletingLastPathComponent()
    let app = root.appendingPathComponent("ChordRunnerHelper.app")
    let connection = NSXPCConnection(machServiceName: service, options: .privileged)
    connection.setCodeSigningRequirement(try requirement(for: app))
    connection.exportedObject = Runner(settings, report: report)
    connection.exportedInterface = NSXPCInterface(with: Receiver.self)
    connection.remoteObjectInterface = NSXPCInterface(with: Detector.self)
    connection.interruptionHandler = { report("Detector disconnected"); exit(1) }
    connection.invalidationHandler = { report("Detector unavailable"); exit(1) }
    report("Connecting")
    connection.resume()
    let detector = connection.remoteObjectProxy as! Detector
    detector.listen(settings.shortcut) { result in
        guard result == 0 else {
            report("Keyboard unavailable (\(String(UInt32(bitPattern: result), radix: 16))). Check Input Monitoring and close any app with exclusive keyboard access.")
            exit(1)
        }
        report("Listening")
    }
    withExtendedLifetime(connection) { dispatchMain() }
} catch {
    if args == ["run"] { report(String(describing: error)) }
    fputs("\(error)\n", stderr)
    exit(1)
}
