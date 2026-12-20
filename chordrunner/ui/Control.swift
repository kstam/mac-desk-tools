import Foundation

// Each UI command expects a reply, including setup transitions and saves.
enum Control {
    // A launch timeout can also mention Login Items. Keep its diagnostic visible.
    static func requiresLoginApproval(_ message: String) -> Bool {
        message.hasPrefix("Allow ChordRunner in Login Items & Extensions") ||
            message.hasPrefix("Allow ChordRunner in System Settings → General → Login Items & Extensions")
    }

    static func run(
        _ args: [String],
        executable: URL? = Bundle.main.url(forResource: "chordrunner", withExtension: nil)
    ) async -> (Bool, String) {
        guard let executable else {
            return (false, "The ChordRunner command is missing. Reinstall ChordRunner.")
        }
        return await Task.detached {
            let task = Process()
            task.executableURL = executable
            task.arguments = args
            let pipe = Pipe()
            task.standardOutput = pipe
            task.standardError = pipe
            do {
                try task.run()
            } catch {
                return (false, "Could not start the ChordRunner command. \(error.localizedDescription)")
            }
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            task.waitUntilExit()
            let output = String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
            let code = task.terminationStatus
            let guidance = "Check for a security alert or contact your administrator."
            if task.terminationReason == .uncaughtSignal {
                let message = "The ChordRunner command was interrupted (signal \(code))."
                return (false, "\(message)\n\(output.isEmpty ? guidance : output)")
            }
            if output.isEmpty {
                let reason = code == 0 ? "returned no result" : "failed without a message (exit \(code))"
                return (false, "The ChordRunner command \(reason). \(guidance)")
            }
            return (code == 0, output)
        }.value
    }
}
