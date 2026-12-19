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
        return (task.terminationStatus, String(decoding: data, as: UTF8.self)
            .trimmingCharacters(in: .whitespacesAndNewlines))
    }

    @discardableResult
    func callAsFunction(_ args: String...) throws -> String {
        let (code, output) = try run(args)
        guard code == 0 else { throw Failure(output.isEmpty ? "\(args[0]) failed (\(code))" : output) }
        return output
    }
}
