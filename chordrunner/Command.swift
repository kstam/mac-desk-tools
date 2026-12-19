import Foundation

struct Command {
    var run: ([String]) throws -> (Int32, String) = { args in
        let task = Process()
        task.executableURL = URL(fileURLWithPath: args[0])
        task.arguments = Array(args.dropFirst())
        let pipe = Pipe()
        task.standardOutput = pipe
        task.standardError = pipe
        try task.run()
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        task.waitUntilExit()
        // Keep signals distinct from ordinary nonzero exits.
        let code = task.terminationReason == .uncaughtSignal ? -task.terminationStatus : task.terminationStatus
        return (code, String(decoding: data, as: UTF8.self)
            .trimmingCharacters(in: .whitespacesAndNewlines))
    }

    static func reason(_ code: Int32) -> String {
        code < 0 ? "signal \(-code)" : "exit \(code)"
    }

    // Only a missing job proves that teardown has finished. A permission
    // failure or an inaccessible launchd domain must stop removal.
    func job(_ name: String) throws -> String? {
        let (code, output) = try run(["/bin/launchctl", "print", name])
        switch code {
        case 0: return output
        case 113: return nil
        default: throw Failure("Cannot confirm the state of \(name) (launchctl \(Self.reason(code))).")
        }
    }

    @discardableResult
    func callAsFunction(_ args: String...) throws -> String {
        let (code, output) = try run(args)
        guard code == 0 else { throw Failure(output.isEmpty ? "\(args[0]) failed (\(Self.reason(code)))" : output) }
        return output
    }
}
